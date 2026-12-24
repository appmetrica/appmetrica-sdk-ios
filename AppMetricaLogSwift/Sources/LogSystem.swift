import Foundation

/**
 Routes channel logs to the outputs registered with this system.

 Configure `LogSystem.shared` to change SDK logging. A separately created system
 has its own channel settings and outputs; it does not change the shared system.
 */
public final class LogSystem: @unchecked Sendable {
    /// The system used by SDK loggers, initially configured with an OSLog output.
    public static let shared: LogSystem = {
        let system = LogSystem()
        system.installSDKOutputs([OSLogOutput()], mode: .append)
        return system
    }()
    private static let standardFileCapture = FileLogCapture(file: FileOutput())

    /// Pairs an output with the identifier read at registration, before acquiring the lock.
    /// Replacement and removal compare stored identifiers without calling into the output under the lock.
    private struct RegisteredOutput {
        let identifier: String
        let delivery: Delivery

        enum Delivery {
            case sdk(any LogOutput)
            case app(BufferedLogOutput)
        }

        func shouldBuildEntry(channel: String, level: LogLevel) -> Bool {
            switch delivery {
            case .sdk(let output): return output.accepts(channel: channel, level: level)
            case .app:
                // The app's filter may reenter the SDK. Build the entry now and run
                // the filter on the output's queue, immediately before write().
                return true
            }
        }

        func write(_ entry: LogEntry, from system: LogSystem) {
            switch delivery {
            case .sdk(let output):
                output.write(entry)
            case .app(let buffer):
                buffer.enqueue { output in
                    DeliveryContext.withGuard(system, fallbackKey: system.recursionKey) {
                        if output.accepts(channel: entry.channel, level: entry.level) {
                            output.write(entry)
                        }
                    }
                }
            }
        }
    }

    private let lock = ConfigurationLock()
    // Per-system key for the thread dictionary when DeliveryContext cannot create its pthread key.
    private let recursionKey = "io.appmetrica.log." + UUID().uuidString
    private var configurationStore = LogConfigurationStore()
    private var loggingEnabled = true
    private var assertionHandler: (@Sendable (AssertionFailureRecord) -> Void)?
    private var registeredOutputs: [RegisteredOutput] = []
    private let clock: @Sendable () -> Date
    private let captureBacktrace: @Sendable () -> String?

    /// Creates an independent system with no outputs unless supplied.
    /// The clock and optional backtrace are sampled on the caller, before app output filters.
    public init(outputs: [any LogOutput] = [], clock: @escaping @Sendable () -> Date = { Date() },
                backtrace: @escaping @Sendable () -> String? = { LogSystem.defaultBacktrace() }) {
        self.clock = clock
        self.captureBacktrace = backtrace
        setOutputs(outputs, mode: .append)
    }

    /// Enables or mutes log output for this system, regardless of channel settings.
    /// Re-enabling preserves the configured channels and outputs.
    public func setLoggingEnabled(_ enabled: Bool) {
        lock.withWriteLock { loggingEnabled = enabled }
    }

    /// Configures all channels or a single channel. Channel settings take precedence over
    /// global settings, and both override the SDK's activation and module defaults.
    public func configure(scope: LogConfigurationScope, _ settings: LogSetting...) {
        configure(source: .app(scope), settings: settings)
    }

    /// Updates the selected configuration layer on behalf of the SDK.
    @_spi(AppMetricaInternal)
    public func configure(source: ConfigurationSource, _ settings: LogSetting...) {
        configure(source: source, settings: settings)
    }

    private func configure(source: ConfigurationSource, settings: [LogSetting]) {
        lock.withWriteLock { configurationStore.update(source: source, settings: settings) }
    }

    /// Registers outputs by identifier. Use `.append` to keep outputs with other identifiers,
    /// or `.replaceAll` to discard the previous list. For repeated identifiers, the last output wins.
    /// Each registration filters and writes asynchronously. A supplied buffer keeps its queue and capacity;
    /// other outputs have room for 128 outstanding entries and drop the newest when full.
    public func setOutputs(_ outputs: [any LogOutput], mode: LogOutputInstallationMode) {
        let incoming = outputs.map { output in
            let buffer = output as? BufferedLogOutput ?? BufferedLogOutput(output)
            return RegisteredOutput(identifier: buffer.identifier, delivery: .app(buffer))
        }
        install(incoming, mode: mode)
    }

    /// Only for SDK-owned destinations with SDK-owned callbacks and formatters.
    func installSDKOutputs(_ outputs: [any LogOutput], mode: LogOutputInstallationMode) {
        install(outputs.map { RegisteredOutput(identifier: $0.identifier, delivery: .sdk($0)) }, mode: mode)
    }

    private func install(_ incoming: [RegisteredOutput], mode: LogOutputInstallationMode) {
        let previous = lock.withWriteLock {
            let previous = registeredOutputs
            var updated = mode == .append ? previous : []
            for registration in incoming {
                updated.removeAll { $0.identifier == registration.identifier }
                updated.append(registration)
            }
            registeredOutputs = updated
            return previous
        }
        // Release displaced outputs outside the lock. Their deinit may call back into logging.
        withExtendedLifetime(previous) {}
    }

