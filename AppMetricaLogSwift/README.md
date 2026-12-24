# AppMetricaLogSwift

Configure diagnostic logs that the [AppMetrica SDK](../README.md) routes through `LogSystem` from Swift and Objective-C. By default, `LogSystem` writes only to Apple's unified log (OSLog, subsystem `io.appmetrica`): no stderr output, no files.

Database diagnostics use the `AppMetricaFMDB` channel. Enabling additional diagnostics does not turn on SQL tracing. Logging settings do not affect analytics events or crash reports.

## Quick start

For SDK-wide diagnostics, set `areLogsEnabled` (`logsEnabled` in Objective-C) on your main configuration before activation:

```swift
configuration.areLogsEnabled = true
AppMetrica.activate(with: configuration)
```

`true` selects `.development`; explicitly setting `false` selects `.production`, not silence. Leave the property unset to inherit module defaults.

The main reporter inherits this flag. Set `areLogsEnabled = true` on an additional reporter to log its app event lifecycle at `.notice` instead of `.info` without changing SDK-wide levels. This makes those messages eligible at `.production`; channel and output filters still apply. Both levels can include event names and parameters in the system log. Do not include sensitive data in events.

For finer control, add the `AppMetricaLogSwift` product to your [app target](../README.md#installation) and configure `LogSystem.shared` before activation. For example, to troubleshoot the network module:

```swift
import AppMetricaLogSwift

let logs = LogSystem.shared
logs.configure(scope: .global, .levels(.production))
logs.configure(scope: .channel("AppMetricaNetwork"), .levels(.all))
logs.setOutputs([ConsoleOutput()], mode: .append)
```

This enables every level for the network channel and keeps other channels at production levels unless the app overrides them. Accepted entries also go to stderr. To mute all channels, call `logs.setLoggingEnabled(false)`; pass `true` to resume without losing settings or outputs.

## Choose which entries to log

| Levels | What gets through |
| --- | --- |
| `.production` (default) | `.notice`, `.error`, `.fatal` |
| `.development` | Production levels plus `.info` and `.warning` |
| `.all` / `.none` | Every level (including `.verbose` and `.debug`) / no levels |
| `[.warning, .fatal]` | Exactly those levels, not a severity threshold |

Use `.global` for all channels or `.channel(name)` for one. For each setting, a channel override takes precedence over a global override. Both take precedence over `areLogsEnabled` (levels only), then module defaults and finally SDK defaults. Outputs can further filter only the entries that pass the channel's checks.

```swift
let logs = LogSystem.shared
let network = LogConfigurationScope.channel("AppMetricaNetwork")
logs.configure(scope: network, .prefix(.set("Network")), .metadata(["build": "beta"]))
logs.configure(scope: network, .inheritLevels) // Inherit levels; keep prefix and metadata.
```

Metadata merges by key; values on the entry win. Use `.enabled(false)` to mute one channel, `.prefix(.clear)` to suppress an inherited prefix, or `.reset` to discard all overrides in the selected layer. See [all settings and reset options](Sources/Configuration/LogSetting.swift).

## Choose where logs go

| When you need… | Use |
| --- | --- |
| Device diagnostics in Console or Xcode | Keep the default `OSLogOutput()`. Its text is public; do not log secrets. |
| A test runner that captures stderr | `ConsoleOutput()`. For one JSON object per line, use `ConsoleOutput(formatter: JSONFormatter())`. |
| Files to inspect or share after reproducing an issue | Call `LogSystem.shared.addFileCapture()` and keep the returned capture to [export a snapshot](#collect-diagnostics). For custom formatting, install a `FileOutput` with `setOutputs`. |
| Your app's existing backend | Install a `BlockLogOutput` or implement [LogOutput](Sources/Outputs/LogOutput.swift). The writer receives a structured `LogEntry`, not formatted text. |

`.append` keeps other outputs; `.replaceAll` replaces **every** destination. Reusing an identifier replaces that output. Use `removeOutput(identifier:)` to remove one or `disableAllOutputs()` to remove all.

Objective-C apps can install or remove outputs on the same shared system through [AMALogFacade](../AppMetricaLog/Sources/include/AppMetricaLog/AMALogFacade.h).

App-installed outputs filter and write asynchronously, so SDK logging does not wait for your backend. A full buffer drops the newest entry, and pending entries may be lost if the app exits.

[FileOutput](Sources/Outputs/FileOutput.swift) appends across launches and keeps five files by default. `rotationThresholdBytes` (default: 1 MiB) controls when to start a new file, not its maximum size. A single entry larger than the threshold is written in full. A full [buffer](Sources/Outputs/BufferedLogOutput.swift) drops the newest entry.

If you lower `maxFiles`, export any older archives you need first. On its first write, the new output deletes regular `appmetrica-N.log` archives beyond the limit, even if no rotation is needed.

## Collect diagnostics

**Watch a connected iPhone live (no code changes).** Open Console on your Mac, select the iPhone, click **Start**, and filter by subsystem `io.appmetrica`. Then reproduce the issue. This uses the default OSLog output; you do not need to add `ConsoleOutput`, which writes to stderr.

**Export files without stopping logging.** Call `addFileCapture()` before reproducing the issue. It adds a shared file output without changing channel levels or disabling OSLog. If several log systems use it, the snapshot contains entries from all of them. Removing it from one system leaves the others connected.

```swift
import AppMetricaLogSwift

let capture = LogSystem.shared.addFileCapture()

let files = try await capture.exportFiles()
```

`files` contains URLs for temporary copies of the current and rotated log files, newest first.

The standard capture writes to `Caches/io.appmetrica.logs`. For an independent journal, use `FileOutput(directory:)` or `FileOutput.buffered(directory:)`. Give each active `FileOutput` its own directory: replacing an output does not wait for its pending writes to finish.

## Forward to apple/swift-log

If your app uses swift-log, add this adapter to the app target and call `routeSDKLogs(to:)` with your existing logger. The SDK itself does not depend on swift-log or call `LoggingSystem.bootstrap`.

```swift
import AppMetricaLogSwift
import Logging

struct SwiftLogOutput: LogOutput {
    let identifier = "app.swift-log"
    let logger: Logging.Logger

    func accepts(channel: String, level: AppMetricaLogSwift.LogLevel) -> Bool {
        swiftLogLevel(level) >= logger.logLevel
    }

    func write(_ entry: LogEntry) {
        var metadata = entry.metadata.mapValues(Logging.Logger.MetadataValue.string)
        if let prefix = entry.prefix { metadata["appmetrica.prefix"] = .string(prefix) }
        if let trace = entry.backtrace { metadata["appmetrica.backtrace"] = .string(trace) }
        logger.log(level: swiftLogLevel(entry.level), "\(entry.message)", metadata: metadata,
                   source: entry.channel, file: entry.file, function: entry.function, line: entry.line)
    }

    private func swiftLogLevel(_ level: AppMetricaLogSwift.LogLevel) -> Logging.Logger.Level {
        switch level {
        case .verbose: return .trace
        case .debug: return .debug
        case .info: return .info
        case .notice: return .notice
        case .warning: return .warning
        case .error: return .error
        case .fatal: return .critical
        }
    }
}

func routeSDKLogs(to appLogger: Logging.Logger) {
    let logs = LogSystem.shared
    logs.configure(scope: .global, .levels(.all))
    logs.setOutputs([SwiftLogOutput(logger: appLogger)], mode: .replaceAll)
}
```

The adapter checks the app logger's level before forwarding the entry, including its metadata and original source location. Use `.append` instead of `.replaceAll` to keep OSLog as well.

[MIT License](../LICENSE)
