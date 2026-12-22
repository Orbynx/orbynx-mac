import Synchronization

/// A continuation that can be resumed from several callbacks, of which only
/// the first wins. Later calls to `resume` do nothing.
///
/// Network framework reports one outcome through several paths (a state
/// change, a completion handler, a timeout). This bridges them to one
/// `await` without resuming a continuation twice.
nonisolated final class OneShotContinuation<Value: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<Value, Never>?>

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = Mutex(continuation)
    }

    /// Resumes the waiting task with `value` if nothing resumed it before.
    /// - Returns: `true` if this call resumed it.
    @discardableResult
    func resume(_ value: Value) -> Bool {
        guard let continuation = continuation.withLock({ $0.take() }) else { return false }
        continuation.resume(returning: value)
        return true
    }
}
