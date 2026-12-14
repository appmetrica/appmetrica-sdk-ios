@testable import AppMetricaLogSwift
import XCTest

final class ConfigurationLockTests: XCTestCase {
    func testFailedInitializationUsesOneExclusiveLockForReadsAndWrites() {
        final class Counter: @unchecked Sendable {
            let lock = ConfigurationLock(initialize: { _ in EAGAIN })
            var value = 0 // Accessed only under lock.
        }
        let counter = Counter()
        let iterations = 1_000

        DispatchQueue.concurrentPerform(iterations: iterations) { index in
            // Both paths are exclusive on the fallback, so even these increments must serialize.
            if index.isMultiple(of: 2) {
                counter.lock.withReadLock { counter.value += 1 }
            } else {
                counter.lock.withWriteLock { counter.value += 1 }
            }
        }

        XCTAssertEqual(counter.lock.withReadLock { counter.value }, iterations)
        XCTAssertEqual(counter.lock.withWriteLock { counter.value }, iterations)
    }

    func testFailedAcquisitionSkipsBodyAndUnlockAndNextAttemptCanSucceed() {
        let lock = ConfigurationLock()
        var events: [String] = []
        func attempt(_ result: Int32) -> Int? {
            lock.withLock(acquire: { _ in events.append("acquire"); return result },
                          unlock: { _ in events.append("unlock"); return 0 }) {
                events.append("body")
                return 42
            }
        }

        for error in [EAGAIN, EDEADLK] {
            XCTAssertNil(attempt(error))
            XCTAssertEqual(events, ["acquire"])
            events.removeAll()
        }
        XCTAssertEqual(attempt(0), 42)
        XCTAssertEqual(events, ["acquire", "body", "unlock"])
    }
}
