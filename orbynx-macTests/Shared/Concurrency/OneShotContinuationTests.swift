import Dispatch
import Testing
@testable import orbynx_mac

@Suite("OneShotContinuation")
struct OneShotContinuationTests {
    @Test func firstResumeWinsAndLaterOnesAreIgnored() async {
        let value = await withCheckedContinuation { (continuation: CheckedContinuation<Int, Never>) in
            let once = OneShotContinuation(continuation)
            #expect(once.resume(1))
            #expect(!once.resume(2))
            #expect(!once.resume(3))
        }
        #expect(value == 1)
    }

    @Test func concurrentResumesResumeOnce() async {
        let value = await withCheckedContinuation { (continuation: CheckedContinuation<Int, Never>) in
            let once = OneShotContinuation(continuation)
            DispatchQueue.concurrentPerform(iterations: 100) { index in once.resume(index) }
        }
        #expect((0..<100).contains(value))
    }
}

