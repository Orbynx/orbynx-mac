import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("CallBrowser", .timeLimit(.minutes(1)))
struct CallBrowserTests {
    /// The calls and contacts of a made-up phone.
    private final class Phone {
        var failure: FileListError?
        private(set) var requests: [String] = []

        var source: CallSource {
            CallSource(
                history: { [self] _, query, missed, _ throws(FileListError) in
                    requests.append("calls \(query ?? "-")\(missed ? " missed" : "")")
                    if let failure { throw failure }
                    let all = [CallRecord(id: "2", name: "Maya", kind: .outgoing, time: 2), .init(id: "1", name: "Ben", kind: .missed, time: 1)]
                    let found = all.filter { (!missed || $0.isMissed) && (query == nil || $0.title.contains(query!)) }
                    return Page(items: found, total: found.count)
                },
                contacts: { [self] _, query, _ throws(FileListError) in
                    requests.append("contacts \(query ?? "-")")
                    if let failure { throw failure }
                    return Page(items: [.init(name: "Maya", number: "+15550100")], total: 1)
                }
            )
        }
    }

    private let phone = Phone()

    private func loaded() async throws -> CallBrowser {
        let browser = CallBrowser(deviceId: "phone", source: phone.source, searchDelay: .milliseconds(1))
        browser.update(.init(access: true, history: 0))
        try await eventually("loaded") { browser.history.all.status == .loaded && browser.contacts.all.status == .loaded }
        return browser
    }

    @Test func eachHalfHasItsOwnSearch() async throws {
        let browser = try await loaded()
        browser.history.search(" May ")
        browser.contacts.search("+1 555-0177")
        try await eventually("found") { browser.history.results?.items.map(\.id) == ["2"] && browser.contacts.results != nil }
        #expect(phone.requests.sorted() == ["calls -", "calls May", "contacts +1 555-0177", "contacts -"])
        #expect(browser.typedNumber == "+15550177")

        browser.history.search("")
        #expect(browser.history.results == nil && browser.history.shown === browser.history.all && browser.contacts.results != nil)
    }

    @Test func showsOnlyMissedCallsAlsoInASearch() async throws {
        let browser = try await loaded()
        browser.history.narrow(true)
        try await eventually("missed") { browser.history.shown.items.map(\.id) == ["1"] }
        browser.history.search("Maya")
        try await eventually("nothing") { browser.history.shown.items.isEmpty }
        #expect(phone.requests.last == "calls Maya missed")
        browser.history.search("")
        try await eventually("missed again") { browser.history.shown.items.map(\.id) == ["1"] }
        browser.history.narrow(false)
        #expect(browser.history.shown.items.count == 2)
    }

    @Test func theLastCallsStayWhileThePhoneIsAway() async throws {
        let browser = try await loaded()
        browser.update(.init(access: nil, history: 0))
        #expect(!browser.isReady && browser.history.shown.items.count == 2)
        browser.openGroup = "2"
        browser.update(.init(access: false, history: 0))
        #expect(browser.history.all.status == .failed(.noAccess) && browser.history.shown.items.isEmpty && browser.openGroup == nil)
    }

    /// Otherwise a phone app that ends the session would do it forever.
    @Test func aSessionThatEndedIsNotAskedAgain() async throws {
        phone.failure = .disconnected
        let browser = CallBrowser(deviceId: "phone", source: phone.source)
        browser.update(.init(access: true, history: 0))
        try await eventually("failed") { browser.history.all.status == .failed(.disconnected) && browser.contacts.all.status == .failed(.disconnected) }
        browser.update(.init(access: nil, history: 0))
        browser.update(.init(access: true, history: 0))
        #expect(phone.requests.count == 2)
    }
}

@Suite("Call rows")
struct CallRowTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// `["day"]` for a day, and the ids of the calls for a group.
    private func rows(_ calls: [CallRecord]) -> [[String]] {
        CallRow.rows(calls, calendar: calendar).map { row in
            switch row {
            case .day: ["day"]
            case .group(let group): group.calls.map(\.id)
            }
        }
    }

    @Test func callsWithTheSamePersonShareARow() {
        let noon: Int64 = 1_798_113_600, day: Int64 = 86_400
        #expect(rows([]).isEmpty)
        #expect(rows([
            .init(id: "9", number: "+1 555-0100", kind: .outgoing, time: noon), .init(id: "8", number: "+15550100", kind: .incoming, time: noon - 1),
            .init(id: "7", number: "+15550100", kind: .missed, time: noon - 2), // Never hidden behind the others.
            .init(id: "6", number: "+15550101", kind: .missed, time: noon - 3),
            .init(id: "5", kind: .missed, time: noon - 4), .init(id: "4", kind: .missed, time: noon - 5), // Nobody knows who.
            .init(id: "3", number: "Bank", kind: .incoming, time: noon - day), .init(id: "2", number: "Bank", kind: .incoming, time: noon - day),
            .init(id: "1", number: "Bank", kind: .incoming, time: noon - 2 * day),
        ]) == [["day"], ["9", "8"], ["7"], ["6"], ["5"], ["4"], ["day"], ["3", "2"], ["day"], ["1"]])
    }

    @Test func aNewCallKeepsTheRow() {
        let old = CallRecord(id: "1", number: "123", kind: .outgoing, time: 10), new = CallRecord(id: "2", number: "123", kind: .outgoing, time: 20)
        #expect(CallRow.rows([new, old]).last?.id == CallRow.rows([old]).last?.id)
    }
}
