/// Whether this Mac's user can use the phone while its screen is shown here.
nonisolated enum ControlAccess: Equatable, Sendable {
    /// The app on the phone is older.
    case unsupported
    /// The phone's user has not turned it on yet.
    case notAllowed
    case allowed

    /// What to do about it, for the page and the buttons.
    func hint(phone: String) -> String? {
        switch self {
        case .unsupported: "Update Orbynx on \(phone) to control it from here."
        case .notAllowed: "On \(phone), open the notifications, tap Allow Control under Orbynx, and switch on Orbynx."
        case .allowed: nil
        }
    }
}
