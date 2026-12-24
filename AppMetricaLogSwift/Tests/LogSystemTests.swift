@_spi(AppMetricaInternal) @testable import AppMetricaLogSwift
import XCTest

final class LogSystemTests: XCTestCase {

    func testAppScopesAndSDKLayersResolveIndependently() {
        let collector = LogCollector()
        let output = BufferedLogOutput(BlockLogOutput(identifier: "test") { collector.add($0) })
        let system = LogSystem(outputs: [output])
        let logger = system.logger(channel: "network")
        system.configure(scope: .channel("network"), .levels(.error))
        system.configure(scope: .global, .metadata(["env": "app"]))
        system.configure(source: .activation, .levels(.info), .prefix(.set("activation")))
        system.configure(source: .library(channel: "network"), .levels(.debug), .prefix(.set("module")))

        logger.info("filtered")
        logger.error("channel")
        system.configure(scope: .channel("network"), .inheritLevels)
        logger.info("inherited")
        system.configure(scope: .channel("network"), .metadata(["key": "channel"]))
        system.configure(source: .activation, .reset)
        logger.info("filtered")
        logger.debug("restored")
        output.flush()

        let entries = collector.entries
        XCTAssertEqual(entries.map(\.message), ["channel", "inherited", "restored"])
        XCTAssertEqual(entries.map(\.prefix), ["activation", "activation", "module"])
        XCTAssertEqual(entries.last?.metadata, ["env": "app", "key": "channel"])
    }

    func testAppFilterAndWriterMayReenterSDKWithoutBlockingTheCaller() {
        for blockFilter in [true, false] {
            let system = LogSystem()
            let logger = system.logger(channel: "test")
            let callerReturned = DispatchSemaphore(value: 0)
            let completed = expectation(description: "callback after log returned")
            let records = LogCollector()
            let nested = system.logger(channel: "nested")
            let output = BlockLogOutput(identifier: "app", accepts: { channel, _ in
                guard channel != "nested" else { XCTFail("Callback reentered the same system"); return false }
                if blockFilter {
                    XCTAssertEqual(callerReturned.wait(timeout: .now() + 5), .success)
                }
                nested.error("nested filter log")
                return true
            }) { entry in
                if !blockFilter {
                    XCTAssertEqual(callerReturned.wait(timeout: .now() + 5), .success)
                }
                nested.error("nested writer log")
                records.add(entry)
                completed.fulfill()
            }
            system.setOutputs([output], mode: .append)
            logger.notice("initializing")
            callerReturned.signal()
            wait(for: [completed], timeout: 6)
            system.disableAllOutputs()
            XCTAssertEqual(records.entries.map(\.message), ["initializing"])
        }
    }

    func testFullAppBufferDoesNotWaitOrCancelPendingEntriesWhenReplaced() {
        let system = LogSystem()
        let logger = system.logger(channel: "test")
        let old = LogCollector()
        let new = LogCollector()
        let entered = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let slow = BufferedLogOutput(BlockLogOutput(identifier: "backend") { entry in
            if entry.message == "first" {
                entered.signal()
                XCTAssertEqual(resume.wait(timeout: .now() + 5), .success)
            }
            old.add(entry)
        }, capacity: 2)
        system.setOutputs([slow], mode: .append)
        logger.error("first")
        XCTAssertEqual(entered.wait(timeout: .now() + 5), .success)
        logger.error("queued")
        logger.error("full")
        system.setOutputs([BlockLogOutput(identifier: "backend") { new.add($0) }], mode: .append)
        logger.error("replacement")
        new.waitForCount(1)
        resume.signal()
        slow.flush()
        XCTAssertEqual(slow.droppedCount, 1)
        XCTAssertEqual(old.entries.map(\.message), ["first", "queued"])
        XCTAssertEqual(new.entries.map(\.message), ["replacement"])
    }

