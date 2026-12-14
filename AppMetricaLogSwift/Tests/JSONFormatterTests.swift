import AppMetricaLogSwift
import XCTest

final class JSONFormatterTests: XCTestCase {
    func testEncodesSourceLineMessageAndUnixTimestamp() throws {
        let entry = OutputTestEntry.make("sample", timestamp: Date(timeIntervalSince1970: 42))
        let data = Data(JSONFormatter().format(entry).utf8)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["line"] as? Int, 42)
        XCTAssertEqual(json["message"] as? String, "sample")
        XCTAssertEqual(json["timestamp"] as? Double, 42)
    }
}
