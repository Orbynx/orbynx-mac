import Foundation
import OrbynxProtocol

/// One row of the page. A stack holds the notifications of one app: closed, it
/// is only its first card, and open, a row for each. So the list stays lazy,
/// also with an open stack of a hundred.
nonisolated enum NotificationRow: Identifiable, Equatable, Sendable {
    /// - Parameter behind: how many more are in the closed stack below it.
    case card(PhoneNotification, behind: Int)
    /// Below the last card of an open stack.
    case end(PhoneNotification.App, count: Int)

    var id: String {
        switch self {
        case .card(let notification, _): notification.id
        case .end(let app, _): "end \(app.id)"
        }
    }

    var notification: PhoneNotification? {
        if case .card(let notification, _) = self { notification } else { nil }
    }
}

/// An app in the filter bar.
nonisolated struct NotificationApp: Identifiable, Equatable, Sendable {
    let app: PhoneNotification.App
    var count: Int

    var id: String { app.id }
}

extension [PhoneNotification] {
    /// Its apps, the one with the newest notification first.
    nonisolated var apps: [NotificationApp] {
        var apps: [NotificationApp] = []
        var positions: [String: Int] = [:]
        for notification in self {
            if let position = positions[notification.app.id] {
                apps[position].count += 1
            } else {
                positions[notification.app.id] = apps.count
                apps.append(.init(app: notification.app, count: 1))
            }
        }
        return apps
    }

    /// Those of one app (`nil` for all) with every word of `search` in them.
    nonisolated func filtered(app: String?, search: String) -> [PhoneNotification] {
        let words = search.split(whereSeparator: \.isWhitespace)
        return filter { notification in
            guard app == nil || notification.app.id == app else { return false }
            return words.allSatisfy { word in
                [notification.app.name, notification.title, notification.text].contains { $0.localizedStandardContains(word) }
                    || notification.messages.contains { $0.text.localizedStandardContains(word) || $0.sender.localizedStandardContains(word) }
            }
        }
    }

    /// The rows of the page, for a list that is sorted already.
    ///
    /// - Parameters:
    ///   - open: the apps whose stack is open.
    ///   - front: stays the first card of its stack, because the user is
    ///     writing a reply on it.
    nonisolated func rows(open: Set<String>, front: String? = nil) -> [NotificationRow] {
        let stacks = Dictionary(grouping: self, by: \.app.id)
        return apps.flatMap { item -> [NotificationRow] in
            let stack = stacks[item.id] ?? []
            guard stack.count > 1 else { return stack.map { .card($0, behind: 0) } }
            if open.contains(item.id) { return stack.map { .card($0, behind: 0) } + [.end(item.app, count: stack.count)] }
            return [.card(stack.first { $0.id == front } ?? stack[0], behind: stack.count - 1)]
        }
    }
}