    func testRoutingDeliversOnlyEnabledLevels() {
        let records = LogCollector()
        let output = BufferedLogOutput(BlockLogOutput(identifier: "test") { records.add($0) })
        let system = LogSystem(outputs: [output])
        typealias Level = LogLevel
        func check(_ channel: String, _ expected: [Level], line: UInt = #line) {
            let start = records.entries.count
            let logger = system.logger(channel: channel)
            for level in Level.allCases { logger.log(level: level, message: "probe") }
            output.flush()
            XCTAssertEqual(records.entries.dropFirst(start).map(\.level), expected, line: line)
        }
        let library = ConfigurationSource.library(channel: "network")
        check("network", [.notice, .error, .fatal])
        let singleLevels: [Level: LogLevelMask] = [
            .verbose: .verbose, .debug: .debug, .info: .info, .notice: .notice,
            .warning: .warning, .error: .error, .fatal: .fatal,
        ]
        XCTAssertEqual(Set(singleLevels.keys), Set(Level.allCases))
        for (level, mask) in singleLevels {
            system.configure(source: library, .levels(mask))
            check("network", [level])
        }
        system.configure(source: library, .levels([.debug, .warning]))
        check("network", [.debug, .warning])
        system.configure(source: library, .levels(.development))
        check("network", [.info, .notice, .warning, .error, .fatal])
        system.configure(source: library, .levels([]))
        check("network", [])
        system.configure(source: library, .levels(.all))
        check("network", Level.allCases)
        system.configure(source: library, .enabled(false))
        check("network", [])
    }

    func testChannelFilteringPrecedesConstructionAndAppFilteringFollowsIt() {
        let system = LogSystem()
        let logger = system.logger(channel: "network")
        let collector = LogCollector()
        var messages = 0
        var fields = 0
        func message() -> String { messages += 1; return "state" }
        func metadata() -> [String: String] { fields += 1; return ["request": String(fields)] }
        func emit(_ level: LogLevel) {
            logger.log(level: level, message: message(), metadata: metadata())
        }

        emit(.error)
        XCTAssertEqual(messages, 0)
        XCTAssertEqual(fields, 0)
        let rejecting = BlockLogOutput(identifier: "filter", accepts: { _, _ in false }) { _ in XCTFail() }
        system.setOutputs([rejecting], mode: .append)
        emit(.error)
        let outputs = ["first", "second"].map { id in
            BlockLogOutput(identifier: id) { collector.add($0) }
        }
        system.setOutputs(outputs, mode: .replaceAll)
        system.configure(scope: .channel("network"), .levels(.warning))
        emit(.error)
        XCTAssertEqual(messages, 1)
        XCTAssertEqual(fields, 1)

        emit(.warning)
        XCTAssertEqual(messages, 2)
        XCTAssertEqual(fields, 2)
        collector.waitForCount(2)
        XCTAssertEqual(collector.entries.map(\.message), ["state", "state"])
        XCTAssertEqual(collector.entries.map(\.metadata), [["request": "2"], ["request": "2"]])
    }

    func testRecursiveWriteDoesNotInterruptDeliveryToOtherOutputs() {
        let system = LogSystem()
        let logger = system.logger(channel: "test")
        let collector = LogCollector()
        let recursive = BlockLogOutput(identifier: "recursive") { entry in
            if entry.message == "outer" { logger.error("nested") }
            collector.add(entry)
        }
        let other = BlockLogOutput(identifier: "other") { collector.add($0) }
        system.setOutputs([recursive, other], mode: .replaceAll)
        logger.error("outer")
        collector.waitForCount(2)
        XCTAssertEqual(collector.entries.map(\.message), ["outer", "outer"])
    }

    func testOutputCanRemoveItselfDuringDeliveryWithoutSkippingOtherOutputs() {
        let system = LogSystem()
        let removed = LogCollector()
        let remaining = LogCollector()
        let detached = expectation(description: "callback removed its registration")
        let first = BlockLogOutput(identifier: "first") { entry in
            removed.add(entry)
            system.removeOutput(identifier: "first")
            detached.fulfill()
        }
        let second = BlockLogOutput(identifier: "second") { remaining.add($0) }
        system.setOutputs([first, second], mode: .replaceAll)

        let logger = system.logger(channel: "test")
        logger.error("one")
        wait(for: [detached], timeout: 5)
        logger.error("two")
        remaining.waitForCount(2)

        XCTAssertEqual(removed.entries.map(\.message), ["one"])
        XCTAssertEqual(remaining.entries.map(\.message), ["one", "two"])
    }

    func testConcurrentDeliveryDuringReconfiguration() {
        let system = LogSystem()
        let stable = LogCollector()
        let variable = LogCollector()
        // Test reconfiguration without exhausting the admission limit.
        let primary = BufferedLogOutput(BlockLogOutput(identifier: "primary") { stable.add($0) }, capacity: 6000)
        let secondary = BufferedLogOutput(BlockLogOutput(identifier: "secondary") { variable.add($0) }, capacity: 6000)
        system.setOutputs([primary], mode: .replaceAll)
        let logger = system.logger(channel: "stress")
        DispatchQueue.concurrentPerform(iterations: 8) { worker in
            for i in 0..<1000 {
                switch worker {
                case 0:
                    if i.isMultiple(of: 2) { system.setOutputs([secondary], mode: .append) }
                    else { system.removeOutput(identifier: secondary.identifier) }
                case 1:
                    system.configure(source: .activation, i.isMultiple(of: 2) ? .levels(.development) : .reset)
                    system.configure(scope: .channel("stress"), .prefix(.set("p-\(i)")))
                default:
                    logger.error("\(worker):\(i)")
                }
            }
        }
        primary.flush()
        secondary.flush()
        let messages = Set(stable.entries.map(\.message))
        XCTAssertEqual(messages.count, 6000)
        XCTAssertEqual(stable.entries.count, 6000)
        let extra = variable.entries.map(\.message)
        XCTAssertEqual(Set(extra).count, extra.count)
        XCTAssertTrue(Set(extra).isSubset(of: messages))
    }

