import Foundation

/**
 Renders an accepted log entry as text for an output. For example, the same entry
 can be rendered as `send():42 Timed out` for OSLog or `14:05:09:037 send():42 Timed out` for a console.
 The output, not the formatter, adds the terminating newline when needed.
 */
public protocol LogFormatter: Sendable {
    func format(_ entry: LogEntry) -> String
}

/**
 Formats the optional prefix, caller function and line, and message. A captured stack
 follows on a new line under `Backtrace:`. This is the default for OSLog.

 Example: `send():42 Timed out`.
 */
public struct DefaultFormatter: LogFormatter {
    public init() {}

    public func format(_ entry: LogEntry) -> String {
        [entry.prefix, "\(entry.function):\(entry.line)", entry.message,
         entry.backtrace.map { "\nBacktrace:\n" + $0 }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/**
 Prepends the entry's local time (`HH:mm:ss:SSS`) to the text produced by ``DefaultFormatter``.
 Console and file outputs use this format by default, even when delivery is buffered.

 Example: `14:05:09:037 send():42 Timed out`.
 */
public struct TimestampedFormatter: LogFormatter {
    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "HH:mm:ss:SSS"
        return formatter
    }()

    public init() {}

    public func format(_ entry: LogEntry) -> String {
        "\(Self.time.string(from: entry.timestamp)) \(DefaultFormatter().format(entry))"
    }
}

/// Uses a caller-supplied closure. For example, `BlockFormatter { $0.message }`
/// produces just `Timed out`.
public struct BlockFormatter: LogFormatter {
    private let body: @Sendable (LogEntry) -> String
    public init(_ body: @escaping @Sendable (LogEntry) -> String) { self.body = body }
    public func format(_ entry: LogEntry) -> String { body(entry) }
}

/**
 Encodes the entry as one JSON object with sorted keys and a Unix timestamp in seconds.
 Absent prefix and backtrace fields are omitted. Example:
 ```json
 {"channel":"Network","file":"Client.m","function":"send()","level":"error","line":42,"message":"Timed out","metadata":{},"timestamp":42}
 ```
 */
public struct JSONFormatter: LogFormatter {
    public init() {}
    public func format(_ entry: LogEntry) -> String {
        var fields: [String: Any] = [
            "timestamp": entry.timestamp.timeIntervalSince1970, "channel": entry.channel,
            "level": String(describing: entry.level), "message": entry.message,
            "metadata": entry.metadata, "file": entry.file, "function": entry.function, "line": entry.line,
        ]
        fields["prefix"] = entry.prefix
        fields["backtrace"] = entry.backtrace
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
