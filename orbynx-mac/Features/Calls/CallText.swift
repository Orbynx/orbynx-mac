import Foundation
import OrbynxProtocol
import SwiftUI

/// The words and symbols of calls.
enum CallText {
    /// What someone can answer a caller with, instead of taking the call.
    static let replies = [
        "Can't talk now. I'll call you later.", "I'll call you right back.", "Can't talk now. What's up?", "I'm on my way.",
    ]

    /// What nearly every phone can use for a call, for as long as it can't be asked.
    static let usualSources = [
        (name: "Phone", symbol: "iphone"), (name: "Speaker", symbol: "speaker.wave.2.fill"), (name: "Bluetooth", symbol: "airpods.max"),
    ]

    /// The setup that lets Orbynx handle the sound of calls. See `scripts/install.sh`.
    static let audioCommand = "scripts/install.sh --call-audio"

    /// - Parameter seconds: how long someone talked.
    static func duration(_ seconds: Int32) -> String {
        Duration.seconds(Int(seconds)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
    }

    /// Such as `Outgoing, 4 min`.
    static func detail(of record: CallRecord) -> String {
        record.seconds > 0 ? "\(record.kind.title), \(duration(record.seconds))" : record.kind.title
    }

    static func time(_ time: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(time)).formatted(date: .omitted, time: .shortened)
    }
}

extension CallRecord {
    var title: String { nameOrNil ?? numberOrNil ?? "Private number" }
}

extension CallRecord.Kind {
    var title: String {
        switch self {
        // An unknown kind of a newer phone reads as incoming.
        case .incoming, .unspecified, .UNRECOGNIZED: "Incoming"
        case .outgoing: "Outgoing"
        case .missed: "Missed"
        case .declined: "Declined"
        case .blocked: "Blocked"
        case .voicemail: "Voicemail"
        }
    }

    var symbol: String {
        switch self {
        case .incoming, .unspecified, .UNRECOGNIZED: "arrow.down.left"
        case .outgoing: "arrow.up.right"
        case .missed: "phone.arrow.down.left"
        case .declined: "phone.down.fill"
        case .blocked: "nosign"
        case .voicemail: "recordingtape"
        }
    }

    @MainActor var color: Color {
        switch self {
        case .missed: Theme.danger
        case .incoming, .voicemail, .unspecified, .UNRECOGNIZED: Theme.success
        case .outgoing: Theme.primary
        case .declined, .blocked: Theme.secondaryInk
        }
    }
}

extension PhoneLine.Call {
    var title: String { name ?? number ?? "Private number" }

    /// What it is doing, without its time.
    var stateTitle: String {
        switch state {
        case .ringing: "Incoming call"
        case .dialing: "Calling…"
        case .holding: "On hold"
        default: "In call"
        }
    }
}

extension CallAudio.Device {
    var symbol: String {
        switch kind {
        case .earpiece: "iphone"
        case .speaker: "speaker.wave.2.fill"
        case .wired: "headphones"
        case .bluetooth: "airpods.max"
        case .unspecified, .UNRECOGNIZED: "waveform"
        }
    }
}
