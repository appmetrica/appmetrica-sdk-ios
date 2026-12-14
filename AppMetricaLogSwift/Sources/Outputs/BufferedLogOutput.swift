import Foundation

/**
 Delivers entries to another output on a serial queue so callers don't wait for that output to write.

 For example, install the wrapper, not the file output itself, to move file formatting,
 rotation, and writes off the caller's thread while keeping the existing destinations:
 ```swift
 let file = FileOutput()
 let buffered = BufferedLogOutput(file)
 LogSystem.shared.setOutputs([buffered], mode: .append)
 ```
 To finish a capture, stop submitting entries to the wrapper, call `buffered.flush()`
 from outside its delivery queue, then call `try file.close()`. Removing the wrapper
 from the log system does not cancel writes already queued or close the wrapped output.
 */
public final class BufferedLogOutput: LogOutput, @unchecked Sendable {
    // Only the owning serial queue reads or writes its list. Other queues use the state as an identity.
    private final class QueueState: @unchecked Sendable {
        var ancestors: [QueueState] = []

        func hasVisited(_ destination: QueueState) -> Bool {
            self === destination || ancestors.contains { $0 === destination }
        }
    }

    // The immutable key is shared so a nested write can read the calling buffer's path.
    private struct QueueKey: @unchecked Sendable {
        let value = DispatchSpecificKey<QueueState>()
    }
    private static let queueKey = QueueKey()
    private static var currentQueueState: QueueState? {
        DispatchQueue.getSpecific(key: queueKey.value)
    }

    /// The wrapped output's identifier, so routing addresses the same destination.
    public let identifier: String
    private let output: any LogOutput
    private let queue: DispatchQueue
    private let slots: DispatchSemaphore
    private let queueState = QueueState()
    private let lock = NSLock()
    private var dropped = 0

    /**
     - Parameters:
       - output: The destination that receives entries one at a time, in enqueue order.
       - capacity: Maximum number of outstanding entries, including the one being written.
         Defaults to 128; values below one are treated as one.
     */
    public init(_ output: any LogOutput, capacity: Int = 128) {
        identifier = output.identifier
        self.output = output
        queue = DispatchQueue(label: "io.appmetrica.log.buffer")
        slots = DispatchSemaphore(value: max(1, capacity))
        queue.setSpecific(key: Self.queueKey.value, value: queueState)
    }

    /// Number of entries this instance dropped because it was full, excluding filtering and destination errors.
    public var droppedCount: Int {
        lock.withLock { dropped }
    }

    /// Applies the destination's filter unless this buffer already handled an earlier write in the same chain.
    public func accepts(channel: String, level: LogLevel) -> Bool {
        guard Self.currentQueueState?.hasVisited(queueState) != true else { return false }
        return output.accepts(channel: channel, level: level)
    }

    /// Enqueues the entry without waiting for space. If full, drops this entry and keeps earlier ones.
    public func write(_ entry: LogEntry) {
        enqueue { $0.write(entry) }
    }

    /// Shares queue ordering, capacity and cycle protection with writes and flushes.
    func enqueue(_ deliver: @escaping @Sendable (any LogOutput) -> Void) {
        let caller = Self.currentQueueState
        guard caller?.hasVisited(queueState) != true else { return }
        guard tryReserveSlot() else {
            lock.withLock { dropped &+= 1 }
            return
        }
        // Snapshot on the caller's queue. An ordinary (not nested) write has no ancestors.
        let ancestors = caller.map { $0.ancestors + [$0] } ?? []
        queue.async { [self] in
            queueState.ancestors = ancestors
            defer {
                queueState.ancestors = []
                slots.signal()
            }
            deliver(output)
        }
    }

    /// Waits for previously enqueued writes to return. Does nothing on the delivery queue to avoid deadlock.
    /// Do not call `flush()` from a queue that the filter or writer needs to finish, or both queues will deadlock.
    /// This does not close the destination or guarantee that file data has reached persistent storage.
    public func flush() {
        if Self.currentQueueState !== queueState { queue.sync {} }
    }

    /// Runs on the delivery queue after earlier writes, without consuming a log entry slot.
    func performAfterPendingWrites<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try operation() }) }
        }
    }

    private func tryReserveSlot() -> Bool {
        slots.wait(timeout: .now()) == .success
    }
}
