@testable import AppMetricaLogSwift
import XCTest

final class FileOutputTests: XCTestCase {
    func testFileErrorIsReportedWithoutDisturbingOtherDestinations() throws {
        let existingFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("untouched".utf8).write(to: existingFile)
        defer { try? FileManager.default.removeItem(at: existingFile) }
        let failure = expectation(description: "cannot create directory over existing file")
        let collector = LogCollector()
        let output = FileOutput(directory: existingFile, onError: { _ in failure.fulfill() })
        let system = LogSystem(outputs: [output, BlockLogOutput(identifier: "app") { collector.add($0) }])
        system.logger(channel: "disk").error("still delivered")
        wait(for: [failure], timeout: 1)
        try output.close()
        system.logger(channel: "disk").error("after close")
        collector.waitForCount(2)
        XCTAssertEqual(collector.entries.map(\.message), ["still delivered", "after close"])
        XCTAssertEqual(try Data(contentsOf: existingFile), Data("untouched".utf8))
    }
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    private func makeOutput(rotationThresholdBytes: Int = 1024, maxFiles: Int = 2) -> FileOutput {
        FileOutput(directory: directory, rotationThresholdBytes: rotationThresholdBytes, maxFiles: maxFiles,
                   formatter: BlockFormatter { $0.message }, onError: { XCTFail(String(describing: $0)) })
    }

