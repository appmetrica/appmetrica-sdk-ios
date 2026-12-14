/**
 A channel-specific entry point for SDK diagnostics.

 A logger uses the current configuration and outputs of its ``LogSystem``.
 Creating one does not register the channel or enable any levels.
 The logging methods capture the caller's file, function, and line by default.

 ```swift
 let logger = LogSystem.shared.logger(channel: "AppMetricaNetwork")
 logger.log(level: .error, message: "Request failed", metadata: ["attempt": "2"])
 ```

 If called from `sendRequest()` on line 42, the default formatter produces:

 ```text
 sendRequest():42 Request failed
 ```

 The formatter omits metadata from the text; a custom output can still read
 `entry.metadata["attempt"]`.
 */
public final class Logger: Sendable {
    private let channel: String
    private let system: LogSystem

    /**
     Creates a logger for the given channel.

     - Parameters:
       - channel: The name used for channel configuration and output filtering.
       - system: The system that routes this logger's entries. Defaults to the shared SDK system.
     */
    public init(channel: String, system: LogSystem = .shared) {
        self.channel = channel
        self.system = system
    }

    /**
     Logs a structured message at the specified level.

     The message and metadata are evaluated on the caller after channel filtering,
     before any app output filters. Avoid relying on side effects in either expression.

     - Parameters:
       - level: The severity used by channel and output filters.
       - message: The text of the entry.
       - metadata: Fields for this entry; these override configured values with the same keys.
       - addBacktrace: Whether to request a backtrace for this entry.
       - file: The caller's file identifier.
       - function: The caller's function name.
       - line: The caller's line number.
     */
    public func log(level: LogLevel, message: @autoclosure () -> String,
                    metadata: @autoclosure () -> [String: String] = [:],
                    addBacktrace: Bool = false,
                    file: StaticString = #fileID, function: StaticString = #function, line: UInt = #line) {
        system.log(channel: channel, level: level, message: message, metadata: metadata,
                   file: { file.description }, function: { function.description }, line: line, addBacktrace: addBacktrace)
    }

    /// Logs fine-grained execution details at the verbose level.
    public func verbose(_ str: @autoclosure () -> String, file: StaticString = #fileID,
                       line: UInt = #line, function: StaticString = #function) {
        log(level: .verbose, message: str(), file: file, function: function, line: line)
    }

    /**
     Reports an invariant violation that the caller has already detected.

     By default this behaves like an error log and returns. If the system has a
     diagnostics handler, it notifies the handler even when log output is disabled.
     Keep any recovery or early return at the call site.
     */
    public func assertionFailure(_ message: @autoclosure () -> String,
                                 file: StaticString = #fileID, function: StaticString = #function, line: UInt = #line) {
        system.reportAssertionFailure(channel: channel, message: message, file: { file.description },
                                      function: { function.description }, line: line)
    }

    /// Logs a diagnostic message at the debug level.
    public func debug(_ str: @autoclosure () -> String, file: StaticString = #fileID,
                       line: UInt = #line, function: StaticString = #function) {
        log(level: .debug, message: str(), file: file, function: function, line: line)
    }

    /// Logs an informational message at the info level.
    public func info(_ str: @autoclosure () -> String, file: StaticString = #fileID,
                       line: UInt = #line, function: StaticString = #function) {
        log(level: .info, message: str(), file: file, function: function, line: line)
    }

    /// Logs a noteworthy event at the notice level.
    public func notice(_ str: @autoclosure () -> String, file: StaticString = #fileID,
                       line: UInt = #line, function: StaticString = #function) {
        log(level: .notice, message: str(), file: file, function: function, line: line)
    }

    /// Logs a warning about an unexpected or degraded condition.
    public func warning(_ str: @autoclosure () -> String, file: StaticString = #fileID,
                       line: UInt = #line, function: StaticString = #function) {
        log(level: .warning, message: str(), file: file, function: function, line: line)
    }

    /// Logs a failure at the error level without notifying the assertion handler.
    public func error(_ str: @autoclosure () -> String, file: StaticString = #fileID,
                       line: UInt = #line, function: StaticString = #function) {
        log(level: .error, message: str(), file: file, function: function, line: line)
    }

    /// Logs at the fatal level; unlike Swift's `fatalError`, this method does not terminate the process.
    public func fatal(_ str: @autoclosure () -> String, file: StaticString = #fileID,
                       line: UInt = #line, function: StaticString = #function) {
        log(level: .fatal, message: str(), file: file, function: function, line: line)
    }

    /// Logs the error's `String(describing:)` representation at the error level.
    public func error(_ error: Error, file: StaticString = #fileID, line: UInt = #line,
                      function: StaticString = #function) {
        log(level: .error, message: String(describing: error), file: file, function: function, line: line)
    }
}

public extension LogSystem {
    /// Creates a logger that routes entries for the given channel through this system.
    func logger(channel: String) -> Logger { Logger(channel: channel, system: self) }
}
