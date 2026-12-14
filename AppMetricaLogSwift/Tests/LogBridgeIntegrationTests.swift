import AppMetricaLog
@testable import AppMetricaLogSwift
import XCTest

final class LogBridgeIntegrationTests: XCTestCase {
    func testHostOwnsRoutingFromBothLanguagesWithoutChannelSetup() {
        let collector = LogCollector()
        let system = LogSystem.shared
        system.setOutputs([BlockLogOutput(identifier: "test") { collector.add($0) }], mode: .replaceAll)
        let channel = "LogBridgeIntegrationTests.network"
        defer {
            system.configure(source: .library(channel: channel), .reset)
            system.installSDKOutputs([OSLogOutput()], mode: .replaceAll)
        }
        let configurator = LogConfigurator()
        configurator.setChannel(channel, enabled: false)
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
