import Foundation
import Observation
import OrbynxProtocol

/// The history of calls and the contacts of one phone, each with a search of
/// its own. Everything stays in memory only.
@Observable
final class CallBrowser {
    /// The newest first. Narrowed, it has only missed calls.
    let history: SearchableList<CallRecord>
    /// By name.
    let contacts: SearchableList<PhoneContact>
    /// Whether the phone can be asked, and can call.
    private(set) var isReady = false
    /// The group in the history whose calls are shown one by one.
    var openGroup: CallGroup.ID?

    /// What the page follows on the phone.
    struct PhoneState: Equatable {
        let access: Bool?
        let history: Int32
    }

    init(deviceId: String, source: CallSource, pageSize: Int = 100, searchDelay: Duration = .milliseconds(180)) {
        history = SearchableList(pageSize: pageSize, searchDelay: searchDelay) { query, missed, page throws(FileListError) in
            try await source.history(deviceId, query, missed, page)
        }
        contacts = SearchableList(pageSize: pageSize, searchDelay: searchDelay) { query, _, page throws(FileListError) in
            try await source.contacts(deviceId, query, page)
        }
    }

    /// The page opened, or something changed on the phone. While it is away,
    /// the last known calls stay.
    func update(_ state: PhoneState) {
        isReady = state.access ?? false
        guard let access = state.access else { return }
        guard access else {
            history.fail(.noAccess)
            contacts.fail(.noAccess)
            openGroup = nil
            return
        }
        history.reload()
        contacts.reload()
    }

    /// The number that the user typed in the search for contacts, if it is one.
    var typedNumber: String? { SendTextRequest.number(from: contacts.query) }
}
