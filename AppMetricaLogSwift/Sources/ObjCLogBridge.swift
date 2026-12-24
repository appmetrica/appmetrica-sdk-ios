import Foundation

/// Forwards Objective-C facade calls to the shared Swift log system.
/// Objective-C sees this class as `AMASwiftLogBridge`; Swift callers normally use `Logger` and `LogSystem` directly.
@objc(AMASwiftLogBridge)
public final class ObjCLogBridge: NSObject, Sendable {
    private override init() { super.init() }

    /// Routes a message with the caller's source location. Unknown raw levels are ignored.
    /// If needed, the router evaluates the message synchronously while the caller's variadic arguments are valid.
    @objc(writeChannel:level:file:function:line:backtrace:message:)
    public static func write(channel: String, rawLevel: Int, file: UnsafePointer<CChar>?,
                             function: UnsafePointer<CChar>?, line: UInt, backtrace: Bool, message: () -> String) {
        guard let level = LogLevel(rawValue: rawLevel) else { return }
        LogSystem.shared.log(channel: channel, level: level, message: message,
                             file: { fileName(file) },
                             function: { function.map(String.init(cString:)) ?? "" }, line: line,
                             addBacktrace: backtrace)
    }

    /// Reports an assertion as an error log. An installed diagnostics handler also receives the
    /// failure independently of log filtering; without a handler this is just an error log.
    @objc(reportAssertionFailureToChannel:file:function:line:message:)
    public static func reportAssertionFailure(channel: String, file: UnsafePointer<CChar>?,
                                              function: UnsafePointer<CChar>?, line: UInt, message: () -> String) {
        LogSystem.shared.reportAssertionFailure(channel: channel, message: message, file: { fileName(file) },
                                                function: { function.map(String.init(cString:)) ?? "" }, line: line)
    }

    /// Sets the activation log levels. Pass nil to restore inherited levels.
    @_spi(AppMetricaInternal)
    @objc(applyActivationLogsEnabled:)
    public static func applyActivationLogsEnabled(_ enabled: NSNumber?) {
        let setting: LogSetting = enabled.map { .levels($0.boolValue ? .development : .production) } ?? .inheritLevels
        LogSystem.shared.configure(source: .activation, setting)
    }

    /// Sets the library's channel preset: development when verbose, production otherwise.
    /// Application-level overrides still take precedence.
    @_spi(AppMetricaInternal)
    @objc(setChannel:verbose:)
    public static func setChannel(_ channel: String, verbose: Bool) {
        LogSystem.shared.configure(source: .library(channel: channel), .levels(verbose ? .development : .production))
    }

    /**
     Installs an Objective-C output. Its filter receives the channel and level name;
     its writer receives a dictionary for each accepted entry. Both run on the registration's queue.
     Pass `replace: true` to replace all outputs; otherwise only an output with the same identifier is replaced.
     */
    @objc(installOutput:replace:filter:writer:)
    public static func install(identifier: String, replace: Bool,
                               filter: @escaping @Sendable (String, String) -> Bool,
                               writer: @escaping @Sendable (NSDictionary) -> Void) {
        let output = BlockLogOutput(identifier: identifier, accepts: { channel, level in
            filter(channel, String(describing: level))
        }) { writer(Self.record($0)) }
        LogSystem.shared.setOutputs([output], mode: replace ? .replaceAll : .append)
    }

    /// Removes the output with this identifier, leaving the other outputs in place.
    @objc(removeOutput:)
    public static func removeOutput(_ identifier: String) { LogSystem.shared.removeOutput(identifier: identifier) }

    /// Enables all levels globally and appends stderr and a synchronous file for diagnostic runs.
    /// The file write finishes before the caller returns, even if the host exits immediately afterwards.
    @_spi(AppMetricaDiagnostics)
    @objc public static func enableConsoleAndFileDiagnostics() {
        let system = LogSystem.shared
        system.installSDKOutputs([ConsoleOutput(), FileOutput()], mode: .append)
        system.configure(scope: .global, .enabled(true), .levels(.all))
    }

    /// Removes every installed output. Unlike muting the system, this does not preserve the destinations.
    @objc public static func disableAllOutputs() { LogSystem.shared.disableAllOutputs() }

    /// Returns the last component of the caller's null-terminated POSIX path, or an empty string for nil.
    private static func fileName(_ file: UnsafePointer<CChar>?) -> String {
        guard let file else { return "" }
        // 47 is ASCII '/'. Start after the last slash so only the filename becomes a Swift string.
        return String(cString: strrchr(file, 47).map { UnsafePointer($0.advanced(by: 1)) } ?? file)
    }

    /// Converts an entry to the Objective-C writer's dictionary, omitting absent backtrace and prefix values.
    private static func record(_ entry: LogEntry) -> NSDictionary {
        var record: [String: Any] = [
            "channel": entry.channel, "level": String(describing: entry.level), "message": entry.message,
            "timestamp": entry.timestamp, "metadata": entry.metadata,
            "file": entry.file, "function": entry.function, "line": entry.line,
        ]
        record["backtrace"] = entry.backtrace
        record["prefix"] = entry.prefix
        return record as NSDictionary
    }
}
