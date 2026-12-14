import Foundation

/// Exports snapshots from the standard buffered file destination installed by ``LogSystem/addFileCapture()``.
public final class FileLogCapture: Sendable {
    private let file: FileOutput
    let buffer: BufferedLogOutput

    init(file: FileOutput) {
        self.file = file
        buffer = BufferedLogOutput(file)
    }

    /**
     Returns temporary copies of the retained files, newest first, or an empty array if none exist.
     The snapshot follows writes already enqueued on this capture's buffer. Later writes do not
     change the copies. Remove their temporary directory once they are no longer needed.
     */
    public func exportFiles() async throws -> [URL] {
        try await buffer.performAfterPendingWrites { [file] in
            try file.copyFilesForExport()
        }
    }
}
