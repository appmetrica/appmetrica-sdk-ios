@testable import AppMetricaLogSwift
import XCTest

final class ConsoleOutputTests: XCTestCase {
    func testDefaultFormatUsesEntryLocalTime() throws {
        let pipe = Pipe()
        let entry = try OutputTestEntry.timedOut()
        ConsoleOutput().write(entry, to: pipe.fileHandleForWriting.fileDescriptor)
        try pipe.fileHandleForWriting.close()
        XCTAssertEqual(pipe.fileHandleForReading.readDataToEndOfFile(), Data("14:05:09:037 SDK send():42 Timed out\n".utf8))
        XCTAssertEqual(DefaultFormatter().format(entry), "SDK send():42 Timed out")
    }

    func testPreservesEmptyASCIIAndUnicodeRecords() throws {
        let pipe = Pipe()
        let console = ConsoleOutput(formatter: BlockFormatter { $0.message })
        for message in ["", "Hello log", "Привет йогурт"] {
            console.write(OutputTestEntry.make(message), to: pipe.fileHandleForWriting.fileDescriptor)
        }
        try pipe.fileHandleForWriting.close()
        XCTAssertEqual(pipe.fileHandleForReading.readDataToEndOfFile(), Data("\nHello log\nПривет йогурт\n".utf8))
    }

    func testConcurrentWritesPreserveWholeLines() throws {
        let pipe = Pipe()
        let writer = pipe.fileHandleForWriting
        let descriptor = writer.fileDescriptor
        let console = ConsoleOutput(formatter: BlockFormatter { $0.message })
        // Exceed atomic pipe-write size to exercise the output's own serialization.
        let messages = (0..<16).map { String(repeating: "[\($0)]", count: 8192) }
        DispatchQueue.global().async {
            DispatchQueue.concurrentPerform(iterations: messages.count) { i in
                console.write(OutputTestEntry.make(messages[i]), to: descriptor)
            }
            writer.closeFile()
        }
        // Drain concurrently so a full pipe never blocks the test's reader behind its writers.
        let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
        let lines = try XCTUnwrap(String(data: bytes, encoding: .utf8)).components(separatedBy: "\n")
        XCTAssertEqual(lines.last, "")
        XCTAssertEqual(lines.dropLast().sorted(), messages.sorted())
    }
}
