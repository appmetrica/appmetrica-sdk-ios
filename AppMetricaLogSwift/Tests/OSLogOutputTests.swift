@testable import AppMetricaLogSwift
import os.log
import XCTest

final class OSLogOutputTests: XCTestCase {
    func testCustomOutputReceivesFullMessageAlongsideOSLog() {
        let text = String(repeating: "🍏е\u{301}", count: 4096)
        let collector = LogCollector()
        let output = BlockLogOutput(identifier: "app") { collector.add($0) }
        let system = LogSystem(outputs: [OSLogOutput(), output])
        system.logger(channel: "large").error(text)
        collector.waitForCount(1)
        XCTAssertEqual(collector.entries.map(\.message), [text])
    }

    func testMessageRepresentationRespectsUTF8ByteLimit() {
        for size in [895, 896] {
            let text = String(repeating: "a", count: size)
            XCTAssertEqual(OSLogOutput.representation(text), text)
        }

        let marker = " … [897 bytes]"
        let prefixLength = 896 - marker.utf8.count
        let ascii = String(repeating: "a", count: 897)
        XCTAssertEqual(OSLogOutput.representation(ascii), ascii.prefix(prefixLength) + marker)

        // The byte budget ends one byte into the four-byte scalar.
        let prefix = String(repeating: "a", count: prefixLength - 1)
        let unicode = prefix + "🍏" + String(repeating: "b", count: 897 - prefix.utf8.count - "🍏".utf8.count)
        XCTAssertEqual(OSLogOutput.representation(unicode), prefix + marker)
    }

    func testMapsLogLevelsToOSLogTypes() {
        let output = OSLogOutput()
        let expected: [LogLevel: OSLogType] = [
            .verbose: .debug, .debug: .debug, .info: .info, .notice: .default,
            .warning: .default, .error: .error, .fatal: .fault,
        ]
        XCTAssertEqual(Set(expected.keys), Set(LogLevel.allCases))
        for (level, type) in expected {
            XCTAssertEqual(output.type(for: level), type, "Incorrect OSLog type for \(level)")
        }
    }

    func testCategorySelectionAtCacheLimit() {
        let output = OSLogOutput()
        let fallback = output.osLog(for: "")
        let first = output.osLog(for: "channel-1")
        XCTAssertTrue(output.osLog(for: "channel-1") === first)

        var categories = Set([ObjectIdentifier(first)])
        for index in 2...64 {
            categories.insert(ObjectIdentifier(output.osLog(for: "channel-\(index)")))
        }
        XCTAssertEqual(categories.count, 64)
        XCTAssertFalse(categories.contains(ObjectIdentifier(fallback)))
        XCTAssertTrue(output.osLog(for: "channel-65") === fallback)
        XCTAssertTrue(output.osLog(for: "channel-1") === first)
    }
}