    private func contents(_ index: Int = 0) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent("appmetrica-\(index).log"))
    }

    // Persist a real prefix, then fail the next syscall without filling the simulator's disk.
    private func shortWriteThenNoSpace() -> (Int32, UnsafeRawPointer, Int) -> Int {
        var first = true
        return { fd, base, count in
            if first {
                first = false
                return Darwin.write(fd, base, min(8, count))
            }
            errno = ENOSPC
            return -1
        }
    }

    private func messagesInFile() throws -> [String] {
        try contents().split(separator: 0x0A).map { line in
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line)) as? [String: Any])
            return try XCTUnwrap(json["message"] as? String)
        }
    }

    func testPartialWriteRollsBackBeforeNextJSONRecord() throws {
        let failure = expectation(description: "partial write reported")
        let file = FileOutput(directory: directory, formatter: JSONFormatter()) { error in
            XCTAssertEqual((error as NSError).code, Int(ENOSPC))
            failure.fulfill()
        }
        file.write(OutputTestEntry.make("A"))
        let complete = try contents()
        file.write(OutputTestEntry.make("B"), writeBytes: shortWriteThenNoSpace())
        XCTAssertEqual(try contents(), complete)
        file.write(OutputTestEntry.make("C"))
        try file.close()
        wait(for: [failure], timeout: 1)
        XCTAssertEqual(try messagesInFile(), ["A", "C"])
    }

    func testFailedRollbackBlocksWritesAndRotationUntilRecovery() throws {
        let writeError = expectation(description: "original write error reported")
        let repairError = expectation(description: "failed repair reported on next entry")
        let file = FileOutput(directory: directory, rotationThresholdBytes: 1024, formatter: JSONFormatter()) { error in
            switch (error as NSError).code {
            case Int(ENOSPC): writeError.fulfill()
            case Int(EIO): repairError.fulfill()
            default: XCTFail("Unexpected error: \(error)")
            }
        }
        let cannotRepair: (FileHandle, UInt64) throws -> Void = { _, _ in
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        }
        file.write(OutputTestEntry.make("A"))
        let complete = try contents()
        file.write(OutputTestEntry.make("B"), writeBytes: shortWriteThenNoSpace(), restore: cannotRepair)
        let damaged = try contents()
        XCTAssertEqual(damaged.prefix(complete.count), complete)
        XCTAssertEqual(damaged.count, complete.count + 8)

        // This entry would rotate the damaged file if recovery did not run first.
        file.write(OutputTestEntry.make(String(repeating: "x", count: 1024)), writeBytes: Darwin.write,
                   restore: cannotRepair)
        XCTAssertEqual(try contents(), damaged)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["appmetrica-0.log"])

        file.write(OutputTestEntry.make("C"))
        try file.close()
        wait(for: [writeError, repairError], timeout: 1)
        XCTAssertEqual(try messagesInFile(), ["A", "C"])
    }

    func testDefaultDirectoryAndExplicitOverride() throws {
        let caches = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        XCTAssertEqual(try FileOutput().resolvedDirectory().path, caches.appendingPathComponent("io.appmetrica.logs").path)
        XCTAssertEqual(try FileOutput(directory: directory).resolvedDirectory(), directory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testDefaultFormatUsesEntryLocalTime() throws {
        let file = FileOutput(directory: directory, onError: { XCTFail(String(describing: $0)) })
        file.write(try OutputTestEntry.timedOut())
        try file.close()
        XCTAssertEqual(try contents(), Data("14:05:09:037 SDK send():42 Timed out\n".utf8))
    }

    func testBufferedFactoryWritesToRequestedDirectory() throws {
        let output = FileOutput.buffered(directory: directory, capacity: 1)
        XCTAssertEqual(output.identifier, "io.appmetrica.file")
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        output.write(try OutputTestEntry.timedOut())
        output.flush()
        XCTAssertEqual(try contents(), Data("14:05:09:037 SDK send():42 Timed out\n".utf8))
    }

    func testAppendingBufferedFilesWithDistinctIdentifiersKeepsBothDestinations() throws {
        let firstDirectory = directory.appendingPathComponent("first")
        let secondDirectory = directory.appendingPathComponent("second")
        let first = FileOutput.buffered(directory: firstDirectory, identifier: "file.first")
        let second = FileOutput.buffered(directory: secondDirectory, identifier: "file.second")
        let system = LogSystem(outputs: [first])
        system.setOutputs([second], mode: .append)

        system.logger(channel: "test").error("sent to both files")
        first.flush()
        second.flush()

        let firstBytes = try Data(contentsOf: firstDirectory.appendingPathComponent("appmetrica-0.log"))
        let secondBytes = try Data(contentsOf: secondDirectory.appendingPathComponent("appmetrica-0.log"))
        XCTAssertTrue(String(decoding: firstBytes, as: UTF8.self).hasSuffix("sent to both files\n"))
        XCTAssertEqual(secondBytes, firstBytes)
    }

    func testPreservesEmptyASCIIAndUnicodeRecords() throws {
        let file = makeOutput()
        for message in ["", "Hello log", "Привет йогурт"] { file.write(OutputTestEntry.make(message)) }
        try file.close()
        XCTAssertEqual(try contents(), Data("\nHello log\nПривет йогурт\n".utf8))
    }

    func testRotationKeepsNewestFilesAndDoesNotSplitOversizedRecord() throws {
        let file = makeOutput(rotationThresholdBytes: 4)
        for message in ["one", "two", "длинное сообщение"] { file.write(OutputTestEntry.make(message)) }
        try file.close()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
                       ["appmetrica-0.log", "appmetrica-1.log"])
        XCTAssertEqual(try contents(), Data("длинное сообщение\n".utf8))
        XCTAssertEqual(try contents(1), Data("two\n".utf8))
    }

    func testLowerMaxFilesPrunesOnlyCanonicalRegularArchivesOnFirstWriteWithoutRotating() throws {
        let manager = FileManager.default
        let first = makeOutput(rotationThresholdBytes: 2, maxFiles: 5)
        for message in ["A", "B", "C", "D", "E"] { first.write(OutputTestEntry.make(message)) }
        try first.close()

        let keep = ["notes.txt", "io_appmetrica-4.log", "appmetrica-02.log", "appmetrica-+3.log"]
        for name in keep { try Data(name.utf8).write(to: directory.appendingPathComponent(name)) }
        let link = directory.appendingPathComponent("appmetrica-5.log")
        try manager.createSymbolicLink(atPath: link.path, withDestinationPath: "notes.txt")
        let subdirectory = directory.appendingPathComponent("appmetrica-6.log")
        try manager.createDirectory(at: subdirectory, withIntermediateDirectories: false)
        let nested = subdirectory.appendingPathComponent("keep")
        try Data("nested".utf8).write(to: nested)

        let second = makeOutput(rotationThresholdBytes: 1024, maxFiles: 2)
        XCTAssertEqual(try contents(4), Data("A\n".utf8)) // Initialization must not remove anything.
        second.write(OutputTestEntry.make("F"))
        try second.close()

        let expected = keep + ["appmetrica-0.log", "appmetrica-1.log", "appmetrica-5.log", "appmetrica-6.log"]
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: directory.path).sorted(), expected.sorted())
        XCTAssertEqual(try contents(), Data("E\nF\n".utf8))
        XCTAssertEqual(try contents(1), Data("D\n".utf8))
        for name in keep {
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(name)), Data(name.utf8))
        }
        XCTAssertEqual(try manager.destinationOfSymbolicLink(atPath: link.path), "notes.txt")
        XCTAssertEqual(try Data(contentsOf: nested), Data("nested".utf8))
    }

    func testSingleSlotRotationReplacesCurrentFileWithoutCreatingAnArchive() throws {
        let file = makeOutput(rotationThresholdBytes: 2, maxFiles: 1)
        file.write(OutputTestEntry.make("A"))
        file.write(OutputTestEntry.make("B"))
        try file.close()

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["appmetrica-0.log"])
        XCTAssertEqual(try contents(), Data("B\n".utf8))
    }

    func testRotationMovesSparseSlotsInNumericOrder() throws {
        let file = makeOutput(rotationThresholdBytes: 2, maxFiles: 12)
        file.write(OutputTestEntry.make("A"))
        for index in [9, 10] {
            try Data("slot \(index)".utf8).write(to: directory.appendingPathComponent("appmetrica-\(index).log"))
        }

        file.write(OutputTestEntry.make("B"))
        try file.close()
        XCTAssertEqual(try contents(), Data("B\n".utf8))
        XCTAssertEqual(try contents(1), Data("A\n".utf8))
        XCTAssertEqual(try contents(10), Data("slot 9".utf8))
        XCTAssertEqual(try contents(11), Data("slot 10".utf8))
    }

    func testRotationOfThreeFullSlotsDiscardsOldestAndShiftsBothRetainedFiles() throws {
        let file = makeOutput(rotationThresholdBytes: 2, maxFiles: 3)
        for message in ["A", "B", "C", "D"] { file.write(OutputTestEntry.make(message)) }
        try file.close()

        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(),
                       ["appmetrica-0.log", "appmetrica-1.log", "appmetrica-2.log"])
        XCTAssertEqual(try contents(0), Data("D\n".utf8))
        XCTAssertEqual(try contents(1), Data("C\n".utf8))
        XCTAssertEqual(try contents(2), Data("B\n".utf8))
    }

    func testOpeningCurrentSlotLeavesDifferentlyCasedFileUntouched() throws {
        let manager = FileManager.default
        let alias = directory.appendingPathComponent("APPMETRICA-0.LOG")
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let original = Data("untouched".utf8)
        try original.write(to: alias)

        let caseSensitive = try XCTUnwrap(directory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
            .volumeSupportsCaseSensitiveNames)
        if !caseSensitive {
            let failure = expectation(description: "active slot resolves to a differently cased file")
            let file = FileOutput(directory: directory, formatter: BlockFormatter { $0.message }) { error in
                let error = error as NSError
                XCTAssertTrue((error.domain == NSPOSIXErrorDomain && error.code == Int(EEXIST))
                              || (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError))
                failure.fulfill()
            }
            file.write(OutputTestEntry.make("rejected"))
            wait(for: [failure], timeout: 1)
            XCTAssertEqual(try Data(contentsOf: alias), original)

            try manager.moveItem(at: alias, to: directory.appendingPathComponent("saved.log"))
            file.write(OutputTestEntry.make("recovered"))
            XCTAssertEqual(try contents(), Data("recovered\n".utf8))
        } else {
            let file = makeOutput()
            file.write(OutputTestEntry.make("accepted"))
            XCTAssertEqual(try contents(), Data("accepted\n".utf8))
            XCTAssertEqual(try Data(contentsOf: alias), original)
        }
    }

    func testRotationLeavesDifferentlyCasedDestinationUntouched() throws {
        let manager = FileManager.default
        let alias = directory.appendingPathComponent("APPMETRICA-1.LOG")
        try manager.createDirectory(at: alias, withIntermediateDirectories: true)
        let failure = expectation(description: "ambiguous destination rejected before deleting an archive")
        let oldest = directory.appendingPathComponent("appmetrica-2.log")
        try Data("oldest".utf8).write(to: oldest)
        let file = FileOutput(directory: directory, rotationThresholdBytes: 2, maxFiles: 3,
                              formatter: BlockFormatter { $0.message }) { error in
            XCTAssertEqual((error as NSError).code, Int(EEXIST))
            failure.fulfill()
        }
        file.write(OutputTestEntry.make("A"))
        file.write(OutputTestEntry.make("B"))
        try file.close()

        XCTAssertEqual(try manager.contentsOfDirectory(atPath: alias.path), [])
        wait(for: [failure], timeout: 1)
        XCTAssertEqual(try contents(), Data("A\n".utf8))
        XCTAssertEqual(try contents(2), Data("oldest".utf8))
    }

    func testRotationRejectsSymlinkToRegularFileWithoutChangingLinkOrTarget() throws {
        let manager = FileManager.default
        let link = directory.appendingPathComponent("appmetrica-1.log")
        let target = directory.appendingPathComponent("keep.txt")
        let failure = expectation(description: "rotation reports a nonregular archive slot")
        let file = FileOutput(directory: directory, rotationThresholdBytes: 2, maxFiles: 2,
                              formatter: BlockFormatter { $0.message }) { error in
            XCTAssertEqual((error as NSError).domain, NSPOSIXErrorDomain)
            XCTAssertEqual((error as NSError).code, Int(EINVAL))
            failure.fulfill()
        }
        file.write(OutputTestEntry.make("A"))
        try Data("untouched".utf8).write(to: target)
        try manager.createSymbolicLink(atPath: link.path, withDestinationPath: target.lastPathComponent)

        file.write(OutputTestEntry.make("B"))
        wait(for: [failure], timeout: 1)
        try file.close()

        XCTAssertEqual(try manager.destinationOfSymbolicLink(atPath: link.path), target.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: target), Data("untouched".utf8))
        XCTAssertEqual(try contents(), Data("A\n".utf8))
    }

    func testInvalidIntermediateSlotAbortsRotationBeforeChangingAnyFiles() throws {
        let manager = FileManager.default
        let blocked = directory.appendingPathComponent("appmetrica-1.log")
        let nested = blocked.appendingPathComponent("keep")
        let oldest = directory.appendingPathComponent("appmetrica-2.log")
        try manager.createDirectory(at: blocked, withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: nested)
        try Data("archive".utf8).write(to: oldest)

        let failure = expectation(description: "rotation reports the directory collision")
        let file = FileOutput(directory: directory, rotationThresholdBytes: 4, maxFiles: 3,
                              formatter: BlockFormatter { $0.message }) { error in
            XCTAssertEqual((error as NSError).domain, NSPOSIXErrorDomain)
            XCTAssertEqual((error as NSError).code, Int(EISDIR))
            failure.fulfill()
        }
        file.write(OutputTestEntry.make("one"))
        file.write(OutputTestEntry.make("two"))
        wait(for: [failure], timeout: 1)
        try file.close()

        XCTAssertEqual(try contents(), Data("one\n".utf8))
        XCTAssertEqual(try Data(contentsOf: nested), Data("nested".utf8))
        XCTAssertEqual(try contents(2), Data("archive".utf8))
    }

    func testNewWriterAppendsAndRotatesUsingExistingByteCount() throws {
        let first = makeOutput(rotationThresholdBytes: 8)
        first.write(OutputTestEntry.make("one"))
        try first.close()

        let second = makeOutput(rotationThresholdBytes: 8)
        second.write(OutputTestEntry.make("two"))
        XCTAssertEqual(try contents(), Data("one\ntwo\n".utf8))
        second.write(OutputTestEntry.make("x"))
        try second.close()
        XCTAssertEqual(try contents(), Data("x\n".utf8))
        XCTAssertEqual(try contents(1), Data("one\ntwo\n".utf8))
    }

    func testWriteAfterCloseLeavesFilesUnchanged() throws {
        let file = makeOutput(rotationThresholdBytes: 4)
        file.write(OutputTestEntry.make("one"))
        try file.close()
        file.write(OutputTestEntry.make("two"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["appmetrica-0.log"])
        XCTAssertEqual(try contents(), Data("one\n".utf8))
    }
}
