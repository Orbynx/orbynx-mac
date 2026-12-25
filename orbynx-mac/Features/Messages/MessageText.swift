import Foundation
import OrbynxProtocol
import SwiftUI

/// The words of the Messages page.
enum MessageText {
    /// When a conversation was last used, for the list: `14:03`, `Yesterday`,
    /// `Monday` or `3 Dec`.
    static func age(of time: Int64, now: Date = .now, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(time))
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        // The phone's clock can be a little ahead.
        if days <= 0 { return date.formatted(date: .omitted, time: .shortened) }
        if days == 1 { return "Yesterday" }
        if days < 7 { return date.formatted(.dateTime.weekday(.wide)) }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(.dateTime.day().month(.abbreviated)) }
        return date.formatted(date: .numeric, time: .omitted)
    }

    /// The heading of a day.
    static func day(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days <= 0 { return "Today" }
        if days == 1 { return "Yesterday" }
        if days < 7 { return date.formatted(.dateTime.weekday(.wide)) }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) { return date.formatted(.dateTime.weekday(.abbreviated).day().month(.wide)) }
        return date.formatted(date: .long, time: .omitted)
    }

    static func contains(_ text: String, _ query: String) -> Bool { match(query, in: text) != nil }

    private static func match(_ query: String, in text: String) -> Range<String.Index>? {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return wanted.isEmpty ? nil : text.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive])
    }

    /// A text as one line of the list. If something was searched, it starts
    /// shortly before that, so that it is visible.
    static func excerpt(_ text: String, around query: String = "") -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let start = match(query, in: line)?.lowerBound, line.distance(from: line.startIndex, to: start) > 24 else { return line }
        return "…" + line[line.index(start, offsetBy: -16)...]
    }

    /// `text` as it is, with what was searched in the accent color.
    static func highlighted(_ text: String, _ query: String) -> AttributedString {
        guard let range = match(query, in: text) else { return AttributedString(text) }
        var found = AttributedString(text[range])
        found.foregroundColor = Theme.primary
        found.inlinePresentationIntent = .stronglyEmphasized
        return AttributedString(text[..<range.lowerBound]) + found + AttributedString(text[range.upperBound...])
    }

    static func recipients(_ count: Int) -> String { count == 1 ? "1 person" : "\(count) people" }
    static func others(_ count: Int) -> String { count == 1 ? "1 other" : "\(count) others" }
}

extension Conversation {
    /// Who it is with.
    var title: String { recipients.map { $0.nameOrNil ?? $0.number }.formatted(.list(type: .and, width: .narrow)) }

    /// The number, if `title` has a name instead.
    var subtitle: String? {
        guard recipients.count == 1 else { return MessageText.recipients(recipients.count) }
        return !recipients[0].hasName ? nil : recipients[0].number
    }
}
