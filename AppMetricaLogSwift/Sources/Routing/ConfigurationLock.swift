import Foundation

/**
 Protects the routing state shared by loggers in a `LogSystem`.
 Logging reads a snapshot of the configuration and outputs; changing either requires exclusive access.
 If acquisition fails, the operation returns `nil` without running its closure.
 */
final class ConfigurationLock {
    typealias Storage = UnsafeMutablePointer<pthread_rwlock_t>

    private enum Backend {
        /// Multiple readers can hold the lock at once; a writer holds it alone.
        case readWrite(Storage)
        /// Serializes all access if the read-write lock cannot be initialized.
        case exclusive(NSLock)
    }

    private let backend: Backend

    init(initialize: (Storage) -> Int32 = { pthread_rwlock_init($0, nil) }) {
        let storage = Storage.allocate(capacity: 1)
        if initialize(storage) == 0 {
            backend = .readWrite(storage)
        } else {
            storage.deallocate()
            backend = .exclusive(NSLock())
        }
    }

    @discardableResult
    func withReadLock<T>(_ body: () -> T) -> T? {
        withLock(acquire: pthread_rwlock_rdlock, body)
    }

    @discardableResult
    func withWriteLock<T>(_ body: () -> T) -> T? {
        withLock(acquire: pthread_rwlock_wrlock, body)
    }

    /// A failed acquisition grants no access and must not be paired with an unlock.
    func withLock<T>(acquire: (Storage) -> Int32, unlock: (Storage) -> Int32 = pthread_rwlock_unlock,
                     _ body: () -> T) -> T? {
        switch backend {
        case .readWrite(let storage):
            guard acquire(storage) == 0 else { return nil }
            defer { _ = unlock(storage) }
            return body()
        case .exclusive(let lock):
            return lock.withLock(body)
        }
    }

    deinit {
        guard case .readWrite(let storage) = backend else { return }
        pthread_rwlock_destroy(storage)
        storage.deallocate()
    }
}
