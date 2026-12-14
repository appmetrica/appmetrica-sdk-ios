/**
 A destination for structured log entries, such as a file or an application's own logger.

 App-installed outputs filter and write on a bounded serial queue per registration.
 Reinstalling an output does not cancel pending callbacks from its previous registration;
 protect state shared across registrations.
 */
public protocol LogOutput: Sendable {
    /// A stable key used to remove or replace this output within a log system.
    /// Installing another output with the same identifier replaces the previous one.
    var identifier: String { get }

    /**
     Returns whether this output wants a message the channel already allows. Defaults to `true`.
     For example, an error-only output can reject warnings, but cannot enable errors for a muted channel.
     For app registrations this runs after entry construction, immediately before writing.
     */
    func accepts(channel: String, level: LogLevel) -> Bool

    /// Receives the same immutable entry as every other accepting output. Use its fields directly
    /// for structured logging, or render it with a ``LogFormatter`` for a text destination.
    func write(_ entry: LogEntry)
}

public extension LogOutput {
    /// Accepts every channel and level that passes the log system's settings.
    func accepts(channel: String, level: LogLevel) -> Bool { true }
}

/**
 Adapts closures into a log destination without requiring a custom ``LogOutput`` type.
 The writer receives a structured entry, so it can forward fields without parsing formatted text.

 For example, add a writer for errors and fatal events while keeping the existing outputs:
 ```swift
 let errors = BlockLogOutput(identifier: "app.errors", accepts: { _, level in
     level == .error || level == .fatal
 }) { entry in
     print("[\(entry.channel)] \(entry.message)")
 }
 LogSystem.shared.setOutputs([errors], mode: .append)
 ```
 */
public struct BlockLogOutput: LogOutput {
    /// The caller-supplied key used to replace or remove this destination.
    public let identifier: String
    /// Tests whether this destination wants the channel and level.
    private let filter: @Sendable (String, LogLevel) -> Bool
    /// Delivers the entry to the caller's destination.
    private let writer: @Sendable (LogEntry) -> Void

    /**
     Creates an output; install it with ``LogSystem/setOutputs(_:mode:)`` to start receiving entries.

     - Parameters:
       - identifier: A stable name for this destination within the log system.
       - accepts: An optional filter, applied after the channel settings. Omit it to accept all eligible entries.
       - write: Called on the registration's queue after the filter accepts the entry.
     */
    public init(identifier: String, accepts: @escaping @Sendable (String, LogLevel) -> Bool = { _, _ in true },
                write: @escaping @Sendable (LogEntry) -> Void) {
        self.identifier = identifier
        filter = accepts
        writer = write
    }

    /// Returns the filter's decision for this channel and level.
    public func accepts(channel: String, level: LogLevel) -> Bool { filter(channel, level) }

    /// Passes the entry directly to the writer without formatting or reapplying the filter.
    public func write(_ entry: LogEntry) { writer(entry) }
}

/// Controls which existing destinations are kept by ``LogSystem/setOutputs(_:mode:)``.
public enum LogOutputInstallationMode: Sendable {
    /// Keeps existing outputs and adds the supplied ones. A matching identifier replaces its previous output.
    case append

    /// Replaces all installed outputs, including application-provided ones. An empty list removes them all.
    case replaceAll
}