    func testLastOutputWinsForRepeatedIdentifierInOneInstallation() {
        let system = LogSystem()
        let first = BlockLogOutput(identifier: "same") { _ in XCTFail("Replaced output received a log") }
        let collector = LogCollector()
        let last = BlockLogOutput(identifier: "same") { collector.add($0) }
        system.setOutputs([first, last], mode: .replaceAll)
        system.logger(channel: "test").error("once")
        collector.waitForCount(1)
        XCTAssertEqual(collector.entries.map(\.message), ["once"])
    }

    func testRemovedOutputCanLogFromDeinit() {
        final class LoggingOnDeinit: LogOutput {
            let identifier = "transient"
            let logger: Logger
            init(logger: Logger) { self.logger = logger }
            func write(_ entry: LogEntry) {}
            deinit { logger.error("released") }
        }

        let collector = LogCollector()
        let system = LogSystem(outputs: [BlockLogOutput(identifier: "remaining") { collector.add($0) }])
        system.setOutputs([LoggingOnDeinit(logger: system.logger(channel: "test"))], mode: .append)

        let finished = expectation(description: "removal returned after reentrant deinit")
        DispatchQueue.global().async {
            system.removeOutput(identifier: "transient")
            finished.fulfill()
        }
        wait(for: [finished], timeout: 5)
        collector.waitForCount(1)
        XCTAssertEqual(collector.entries.map(\.message), ["released"])
    }

    func testProvidersAndMetadataPrecedenceOnAcceptedEntriesOnly() throws {
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            func increment() { lock.withLock { count += 1 } }
            var value: Int { lock.withLock { count } }
        }
        let clockCalls = Counter()
        let traceCalls = Counter()
        let collector = LogCollector()
        let time = Date(timeIntervalSince1970: 42)
        let outputs = ["first", "second"].map { id in BlockLogOutput(identifier: id) { collector.add($0) } }
        let system = LogSystem(outputs: outputs, clock: { clockCalls.increment(); return time },
                               backtrace: { traceCalls.increment(); return "trace" })
        let logger = system.logger(channel: "test")
        system.configure(scope: .global, .levels(.all), .prefix(.set("SDK")),
                         .metadata(["module": "network", "tag": "configured"]))
        system.setLoggingEnabled(false)
        var evaluated = false
        func message() -> String { evaluated = true; return "sample" }
        logger.log(level: .debug, message: message(), addBacktrace: true)
        XCTAssertFalse(evaluated)
        XCTAssertEqual(clockCalls.value, 0)
        XCTAssertEqual(traceCalls.value, 0)
        system.setLoggingEnabled(true)
        logger.debug("no backtrace")
        XCTAssertEqual(clockCalls.value, 1)
        XCTAssertEqual(traceCalls.value, 0)
        logger.log(level: .debug, message: message(), metadata: ["tag": "entry"], addBacktrace: true,
                   file: "Module/Example.swift", function: "run()", line: 8)
        XCTAssertEqual(clockCalls.value, 2)
        XCTAssertEqual(traceCalls.value, 1)
        collector.waitForCount(4)
        XCTAssertEqual(collector.entries.filter { $0.backtrace == nil }.count, 2)
        XCTAssertEqual(collector.entries.filter { $0.backtrace == "trace" }.count, 2)
        let entry = try XCTUnwrap(collector.entries.first { $0.backtrace == "trace" })
        XCTAssertEqual(entry.timestamp, time)
        XCTAssertEqual(entry.backtrace, "trace")
        XCTAssertEqual(entry.prefix, "SDK")
        XCTAssertEqual(entry.metadata, ["module": "network", "tag": "entry"])
        XCTAssertEqual(entry.file, "Module/Example.swift")
        XCTAssertEqual(entry.line, 8)
        XCTAssertEqual(entry.message, "sample")
    }
}
