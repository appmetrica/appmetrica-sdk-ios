import Foundation

/**
 Writes SDK diagnostics to rotating UTF-8 files in the app's caches directory or a custom directory.

 File logging is opt-in. For example, to keep OSLog and also capture diagnostics for export:
 ```swift
 let capture = LogSystem.shared.addFileCapture()
 let files = try await capture.exportFiles()
 ```
 A default record looks like `14:05:09:037 send():42 Timed out`, followed by a newline.

 The current file is `appmetrica-0.log`. When the next entry won't fit in a nonempty file,
 rotation discards the oldest slot and shifts the remaining files up one index. With one slot,
 it replaces the current file. Rotation never splits an entry: a single large record can exceed the threshold.
 Legacy `io_appmetrica-*.log` files are left untouched. If a rotation slot contains anything
 other than a regular file, rotation reports an error without changing the slots.
 */
public final class FileOutput: LogOutput, @unchecked Sendable {
    /// Identifies this destination in the log system; it does not affect the filenames.
    public let identifier: String
    private let directory: URL?
    private let rotationThresholdBytes: Int
    private let fileLimit: Int
    private let formatter: any LogFormatter
    private let onError: @Sendable (Error) -> Void
    private let lock = NSLock()
    private var handle: FileHandle?
    // End of the last complete write, even if an incomplete suffix is still on disk.
    private var length = 0
    private var rollbackPending = false
    private var closed = false

    /**
     Configures the output without creating a directory or opening a file.

     - Parameters:
       - directory: Directory reserved for these logs. If omitted, uses `Caches/io.appmetrica.logs`.
         Use only one active writer per directory.
       - identifier: The routing identifier. Use different identifiers for distinct file outputs.
       - rotationThresholdBytes: Rotate before a formatted entry would take a nonempty file above this
         size in UTF-8 bytes, including newlines (default: 1 MiB, minimum: 1). A larger entry is kept whole.
       - maxFiles: Maximum number of log files, including the current file (default: 5, minimum: 1).
         On first write, regular archives outside this limit are deleted. Export them before lowering the limit.
       - formatter: Renders each entry before writing. The default prepends its local time (`HH:mm:ss:SSS`).
       - onError: Called on the writing thread after unlocking if opening, rotation, or writing fails.
         The default ignores errors. Do not report the error through the same file output.
     */
    public init(directory: URL? = nil, identifier: String = "io.appmetrica.file",
                rotationThresholdBytes: Int = 1_048_576, maxFiles: Int = 5,
                formatter: any LogFormatter = TimestampedFormatter(),
                onError: @escaping @Sendable (Error) -> Void = { _ in }) {
        self.directory = directory
        self.identifier = identifier
        self.rotationThresholdBytes = max(1, rotationThresholdBytes)
        fileLimit = max(1, maxFiles)
        self.formatter = formatter
        self.onError = onError
    }

    /**
     Creates a file output that delivers entries on a serial queue without installing it.
     The directory defaults to `Caches/io.appmetrica.logs`. Capacity counts outstanding entries,
     including the one being written; a full buffer drops the newest entry.
     To install multiple file outputs, give each a distinct identifier and directory.
     Wrap a configured `FileOutput` yourself if you need custom rotation, formatting, or explicit closure.
     */
    public static func buffered(directory: URL? = nil, identifier: String = "io.appmetrica.file",
                                capacity: Int = 128) -> BufferedLogOutput {
        BufferedLogOutput(FileOutput(directory: directory, identifier: identifier), capacity: capacity)
    }

