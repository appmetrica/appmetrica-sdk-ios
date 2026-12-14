import Foundation
import os.log

/**
 Writes SDK diagnostics to Apple's unified log under the subsystem `io.appmetrica`.
 This is the default output of ``LogSystem/shared``. Filter by subsystem and channel
 category to find an entry: a `Network` error might have the text `send():42 Timed out`,
 with `Network` and the error type carried separately by OSLog.

 The formatted text is logged as public. Do not include secrets or personal data in it.
 */
public final class OSLogOutput: LogOutput, @unchecked Sendable {
    /// Reserves 128 bytes of a 1024-byte entry budget for fields other than the UTF-8 message.
    private static let maxMessageBytes = 896

    /// Keeps the category cache from growing indefinitely when channel names are generated dynamically.
    private static let maxCachedCategories = 64

    /// The stable destination identifier, distinct from the OSLog subsystem and category.
    public let identifier = "io.appmetrica.oslog"
    private let formatter: any LogFormatter
    private let lock = NSLock()
    private var categories: [String: OSLog] = [:]
    private let overflow = OSLog(subsystem: "io.appmetrica", category: "other")

    /// Creates an output using the given text formatter. The formatter changes the message
    /// body, not the OSLog category or severity.
    public init(formatter: any LogFormatter = DefaultFormatter()) { self.formatter = formatter }

    /// Checks whether OSLog enables the mapped severity for this channel's category.
    /// The SDK's default registration checks this before creating the entry.
    public func accepts(channel: String, level: LogLevel) -> Bool {
        osLog(for: channel).isEnabled(type: type(for: level))
    }

    /// Formats the entry and emits one public OSLog message. Only this destination's
    /// text is shortened; other outputs still receive the original entry.
    public func write(_ entry: LogEntry) {
        os_log("%{public}@", log: osLog(for: entry.channel), type: type(for: entry.level),
               Self.representation(formatter.format(entry)))
    }

    /// Truncates at a Unicode scalar boundary and includes the original byte-count marker within the budget.
    static func representation(_ message: String) -> String {
        let bytes = message.utf8
        guard bytes.count > maxMessageBytes else { return message }
        let marker = " … [\(bytes.count) bytes]"
        var prefix = bytes.prefix(maxMessageBytes - marker.utf8.count)
        // Trim to a scalar boundary at the end-exclusive index.
        while !prefix.isEmpty, String.Index(prefix.endIndex, within: message.unicodeScalars) == nil {
            prefix = prefix.dropLast()
        }
        return String(decoding: prefix, as: UTF8.self) + marker
    }

    /// Reuses cached logs. Empty names and new channels beyond the cache limit share the `other` category.
    func osLog(for channel: String) -> OSLog {
        lock.withLock {
            if let log = categories[channel] { return log }
            guard categories.count < Self.maxCachedCategories, !channel.isEmpty else { return overflow }
            let log = OSLog(subsystem: "io.appmetrica", category: channel)
            categories[channel] = log
            return log
        }
    }

    /// Maps SDK severities for both the enablement check and the write.
    /// OSLog represents notice as `.default`, distinct from informational messages.
    func type(for level: LogLevel) -> OSLogType {
        switch level {
        case .debug, .verbose: return .debug
        case .info: return .info
        case .notice, .warning: return .default
        case .error: return .error
        case .fatal: return .fault
        }
    }
}
