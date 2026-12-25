import Foundation
import OrbynxProtocol

/// One row of a conversation: a day, or the bubble of a text. No views.
struct ThreadRow: Equatable, Identifiable {
    enum Content: Equatable {
        /// The first text of this day follows.
        case day(Date)
        case bubble(Bubble)
    }

    struct Bubble: Equatable {
        enum State: Equatable {
            case sending
            /// It arrived, or was sent.
            case done
            /// - Parameter reason: `nil` if this Mac doesn't know it.
            case failed(TextSendError?)
        }

        let text: String
        let date: Date
        let mine: Bool
        let state: State
        /// Whether it is the first and the last of several in a row.
        var isFirst = true
        var isLast = true
    }

    let id: String
    var content: Content

    /// Longer apart, and they don't belong together.
    private static let pause: TimeInterval = 5 * 60

    /// - Parameters:
    ///   - texts: the newest first.
    ///   - outgoing: the oldest first. They come last.
    ///   - ids: for texts whose row has another id than they have.
    ///   - reasons: why texts failed, if it is known.
    static func rows(
        _ texts: [TextMessage], outgoing: [OutgoingText] = [], ids: [TextMessage.ID: String] = [:],
        reasons: [TextMessage.ID: TextSendError] = [:], calendar: Calendar = .current
    ) -> [ThreadRow] {
        let bubbles = texts.reversed().map { text in
            let state: Bubble.State = switch text.state {
            case .sending: .sending
            case .failed: .failed(reasons[text.id])
            case .unspecified, .UNRECOGNIZED: .done
            }
            return (ids[text.id] ?? text.id, Bubble(text: text.text, date: Date(timeIntervalSince1970: TimeInterval(text.time)), mine: text.mine, state: state))
        } + outgoing.map { text in
            let state: Bubble.State = switch text.state {
            case .sending: .sending
            case .sent: .done
            case .failed(let error): .failed(error)
            }
            return (text.id.uuidString, Bubble(text: text.text, date: text.date, mine: true, state: state))
        }

        var rows: [ThreadRow] = []
        var last: Bubble?
        for (id, bubble) in bubbles {
            var bubble = bubble
            let isNewDay = last.map { !calendar.isDate($0.date, inSameDayAs: bubble.date) } ?? true
            if !isNewDay, let last, last.mine == bubble.mine, bubble.date.timeIntervalSince(last.date) < pause {
                bubble.isFirst = false
                rows[rows.count - 1].content = .bubble(last.followed())
            }
            if isNewDay { rows.append(ThreadRow(id: "day \(id)", content: .day(bubble.date))) }
            rows.append(ThreadRow(id: id, content: .bubble(bubble)))
            last = bubble
        }
        return rows
    }
}

private extension ThreadRow.Bubble {
    func followed() -> Self {
        var bubble = self
        bubble.isLast = false
        return bubble
    }
}
