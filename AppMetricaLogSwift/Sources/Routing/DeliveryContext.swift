import Foundation

/**
 Tracks delivery and assertion handling independently for each log system on the current thread.
 Either activity may start the other, but cannot re-enter itself (even across systems: A → B → A).
 */
enum DeliveryContext {
    enum Activity { case delivery, assertion }

    private struct Frame {
        let systemID: ObjectIdentifier
        let activity: Activity
        let previous: UnsafeMutableRawPointer?
    }

    /// One key shared by all log systems; each thread has its own stack of active scopes.
    private static let activeDeliveryKey: pthread_key_t? = {
        var key = pthread_key_t()
        return pthread_key_create(&key, nil) == 0 ? key : nil
    }()

    static func withGuard(_ system: LogSystem, activity: Activity = .delivery, fallbackKey: String, _ body: () -> Void) {
        _ = withActivity(activity, system: system, fallbackKey: fallbackKey, reuseActive: false, body)
    }

    /// Run diagnostics without delivering logs from their callbacks, even when already inside delivery.
    @discardableResult
    static func withDeliverySuppressed<T>(_ system: LogSystem, fallbackKey: String, _ body: () -> T) -> T? {
        withActivity(.delivery, system: system, fallbackKey: fallbackKey, reuseActive: true, body)
    }

    private static func withActivity<T>(_ activity: Activity, system: LogSystem, fallbackKey: String,
                                        reuseActive: Bool, _ body: () -> T) -> T? {
        guard let key = activeDeliveryKey else {
            let key = activity == .delivery ? fallbackKey : fallbackKey + ".assertion"
            let context = Thread.current.threadDictionary
            if context[key] != nil { return reuseActive ? body() : nil }
            context[key] = true
            defer { context.removeObject(forKey: key) }
            return body()
        }

        let systemID = ObjectIdentifier(system)
        let previous = pthread_getspecific(key)
        if isActive(activity, systemID: systemID, startingAt: previous) {
            return reuseActive ? body() : nil
        }

        var frame = Frame(systemID: systemID, activity: activity, previous: previous)
        // Restore the previous frame before the pointer to this local goes out of scope.
        return withUnsafeMutablePointer(to: &frame) { pointer in
            guard pthread_setspecific(key, pointer) == 0 else { return nil }
            defer { pthread_setspecific(key, previous) }
            return body()
        }
    }

    private static func isActive(_ activity: Activity, systemID: ObjectIdentifier,
                                 startingAt latest: UnsafeMutableRawPointer?) -> Bool {
        var current = latest
        while let pointer = current {
            let frame = pointer.assumingMemoryBound(to: Frame.self).pointee
            if frame.systemID == systemID && frame.activity == activity { return true }
            current = frame.previous
        }
        return false
    }
}
