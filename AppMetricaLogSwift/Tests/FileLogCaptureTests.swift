@testable import AppMetricaLogSwift
import XCTest

final class FileLogCaptureTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    func testExportWaitsForPendingWritesAndKeepsSnapshotWhileLoggingContinues() async throws {
        let kept = LogCollector()
        let system = LogSystem(outputs: [BlockLogOutput(identifier: "existing") { kept.add($0) }])
        let entered = expectation(description: "buffer is processing the last entry")
        let release = DispatchSemaphore(value: 0)
        let file = FileOutput(directory: directory, formatter: BlockFormatter { entry in
            if entry.message == "before export" {
                entered.fulfill()
                XCTAssertEqual(release.wait(timeout: .now() + 5), .success)
            }
            return entry.message
        })
        let capture = FileLogCapture(file: file)
        system.setOutputs([capture.buffer], mode: .append)
        let logger = system.logger(channel: "test")
        let empty = try await capture.exportFiles()
        XCTAssertTrue(empty.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))

        logger.error("before export")
        await fulfillment(of: [entered], timeout: 5)
        let started = expectation(description: "snapshot requested")
        let finished = DispatchSemaphore(value: 0)
        let export = Task {
            started.fulfill()
            defer { finished.signal() }
            return try await capture.exportFiles()
        }
        await fulfillment(of: [started], timeout: 5)
        XCTAssertEqual(finished.wait(timeout: .now() + 0.1), .timedOut)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        release.signal()

        let first = try await export.value
        let original = try XCTUnwrap(first.first)
        defer { try? FileManager.default.removeItem(at: original.deletingLastPathComponent()) }
        XCTAssertEqual(first.map(\.lastPathComponent), ["appmetrica-0.log"])
        let bytes = try Data(contentsOf: original)
        XCTAssertEqual(String(decoding: bytes, as: UTF8.self), "before export\n")

        logger.error("after export")
        let second = try await capture.exportFiles()
        let latest = try XCTUnwrap(second.first)
        defer { try? FileManager.default.removeItem(at: latest.deletingLastPathComponent()) }
        XCTAssertNotEqual(original.deletingLastPathComponent(), latest.deletingLastPathComponent())
        XCTAssertEqual(try Data(contentsOf: original), bytes)
        XCTAssertEqual(try String(contentsOf: latest, encoding: .utf8), "before export\nafter export\n")
        kept.waitForCount(2)
        XCTAssertEqual(kept.entries.map(\.message), ["before export", "after export"])
    }

    func testSnapshotCopiesOnlyRetainedLogsInOrderAndRejectsSymlink() async throws {
        let system = LogSystem(outputs: [])
        let file = FileOutput(directory: directory, rotationThresholdBytes: 2, maxFiles: 2,
                              formatter: BlockFormatter { $0.message })
        let capture = FileLogCapture(file: file)
        system.setOutputs([capture.buffer], mode: .append)
        for message in ["A", "B", "C"] { system.logger(channel: "test").error(message) }
        let manager = FileManager.default
        let unrelated = directory.appendingPathComponent("notes.txt")
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("private".utf8).write(to: unrelated)
        let files = try await capture.exportFiles()
        let first = try XCTUnwrap(files.first)
        defer { try? manager.removeItem(at: first.deletingLastPathComponent()) }
        XCTAssertEqual(files.map(\.lastPathComponent), ["appmetrica-0.log", "appmetrica-1.log"])
        XCTAssertEqual(try files.map { try String(contentsOf: $0, encoding: .utf8) }, ["C\n", "B\n"])

        let slot = directory.appendingPathComponent("appmetrica-1.log")
        try manager.removeItem(at: slot)
        try manager.createSymbolicLink(at: slot, withDestinationURL: unrelated)
        do {
            _ = try await capture.exportFiles()
            XCTFail("A symlink must not be exported")
        } catch {
            XCTAssertEqual((error as NSError).domain, NSPOSIXErrorDomain)
            XCTAssertEqual((error as NSError).code, Int(EINVAL))
        }
    }

    func testSystemsSharePendingWritesButRegisterAndRemoveCaptureIndependently() async throws {
        let system = LogSystem()
        let first = system.addFileCapture()
        let other = LogSystem()
        let second = other.addFileCapture()
        XCTAssertTrue(first === second)
        let buffer = first.buffer
        let entered = expectation(description: "capture queue is blocked")
        let release = DispatchSemaphore(value: 0)
        let gate = Task {
            try await buffer.performAfterPendingWrites {
                entered.fulfill()
                XCTAssertEqual(release.wait(timeout: .now() + 5), .success)
            }
        }
        await fulfillment(of: [entered], timeout: 5)

        let logger = system.logger(channel: "test")
        let marker = UUID().uuidString
        XCTAssertTrue(system.addFileCapture() === first)
        logger.error("\(marker):before")
        other.logger(channel: "test").error("\(marker):other")
        system.removeOutput(identifier: buffer.identifier)
        logger.error("\(marker):detached")
        other.logger(channel: "test").error("\(marker):still connected")
        XCTAssertTrue(system.addFileCapture() === second)
        logger.error("\(marker):after")
        release.signal()
        try await gate.value

        let files = try await second.exportFiles()
        let url = try XCTUnwrap(files.first)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let lines = try files.reversed().flatMap { try String(contentsOf: $0, encoding: .utf8).components(separatedBy: "\n") }
        let messages = lines.compactMap { line in line.range(of: marker).map { String(line[$0.lowerBound...]) } }
        XCTAssertEqual(messages, ["\(marker):before", "\(marker):other", "\(marker):still connected", "\(marker):after"])
    }
}
