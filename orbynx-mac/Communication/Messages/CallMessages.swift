import Foundation
import OrbynxProtocol

nonisolated extension CallState {
    /// These limits are a shared contract with Android.
    static let maxCalls = 8
    static let maxDevices = 16

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        calls.count <= Self.maxCalls && calls.allSatisfy(\.isValid) && Set(calls.map(\.id)).count == calls.count
            && (!hasAudio || audio.isValid)
    }
}

nonisolated extension PhoneCall: @retroactive Identifiable {}

/// A call that the phone has now. Private to the phone's user: never log or store it.
nonisolated extension PhoneCall {
    var numberOrNil: String? { hasNumber ? number : nil }
    var nameOrNil: String? { hasName ? name : nil }

    var isValid: Bool {
        id.isCallId && numberOrNil?.isName ?? true && nameOrNil?.isName ?? true && seconds >= 0
    }
}

nonisolated extension CallAudio {
    var isValid: Bool {
        devices.count <= CallState.maxDevices && devices.allSatisfy { $0.id.isCallId && $0.name.isName }
            && Set(devices.map(\.id)).count == devices.count
    }
}

nonisolated extension CallAudio.Device: @retroactive Identifiable {}

nonisolated extension CallListRequest {
    /// - Parameters:
    ///   - query: only those whose name or number contains it. `nil` for all.
    ///   - missed: only missed calls.
    init(id: Int32, page: PageRequest, query: String? = nil, missed: Bool = false) {
        self.init()
        (self.id, self.page, self.missed) = (id, page, missed)
        if let query { self.query = query }
    }
}

nonisolated extension CallList {
    var page: Page<CallRecord> { Page(items: items, next: hasNext ? next : nil, total: Int(total)) }

    var isValid: Bool { page.isValid && items.allSatisfy(\.isValid) }
}

nonisolated extension CallRecord: @retroactive Identifiable {}

/// A call that is over. Private to the phone's user: never log or store it.
nonisolated extension CallRecord {
    /// Missing if the caller hid it.
    var numberOrNil: String? { hasNumber ? number : nil }
    var nameOrNil: String? { hasName ? name : nil }

    var isValid: Bool {
        id.isCallId && numberOrNil?.isName ?? true && nameOrNil?.isName ?? true && seconds >= 0
            && (0...253_402_300_799).contains(time) // Until the year 9999.
    }
}

nonisolated extension PlaceCall {
    /// - Parameter to: from `SendTextRequest.number(from:)`.
    init(request: Int32, to: String) {
        self.init()
        (self.request, self.to) = (request, to)
    }

    var isValid: Bool { SendTextRequest.number(from: to) == to }
}

nonisolated extension ControlCall {
    /// - Parameter call: `PhoneCall.id`.
    init(request: Int32, call: String, action: CallAction) {
        self.init()
        (self.request, self.call, self.action) = (request, call, action)
    }
}

nonisolated extension ChangeCallAudio {
    init(request: Int32, muted: Bool) {
        self.init()
        (self.request, self.muted) = (request, muted)
    }

    /// - Parameter device: `CallAudio.Device.id`.
    init(request: Int32, device: String) {
        self.init()
        (self.request, self.device) = (request, device)
    }
}

nonisolated extension CallResult {
    /// How many requests for calls the phone accepts at once.
    static let maxOpen = 16
}

private extension String {
    nonisolated var isCallId: Bool { (1...64).contains(utf8.count) }
}