    func copyFilesForExport() throws -> [URL] {
        try lock.withLock {
            let source = try resolvedDirectory()
            guard try fileType(at: source) != nil else { return [] }
            if rollbackPending {
                guard let handle, !closed else { throw CocoaError(.fileReadCorruptFile) }
                try repairTailIfNeeded(in: handle, using: Self.truncateAndSeek)
            }
            let slots = try validatedOccupiedSlots(in: source)
            guard !slots.isEmpty else { return [] }

            let manager = FileManager.default
            let snapshot = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: snapshot, withIntermediateDirectories: false)
            do {
                return try slots.map { index in
                    let copy = url(index, in: snapshot)
                    try manager.copyItem(at: url(index, in: source), to: copy)
                    return copy
                }
            } catch {
                try? manager.removeItem(at: snapshot)
                throw error
            }
        }
    }

    /// Synchronously appends the formatted entry and a newline, opening the current file on first use.
    /// Concurrent writes through this instance do not interleave. If a write fails after appending bytes,
    /// the incomplete suffix is removed. If that fails, repair is retried before the next write or rotation.
    public func write(_ entry: LogEntry) {
        write(entry, writeBytes: Darwin.write)
    }

    func write(_ entry: LogEntry, writeBytes: (Int32, UnsafeRawPointer, Int) -> Int,
               restore: (FileHandle, UInt64) throws -> Void = FileOutput.truncateAndSeek) {
        let bytes = Data((formatter.format(entry) + "\n").utf8)
        do {
            try lock.withLock {
                guard !closed else { return }
                var file = try openFile()
                try repairTailIfNeeded(in: file, using: restore)
                // Keep a single oversized record intact in its own file.
                if length > 0 && bytes.count > rotationThresholdBytes - length {
                    try rotate()
                    file = try openFile(pruningExcessArchives: false)
                }
                try bytes.withUnsafeBytes { raw in
                    var remaining = raw
                    while let base = remaining.baseAddress, !remaining.isEmpty {
                        let count = writeBytes(file.fileDescriptor, base, remaining.count)
                        if count < 0, errno == EINTR { continue }
                        guard count > 0 else {
                            let error = NSError(domain: NSPOSIXErrorDomain, code: Int(count == 0 ? EIO : errno))
                            if remaining.count < raw.count {
                                rollbackPending = true
                                // Report the write error; a failed repair stays pending for the next write.
                                try? repairTailIfNeeded(in: file, using: restore)
                            }
                            throw error
                        }
                        remaining = UnsafeRawBufferPointer(rebasing: remaining.dropFirst(count))
                    }
                }
                length += bytes.count
            }
        } catch {
            onError(error)
        }
    }

    /**
     Closes the current file and permanently stops this instance from writing.
     If using a ``BufferedLogOutput``, stop submitting entries and flush the buffer before closing.

     - Throws: An error if closing the file handle fails.
     */
    public func close() throws {
        try lock.withLock {
            closed = true
            try handle?.close()
            handle = nil
        }
    }

    private func repairTailIfNeeded(in file: FileHandle, using restore: (FileHandle, UInt64) throws -> Void) throws {
        guard rollbackPending else { return }
        try restore(file, UInt64(length))
        rollbackPending = false
    }

    private static func truncateAndSeek(_ file: FileHandle, to offset: UInt64) throws {
        try file.truncate(atOffset: offset)
        try file.seek(toOffset: offset)
    }

    /// Reuses the open handle, or seeks to the end of the current file so rotation includes existing bytes.
    private func openFile(pruningExcessArchives: Bool = true) throws -> FileHandle {
        if let handle { return handle }
        let manager = FileManager.default
        let directory = try resolvedDirectory()
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let current = url(0, in: directory)
        let currentExists = try hasRegularFile(at: current)
        let names = currentExists || pruningExcessArchives ? try manager.contentsOfDirectory(atPath: directory.path) : []
        if currentExists {
            // Only append to a name that rotation and export will recognize.
            guard names.contains(current.lastPathComponent) else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(EEXIST),
                              userInfo: [NSFilePathErrorKey: current.path])
            }
        } else {
            try Data().write(to: current, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
        }
        let file = try FileHandle(forWritingTo: current)
        let end = lseek(file.fileDescriptor, 0, SEEK_END)
        guard end >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        if pruningExcessArchives {
            for index in names.compactMap(slotIndex) where index >= fileLimit {
                let archive = url(index, in: directory)
                if try fileType(at: archive) == S_IFREG { try unlinkFile(at: archive) }
            }
        }
        length = Int(clamping: end)
        handle = file
        return file
    }

    /**
     Frees slot zero for the next write. With three full slots, rotation removes 2,
     moves 1 to 2, then moves 0 to 1 so each destination is free before the move.
     Validation runs before the current file is closed or any archive is changed.
     If a later filesystem operation fails, completed moves or deletions are not rolled back.
     */
    private func rotate() throws {
        let directory = try resolvedDirectory()
        let occupied = try validatedOccupiedSlots(in: directory)
        try handle?.close()
        handle = nil
        for index in occupied.reversed() {
            let source = url(index, in: directory)
            if index == fileLimit - 1 {
                try unlinkFile(at: source)
            } else {
                try FileManager.default.moveItem(at: source, to: url(index + 1, in: directory))
            }
        }
        length = 0
    }

    /// Validate sources and reject ambiguous destination names before removing the oldest archive.
    private func validatedOccupiedSlots(in directory: URL) throws -> [Int] {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let occupied = try names.compactMap(slotIndex).filter {
            try $0 < fileLimit && hasRegularFile(at: url($0, in: directory))
        }
        let aliases = Set(names.compactMap { name -> Int? in
            let lowercase = name.lowercased()
            return name == lowercase ? nil : slotIndex(lowercase)
        })
        if let source = occupied.first(where: { $0 < fileLimit - 1 && aliases.contains($0 + 1) }) {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EEXIST),
                          userInfo: [NSFilePathErrorKey: url(source + 1, in: directory).path])
        }
        return occupied.sorted()
    }

    /// Matches only the exact filenames produced by this output, never legacy or lookalike names.
    private func slotIndex(_ name: String) -> Int? {
        let prefix = "appmetrica-", suffix = ".log"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
        let digits = name.dropFirst(prefix.count).dropLast(suffix.count)
        guard let index = Int(digits), index >= 0, String(index) == digits else { return nil }
        return index
    }

    /// Unlike removeItem, unlink cannot recursively delete a directory.
    private func unlinkFile(at url: URL) throws {
        guard unlink(url.path) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }

    /// Returns nil for a missing slot. Inspect the link itself, not its target.
    private func fileType(at url: URL) throws -> mode_t? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            let code = errno
            if code == ENOENT { return nil }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
        return info.st_mode & S_IFMT
    }

    private func hasRegularFile(at url: URL) throws -> Bool {
        guard let type = try fileType(at: url) else { return false }
        guard type == S_IFREG else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(type == S_IFDIR ? EISDIR : EINVAL),
                          userInfo: [NSFilePathErrorKey: url.path])
        }
        return true
    }

    /// Resolves the destination without creating it.
    func resolvedDirectory() throws -> URL {
        if let directory { return directory }
        return try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("io.appmetrica.logs", isDirectory: true)
    }

    private func url(_ index: Int, in directory: URL) -> URL {
        directory.appendingPathComponent("appmetrica-\(index).log")
    }
}
