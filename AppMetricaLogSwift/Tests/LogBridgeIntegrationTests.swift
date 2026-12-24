import AppMetricaFMDB
import AppMetricaLog
@_spi(AppMetricaInternal) @testable import AppMetricaLogSwift
import XCTest

final class LogBridgeIntegrationTests: XCTestCase {
    func testFileCaptureExportsOnlyAllowedDatabaseErrorsWithoutThePath() async throws {
        let system = LogSystem.shared
        let channel = "AppMetricaFMDB"
        let scope = LogConfigurationScope.channel(channel)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let capture = FileLogCapture(file: FileOutput(directory: directory, formatter: JSONFormatter()))
        system.setOutputs([capture.buffer], mode: .replaceAll)
        defer {
            system.setLoggingEnabled(true)
            system.configure(scope: scope, .reset)
            ObjCLogBridge.applyActivationLogsEnabled(nil)
            system.installSDKOutputs([OSLogOutput()], mode: .replaceAll)
            try? FileManager.default.removeItem(at: directory)
        }

        ObjCLogBridge.applyActivationLogsEnabled(false)
        let path = directory.appendingPathComponent("missing/private.sqlite").path
        system.setLoggingEnabled(false)
        XCTAssertFalse(AMAFMDatabase(path: path).open())
        system.setLoggingEnabled(true)
        system.configure(scope: scope, .enabled(false))
        XCTAssertFalse(AMAFMDatabase(path: path).open())
        let muted = try await capture.exportFiles()
        XCTAssertTrue(muted.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))

        system.configure(scope: scope, .reset)
        XCTAssertFalse(AMAFMDatabase(path: path).open())
        let files = try await capture.exportFiles()
        let url = try XCTUnwrap(files.first)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(text.split(separator: "\n").count, 1)
        let record = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(record["channel"] as? String, channel)
        XCTAssertEqual(record["level"] as? String, "error")
        XCTAssertTrue(try XCTUnwrap(record["message"] as? String).contains("Could not open database"))
        XCTAssertFalse(text.contains("private.sqlite"))
    }

    func testActivationChangesOnlySharedLevelsAndPreservesAppSettingsAndMute() {
        let system = LogSystem.shared
        let channel = "LogBridgeIntegrationTests.activation"
        let collector = LogCollector()
        let buffer = BufferedLogOutput(BlockLogOutput(identifier: channel) { collector.add($0) })
        let isolated = LogSystem(outputs: [buffer])
        system.setOutputs([buffer], mode: .replaceAll)
        defer {
            ObjCLogBridge.applyActivationLogsEnabled(nil)
            system.configure(source: .library(channel: channel), .reset)
            system.configure(scope: .global, .reset)
            system.installSDKOutputs([OSLogOutput()], mode: .replaceAll)
            system.setLoggingEnabled(true)
        }

        let logger = system.logger(channel: channel)
        system.setLoggingEnabled(false)
        ObjCLogBridge.applyActivationLogsEnabled(true)
        logger.error("muted")
        system.setLoggingEnabled(true)
        logger.info("development")
        isolated.logger(channel: channel).info("not shared")
        system.configure(scope: .global, .levels(.production))
        logger.info("filtered by host app")
        logger.notice("promoted event")
        system.configure(scope: .global, .reset)
        ObjCLogBridge.setChannel(channel, verbose: true)
        ObjCLogBridge.applyActivationLogsEnabled(false)
        logger.info("filtered")
        system.configure(scope: .global, .levels(.info))
        ObjCLogBridge.applyActivationLogsEnabled(false)
        logger.info("app")
        system.configure(scope: .global, .reset)
        ObjCLogBridge.applyActivationLogsEnabled(nil)
        logger.info("library")
        buffer.flush()
        XCTAssertEqual(collector.entries.map(\.message), ["development", "promoted event", "app", "library"])
    }

    func testClearingActivationLevelsPreservesOtherActivationSettings() {
        let system = LogSystem.shared
        let channel = "LogBridgeIntegrationTests.inheritLevels"
        let collector = LogCollector()
        let output = BlockLogOutput(identifier: channel) { collector.add($0) }
        system.installSDKOutputs([output], mode: .replaceAll)
        defer {
            system.configure(source: .activation, .reset)
            system.configure(source: .library(channel: channel), .reset)
            system.installSDKOutputs([OSLogOutput()], mode: .replaceAll)
        }

        let logger = system.logger(channel: channel)
        system.configure(source: .library(channel: channel), .enabled(false), .levels(.info))
        system.configure(source: .activation, .enabled(true), .prefix(.set("SDK")), .metadata(["env": "test"]))
        ObjCLogBridge.applyActivationLogsEnabled(false)
        logger.info("filtered")
        logger.notice("production")
        ObjCLogBridge.applyActivationLogsEnabled(nil)
        logger.info("inherited")

        let entries = collector.entries
        XCTAssertEqual(entries.map(\.message), ["production", "inherited"])
        XCTAssertEqual(entries.map(\.prefix), ["SDK", "SDK"])
        XCTAssertEqual(entries.map(\.metadata), [["env": "test"], ["env": "test"]])
    }

    func testHostOwnsRoutingFromBothLanguagesWithoutChannelSetup() {
        let collector = LogCollector()
        let system = LogSystem.shared
        system.setOutputs([BlockLogOutput(identifier: "test") { collector.add($0) }], mode: .replaceAll)
        let channel = "LogBridgeIntegrationTests.network"
        defer {
            system.configure(source: .library(channel: channel), .reset)
            system.installSDKOutputs([OSLogOutput()], mode: .replaceAll)
        }
        ObjCLogBridge.setChannel(channel, verbose: false)
        func emitBoth() {
            LogFacade.sharedLog().logMessage(toChannel: channel, level: .error, file: #file, function: #function,
                                             line: #line, addBacktrace: false, message: "offline")
            Logger(channel: channel).error("from Swift")
        }
        emitBoth()
        collector.waitForCount(2)
        XCTAssertEqual(collector.entries.map(\.message), ["offline", "from Swift"])
        XCTAssertEqual(collector.entries.first?.channel, channel)
        XCTAssertEqual(collector.entries.first?.level, .error)
        system.disableAllOutputs()
        emitBoth()
        XCTAssertEqual(collector.entries.count, 2)
    }
}
