import Foundation
import Synchronization
import Testing
@testable import orbynx_mac

@Suite("Mutex+Dictionary")
struct MutexDictionaryTests {
    nonisolated enum TestError: Error, Equatable {
        case missing(String)
        case boom
    }

    @Test func updatesExistingValueAndReturnsResult() throws {
        let mutex = Mutex<[String: Int]>(["a": 1])
        let result = try mutex.updateValue(forKey: "a", ifMissing: TestError.missing("a")) { (value: inout Int) throws(TestError) -> Int in
            value += 10
            return value * 2
        }
        let stored = mutex.withLock { $0["a"] }
        TestLog.log("result = \(result), stored = \(String(describing: stored))")
        #expect(result == 22)
        #expect(stored == 11)
    }

    @Test func missingKeyThrowsAndDoesNotCallBody() {
        let mutex = Mutex<[String: Int]>([:])
        var called = false
        #expect(throws: TestError.missing("x")) {
            try mutex.updateValue(forKey: "x", ifMissing: TestError.missing("x")) { (_: inout Int) throws(TestError) in
                called = true
            }
        }
        #expect(!called)
        #expect(mutex.withLock { $0.isEmpty })
    }

    @Test func changesAreKeptWhenBodyThrows() {
        let mutex = Mutex<[String: Int]>(["a": 1])
        #expect(throws: TestError.boom) {
            try mutex.updateValue(forKey: "a", ifMissing: TestError.missing("a")) { (value: inout Int) throws(TestError) in
                value = 99
                throw .boom
            }
        }
        let stored = mutex.withLock { $0["a"] }
        TestLog.log("stored after throw = \(String(describing: stored))")
        #expect(stored == 99)
    }

    @Test func otherKeysAreUntouched() throws {
        let mutex = Mutex<[String: Int]>(["a": 1, "b": 2])
        try mutex.updateValue(forKey: "a", ifMissing: TestError.missing("a")) { (value: inout Int) throws(TestError) in
            value = 5
        }
        #expect(mutex.withLock { $0 } == ["a": 5, "b": 2])
    }

    @Test func concurrentUpdatesAreAtomic() async {
        let mutex = Mutex<[String: Int]>(["counter": 0])
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<1_000 {
                group.addTask {
                    try? mutex.updateValue(forKey: "counter", ifMissing: TestError.missing("counter")) { (value: inout Int) throws(TestError) in
                        value += 1
                    }
                }
            }
        }
        let total = mutex.withLock { $0["counter"] }
        TestLog.log("1000 concurrent increments → \(String(describing: total))")
        #expect(total == 1_000)
    }
}
