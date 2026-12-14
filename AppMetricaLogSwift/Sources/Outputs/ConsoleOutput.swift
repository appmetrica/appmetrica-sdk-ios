import Foundation

/**
 Writes formatted SDK diagnostics to the process's standard error stream.

 Install this output when a test runner or command-line tool captures stderr.
 The shared system uses ``OSLogOutput`` by default; it doesn't enable stderr automatically.
 Use `.replaceAll` for stderr alone, or `.append` to keep the existing destinations.

 ```swift
 LogSystem.shared.setOutputs([ConsoleOutput()], mode: .replaceAll)
 ```
 Example output: `14:05:09:037 send():42 Timed out`.
 */
public final class ConsoleOutput: LogOutput, @unchecked Sendable {
    /// The stable identifier used to replace or remove this destination.
    public let identifier = "io.appmetrica.console"
    private let formatter: any LogFormatter
    private let lock = NSLock()

    /// Creates a console destination. By default, the text starts with the entry's local time (`HH:mm:ss:SSS`).
    public init(formatter: any LogFormatter = TimestampedFormatter()) {
        self.formatter = formatter
    }

    /// Synchronously writes the formatted entry as UTF-8 followed by a newline.
    /// Concurrent writes through the same instance do not interleave.
    public func write(_ entry: LogEntry) {
        write(entry, to: STDERR_FILENO)
    }

    /// Handles partial writes and retries interrupted writes without taking ownership of the descriptor.
    func write(_ entry: LogEntry, to descriptor: Int32) {
        let bytes = Data((formatter.format(entry) + "\n").utf8)
        lock.withLock {
            bytes.withUnsafeBytes { raw in
                var remaining = raw
                while let base = remaining.baseAddress, !remaining.isEmpty {
                    let count = Darwin.write(descriptor, base, remaining.count)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { break }
                    remaining = UnsafeRawBufferPointer(rebasing: remaining.dropFirst(count))
                }
            }
        }
    }
}
