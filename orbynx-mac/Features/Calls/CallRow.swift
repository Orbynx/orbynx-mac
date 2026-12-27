import Foundation
import OrbynxProtocol

/// Calls with the same person right after each other, which share a row.
struct CallGroup: Equatable, Identifiable {
    /// The newest first. Never empty.
    var calls: [CallRecord]

    /// Of the oldest call, so that the row stays the same when there is a new one.
    var id: CallRecord.ID { calls[calls.count - 1].id }
    var newest: CallRecord { calls[0] }
}

/// A row of the history.
enum CallRow: Equatable, Identifiable {
    case day(Date)
    case group(CallGroup)

    var id: String {
        switch self {
        case .day(let date): "day \(date.timeIntervalSince1970)"
        case .group(let group): "call \(group.id)"
        }
    }

    /// - Parameter records: the newest first.
    static func rows(_ records: [CallRecord], calendar: Calendar = .current) -> [CallRow] {
        var rows: [CallRow] = []
        var day: Date?
        for record in records {
            let start = calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(record.time)))
            if start != day {
                rows.append(.day(start))
                day = start
            } else if case .group(var group) = rows.last, group.newest.isLike(record) {
                group.calls.append(record)
                rows[rows.count - 1] = .group(group)
                continue
            }
            rows.append(.group(CallGroup(calls: [record])))
        }
        return rows
    }
}

nonisolated extension CallRecord {
    var isMissed: Bool { kind == .missed }

    /// Whether both can share a row. A missed call never hides behind others.
    func isLike(_ other: CallRecord) -> Bool {
        guard isMissed == other.isMissed, let number = numberOrNil, let otherNumber = other.numberOrNil else { return false }
        return (SendTextRequest.number(from: number) ?? number) == (SendTextRequest.number(from: otherNumber) ?? otherNumber)
    }
}
