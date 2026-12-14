import AppMetricaLogSwift
import Foundation
import XCTest

final class LogCollector: @unchecked Sendable {
    private let lock = NSCondition()
    private var records: [LogEntry] = []

    func add(_ entry: LogEntry) {
        lock.lock()
        defer { lock.unlock() }
        records.append(entry)
        lock.broadcast()
    }

    func waitForCount(_ count: Int, file: StaticString = #filePath, line: UInt = #line) {
        lock.lock()
        defer { lock.unlock() }
        let deadline = Date().addingTimeInterval(5)
        while records.count < count {
            if !lock.wait(until: deadline) && records.count < count {
                XCTFail("Received \(records.count) entries, expected \(count)", file: file, line: line)
                return
            }
        }
    }

    var entries: [LogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return records
    }
}
