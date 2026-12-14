@testable import AppMetricaLogSwift
import XCTest

enum OutputTestEntry {
    static func make(_ message: String, timestamp: Date = Date(timeIntervalSince1970: 0)) -> LogEntry {
        LogEntry(timestamp: timestamp, channel: "Network", level: .error, message: message,
                 metadata: [:], prefix: "SDK", file: "Client.m", function: "send()", line: 42, backtrace: nil)
    }

    static func timedOut() throws -> LogEntry {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = DateComponents(year: 2020, month: 1, day: 15, hour: 14, minute: 5, second: 9)
        let time = try XCTUnwrap(calendar.date(from: components)).addingTimeInterval(0.0371)
        return make("Timed out", timestamp: time)
    }
}