    /**
     Adds the process-wide file capture to this system without changing channel settings.
     All participating systems share one writer and one snapshot. Removing the output
     from this system does not stop the others. Use a separate ``FileOutput`` for a private directory.
     To export without stopping the capture:
     ```swift
     let capture = LogSystem.shared.addFileCapture()
     let files = try await capture.exportFiles()
     ```
     */
    @discardableResult
    public func addFileCapture() -> FileLogCapture {
        let capture = Self.standardFileCapture
        installSDKOutputs([capture.buffer], mode: .append)
        return capture
    }

    /// Removes all registered outputs. To mute delivery without removing them, use `setLoggingEnabled(false)`.
    public func disableAllOutputs() { setOutputs([], mode: .replaceAll) }

    /// Unregisters the output with this identifier. Does nothing if no output matches.
    public func removeOutput(identifier: String) {
        let previous = lock.withWriteLock {
            let previous = registeredOutputs
            registeredOutputs.removeAll { $0.identifier == identifier }
            return previous
        }
        withExtendedLifetime(previous) {}
    }

    /**
     Builds one entry on the caller after checking system and channel settings. SDK-owned outputs
     may filter before construction. App registrations filter and write on their own bounded queues.
     */
    public func log(channel: String, level: LogLevel, message: () -> String,
                    metadata: () -> [String: String] = { [:] },
                    file: () -> String, function: () -> String, line: UInt,
                    addBacktrace: Bool = false) {
        guard let (config, candidates) = route(channel: channel, level: level) else { return }

        DeliveryContext.withGuard(self, fallbackKey: recursionKey) {
            func makeEntry() -> LogEntry {
                let fields = metadata()
                return LogEntry(timestamp: clock(), channel: channel, level: level, message: message(),
                                metadata: config.metadata(merging: fields),
                                prefix: config.prefix, file: file(), function: function(), line: line,
                                backtrace: addBacktrace ? captureBacktrace() : nil)
            }
            if candidates.count == 1 {
                let registration = candidates[0]
                if registration.shouldBuildEntry(channel: channel, level: level) {
                    registration.write(makeEntry(), from: self)
                }
            } else {
                let eligibleOutputs = candidates.filter { $0.shouldBuildEntry(channel: channel, level: level) }
                guard !eligibleOutputs.isEmpty else { return }
                let entry = makeEntry()
                for registration in eligibleOutputs { registration.write(entry, from: self) }
            }
        }
    }

    /// Takes a consistent snapshot so output filters and writers run without the lock.
    private func route(channel: String, level: LogLevel) -> (LogConfiguration, [RegisteredOutput])? {
        lock.withReadLock {
            guard loggingEnabled, !registeredOutputs.isEmpty else { return nil }
            let config = configurationStore[channel]
            guard config.enabled, config.levels.contains(LogLevelMask(level)) else { return nil }
            return (config, registeredOutputs)
        } ?? nil
    }
}

// MARK: - Diagnostics

/// The channel, message, and source location passed to the internal assertion handler.
@_spi(AppMetricaDiagnostics)
public struct AssertionFailureRecord: Sendable {
    public let channel: String
    public let message: String
    public let file: String
    public let function: String
    public let line: UInt
}

extension LogSystem {
    /// Skips the first four frames of the current thread's stack and returns up to five more,
    /// followed by the number omitted, if any. Returns `nil` if no frames remain after the skip.
    public static func defaultBacktrace() -> String? {
        let stack = Thread.callStackSymbols.dropFirst(4)
        guard !stack.isEmpty else { return nil }
        var lines = Array(stack.prefix(5))
        if stack.count > 5 { lines.append("(skipped \(stack.count - 5) rows)") }
        return lines.joined(separator: "\n")
    }

    /// Replaces the synchronous diagnostics callback; nil restores log-only behavior.
    @_spi(AppMetricaDiagnostics)
    public func setAssertionFailureHandler(_ handler: (@Sendable (AssertionFailureRecord) -> Void)?) {
        let previous = lock.withWriteLock {
            let previous = assertionHandler
            assertionHandler = handler
            return previous
        }
        // Objects captured by the old handler may log from deinit; release them outside the lock.
        withExtendedLifetime(previous) {}
    }

    /// Opt in from an internal host to Swift's standard debug assertion behavior.
    @_spi(AppMetricaDiagnostics)
    public func enableAssertions() {
        setAssertionFailureHandler { failure in
            Swift.assertionFailure("[\(failure.channel)] \(failure.message) (\(failure.file):\(failure.line), \(failure.function))")
        }
    }

    /// Remove any diagnostics callback without changing error logging.
    @_spi(AppMetricaDiagnostics)
    public func disableAssertions() {
        setAssertionFailureHandler(nil)
    }

    func reportAssertionFailure(channel: String, message: () -> String, file: () -> String,
                                function: () -> String, line: UInt) {
        guard let handler = lock.withReadLock({ assertionHandler }) else { return }
        guard let handler else {
            log(channel: channel, level: .error, message: message, file: file, function: function, line: line)
            return
        }
        DeliveryContext.withGuard(self, activity: .assertion, fallbackKey: recursionKey) {
            guard let failure = DeliveryContext.withDeliverySuppressed(self, fallbackKey: recursionKey, {
                AssertionFailureRecord(channel: channel, message: message(), file: file(),
                                       function: function(), line: line)
            }) else { return }
            // Inside an output callback, log skips redelivery but the handler still receives the failure.
            log(channel: channel, level: .error, message: { failure.message }, file: { failure.file },
                function: { failure.function }, line: line)
            DeliveryContext.withDeliverySuppressed(self, fallbackKey: recursionKey) { handler(failure) }
        }
    }
}
