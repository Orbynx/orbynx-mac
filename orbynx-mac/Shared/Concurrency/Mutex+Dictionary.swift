import Synchronization

extension Mutex {
    /// Atomically reads and updates the entry for `key` in a dictionary
    /// protected by this mutex.
    ///
    /// - The lock is held for the whole call, so the lookup, `body` and the
    ///   write-back happen as one atomic step.
    /// - `body` mutates the element in place. Changes are written back even
    ///   if `body` throws, so state recorded before the error (for example a
    ///   `failed` status) is not lost.
    /// - If no entry exists for `key`, `missing()` is thrown and `body` is
    ///   not called.
    ///
    /// Keep `body` short and non-blocking: it runs while the lock is held.
    nonisolated func updateValue<Key: Hashable, Element, Result, Failure: Error>(
        forKey key: Key,
        ifMissing missing: @autoclosure () -> Failure,
        _ body: (inout Element) throws(Failure) -> sending Result
    ) throws(Failure) -> sending Result where Value == [Key: Element] {
        try withLock { (dictionary) throws(Failure) -> sending Result in
            guard var element = dictionary[key] else { throw missing() }
            defer { dictionary[key] = element }
            return try body(&element)
        }
    }
}
