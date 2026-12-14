import Foundation

/// An immutable log event delivered to each accepting ``LogOutput``.
public struct LogEntry: Sendable {
    /// When the entry was created, not when it was written.
    public let timestamp: Date
    /// The channel used for routing and filtering.
    public let channel: String
    /// The event's severity.
    public let level: LogLevel
    /// The message before formatting.
    public let message: String
    /// Merged metadata; call-site values override configured values.
    public let metadata: [String: String]
    /// The configured prefix, if any.
    public let prefix: String?
    /// The caller's file identifier, not necessarily a full path.
    public let file: String
    /// The calling function or method.
    public let function: String
    /// The caller's line number.
    public let line: UInt
    /// The stack trace, if requested and available.
    public let backtrace: String?
}
