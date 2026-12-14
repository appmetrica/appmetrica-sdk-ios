@testable import AppMetricaLogSwift
import XCTest

final class DeliveryContextTests: XCTestCase {
    func testNestedSystemsRestorePreviousDeliveryOnReturn() {
        let a = LogSystem()
        let b = LogSystem()
        var delivered: [String] = []

        DeliveryContext.withGuard(a, fallbackKey: "a") {
            delivered.append("outer A")
            DeliveryContext.withGuard(b, fallbackKey: "b") {
                delivered.append("nested B")
                DeliveryContext.withGuard(a, fallbackKey: "a") { XCTFail("A is already active") }
            }
            DeliveryContext.withGuard(a, fallbackKey: "a") { XCTFail("A is still active after B returns") }
            DeliveryContext.withGuard(b, fallbackKey: "b") { delivered.append("next B") }
        }
        DeliveryContext.withGuard(a, fallbackKey: "a") { delivered.append("next A") }

        XCTAssertEqual(delivered, ["outer A", "nested B", "next B", "next A"])
    }

    func testSameSystemCanDeliverOnAnotherThreadWhileActive() {
        let system = LogSystem()
        let delivered = DispatchSemaphore(value: 0)
        var entered = false
        DeliveryContext.withGuard(system, fallbackKey: "shared") {
            entered = true
            Thread.detachNewThread {
                DeliveryContext.withGuard(system, fallbackKey: "shared") { delivered.signal() }
            }
            XCTAssertEqual(delivered.wait(timeout: .now() + 5), .success)
        }
        XCTAssertTrue(entered)
    }
}
