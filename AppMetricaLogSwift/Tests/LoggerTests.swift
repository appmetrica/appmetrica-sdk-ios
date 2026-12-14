import XCTest
@_spi(AppMetricaDiagnostics) import AppMetricaLogSwift

final class LoggerTests: XCTestCase {
    func testAssertionLogsThenNotifiesOnlyTheExplicitHandler() throws {
        let collector = LogCollector()
        let buffer = BufferedLogOutput(BlockLogOutput(identifier: "collector") { collector.add($0) })
        let system = LogSystem(outputs: [buffer])
        let logger = system.logger(channel: "storage")
        logger.assertionFailure("default behavior")

        let notified = expectation(description: "assertion handler")
        let expectedFile = #fileID
        let expectedFunction = #function
        system.setAssertionFailureHandler { failure in
            // The error must already be enqueued; the callback itself remains synchronous.
            buffer.flush()
            XCTAssertEqual(collector.entries.last?.message, "broken invariant")
            XCTAssertEqual(collector.entries.last?.line, failure.line)
            XCTAssertEqual(failure.message, "broken invariant")
            XCTAssertEqual(failure.channel, "storage")
            XCTAssertEqual(failure.file, expectedFile)
            XCTAssertEqual(failure.function, expectedFunction)
            logger.error("handler log must not be delivered")
            notified.fulfill()
        }
        logger.error("ordinary error")
        var evaluations = 0
        func message() -> String {
            evaluations += 1
            logger.error("message formatting must not deliver logs")
            return "broken invariant"
        }
        let expectedLine: UInt = #line + 1
        logger.assertionFailure(message())
        wait(for: [notified], timeout: 1)
        XCTAssertEqual(evaluations, 1)
        let entry = try XCTUnwrap(collector.entries.last)
        XCTAssertEqual(entry.file, expectedFile)
        XCTAssertEqual(entry.function, expectedFunction)
        XCTAssertEqual(entry.line, expectedLine)

        system.disableAssertions()
        logger.assertionFailure("after reset")
        collector.waitForCount(4)
        XCTAssertEqual(collector.entries.map(\.message), ["default behavior", "ordinary error", "broken invariant", "after reset"])
        XCTAssertTrue(collector.entries.allSatisfy { $0.level == .error })
    }

    func testAssertionHandlerIsIndependentOfLoggingAndMessageStaysLazyWhenUnused() {
        let system = LogSystem(outputs: [BlockLogOutput(identifier: "unexpected") { _ in XCTFail("Logging is off") }])
        let logger = system.logger(channel: "test")
        system.setLoggingEnabled(false)
        var evaluations = 0
        func message() -> String { evaluations += 1; return "muted" }
        logger.assertionFailure(message())
        XCTAssertEqual(evaluations, 0)

        let notified = expectation(description: "muted assertion")
        system.setAssertionFailureHandler { failure in
            XCTAssertEqual(failure.message, "muted")
            system.setAssertionFailureHandler(nil)
            notified.fulfill()
        }
        logger.assertionFailure(message())
        wait(for: [notified], timeout: 1)
        logger.assertionFailure(message())
        XCTAssertEqual(evaluations, 1)
    }

    func testAssertionsFromOutputCallbacksNotifyWithoutRedelivering() {
        let system = LogSystem()
        let logger = system.logger(channel: "test")
        let fromFilter = expectation(description: "assertion from filter")
        let fromWriter = expectation(description: "assertion from writer")
        system.setAssertionFailureHandler { failure in
            switch failure.message {
            case "filter": fromFilter.fulfill()
            case "writer": fromWriter.fulfill()
            default: XCTFail("Unexpected nested assertion"); return
            }
            logger.assertionFailure("nested")
            logger.error("handler log")
        }
        let buffer = BufferedLogOutput(BlockLogOutput(identifier: "callbacks", accepts: { _, _ in
            logger.assertionFailure("filter")
            return true
        }) { _ in logger.assertionFailure("writer") })
        let records = LogCollector()
        let observer = BufferedLogOutput(BlockLogOutput(identifier: "observer") { records.add($0) })
        system.setOutputs([buffer, observer], mode: .append)
        defer {
            system.disableAssertions()
            system.disableAllOutputs()
        }

        logger.error("original")
        buffer.flush()
        observer.flush()
        wait(for: [fromFilter, fromWriter], timeout: 1, enforceOrder: true)
        XCTAssertEqual(records.entries.map(\.message), ["original"])
    }

    func testAssertionMessageCannotReenterTheSameSystem() {
        let system = LogSystem(outputs: [])
        let logger = system.logger(channel: "storage")
        let notified = expectation(description: "only the outer assertion reaches the handler")
        system.setAssertionFailureHandler { failure in
            XCTAssertEqual(failure.message, "outer")
            notified.fulfill()
        }

        func nestedMessage() -> String {
            XCTFail("The nested assertion must not evaluate its message")
            return "nested"
        }
        func outerMessage() -> String {
            logger.assertionFailure(nestedMessage())
            return "outer"
        }

        logger.assertionFailure(outerMessage())
        wait(for: [notified], timeout: 1)
    }

    func testSeverityMethodsForwardStructuredEventsAndCallSite() {
        enum Failure: Error { case offline }

        let collector = LogCollector()
        let system = LogSystem(outputs: [BlockLogOutput(identifier: "collector") { collector.add($0) }])
        system.configure(source: .app(.global), .levels(.all))
        let logger = Logger(channel: "network", system: system)
        var expectedLines: [UInt] = []
        func record(_ write: Void, line: UInt = #line) { expectedLines.append(line) }
        record(logger.verbose("first"))
        record(logger.debug("debug"))
        record(logger.info("info"))
        record(logger.notice("notice"))
        record(logger.warning("warning"))
        record(logger.error("error"))
        record(logger.fatal("fatal"))
        record(logger.error(Failure.offline))
        record(logger.log(level: .debug, message: "structured"))
        collector.waitForCount(expectedLines.count)
        let entries = collector.entries
        XCTAssertEqual(entries.map(\.level), [.verbose, .debug, .info, .notice, .warning, .error, .fatal, .error, .debug])
        XCTAssertEqual(entries.map(\.message), ["first", "debug", "info", "notice", "warning", "error", "fatal", "offline", "structured"])
        XCTAssertEqual(entries.map(\.line), expectedLines)
        for entry in entries {
            XCTAssertEqual(entry.channel, "network", entry.message)
            XCTAssertEqual(entry.file, #fileID, entry.message)
            XCTAssertEqual(entry.function, #function, entry.message)
        }
    }
}
