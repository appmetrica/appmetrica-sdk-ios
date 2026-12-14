@testable import AppMetricaLogSwift
import XCTest

final class BufferedLogOutputTests: XCTestCase {
    func testNestedLogCanReachAnotherBufferButCannotReturnToAnEarlierBuffer() {
        let system = LogSystem()
        let logger = system.logger(channel: "test")
        let first = LogCollector()
        let second = LogCollector()
        let a = BufferedLogOutput(BlockLogOutput(identifier: "A") { entry in
            first.add(entry)
            if entry.message == "seed" { logger.error("from A") }
        })
        let b = BufferedLogOutput(BlockLogOutput(identifier: "B") { entry in
            second.add(entry)
            if entry.message == "from A" { logger.error("from B") }
        })
        // Exercise the standalone buffers' ancestry guard, independently of app callback isolation.
        system.installSDKOutputs([a, b], mode: .replaceAll)
        defer { system.disableAllOutputs() }

        // Start only at A; drain each possible hop before checking the next independent log.
        a.write(OutputTestEntry.make("seed"))
        a.flush()
        b.flush()
        a.flush()

        logger.error("independent")
        a.flush()
        b.flush()
        XCTAssertEqual(first.entries.map(\.message), ["seed", "independent"])
        XCTAssertEqual(second.entries.map(\.message), ["from A", "independent"])
        XCTAssertEqual(a.droppedCount, 0)
        XCTAssertEqual(b.droppedCount, 0)
    }

    func testRegisteredBufferGuardsNestedWritesForTheWholeSystem() {
        let system = LogSystem()
        let logger = system.logger(channel: "test")
        let deliveries = LogCollector()
        let other = LogCollector()
        let nestedLogReturned = expectation(description: "nested log was routed")
        let buffered = BufferedLogOutput(BlockLogOutput(identifier: "buffered") { entry in
            deliveries.add(entry)
            if entry.message == "original" {
                logger.error("nested")
                nestedLogReturned.fulfill()
            }
        })
        let observer = BlockLogOutput(identifier: "observer") { other.add($0) }
        system.setOutputs([observer, buffered], mode: .replaceAll)
        defer { system.disableAllOutputs() }

        logger.error("original")
        wait(for: [nestedLogReturned], timeout: 5)
        buffered.flush()
        XCTAssertEqual(deliveries.entries.map(\.message), ["original"])
        other.waitForCount(1)
        XCTAssertEqual(other.entries.map(\.message), ["original"])
        XCTAssertEqual(buffered.droppedCount, 0)
    }

    func testFlushReturnsWhenCalledFromDeliveryQueue() {
        let flushReturned = expectation(description: "flush returned inside write")
        // A synchronous callback lets the wrapped output call its wrapper without a mutable capture.
        let callbacks = LogSystem()
        let logger = callbacks.logger(channel: "test")
        let buffered = BufferedLogOutput(BlockLogOutput(identifier: "buffered") { _ in logger.error("flush") })
        callbacks.installSDKOutputs([BlockLogOutput(identifier: "callback") { _ in
            buffered.flush()
            flushReturned.fulfill()
        }], mode: .replaceAll)
        defer { callbacks.disableAllOutputs() }

        buffered.write(OutputTestEntry.make("entry"))
        wait(for: [flushReturned], timeout: 5)
    }

    func testDropsNewestWhenFullAndResumesAfterFlush() {
        let collector = LogCollector()
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let output = BufferedLogOutput(BlockLogOutput(identifier: "slow") { entry in
            if entry.message == "first" {
                entered.signal()
                XCTAssertEqual(release.wait(timeout: .now() + 5), .success)
            }
            collector.add(entry)
        }, capacity: 2)

        output.write(OutputTestEntry.make("first"))
        XCTAssertEqual(entered.wait(timeout: .now() + 5), .success)
        output.write(OutputTestEntry.make("queued"))
        output.write(OutputTestEntry.make("dropped"))
        XCTAssertEqual(output.droppedCount, 1)

        let flushing = DispatchSemaphore(value: 0)
        let flushed = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            flushing.signal()
            output.flush()
            XCTAssertEqual(collector.entries.map(\.message), ["first", "queued"])
            flushed.signal()
        }
        XCTAssertEqual(flushing.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(flushed.wait(timeout: .now() + 0.05), .timedOut)
        release.signal()
        XCTAssertEqual(flushed.wait(timeout: .now() + 5), .success)

        output.write(OutputTestEntry.make("after flush"))
        output.flush()
        XCTAssertEqual(collector.entries.map(\.message), ["first", "queued", "after flush"])
        XCTAssertEqual(output.droppedCount, 1)
    }
}
