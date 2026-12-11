import Foundation

/// One row of the check-in table on tablets.
public struct LogbookRow: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case flown, spotted, airport }
    public let id: UUID
    public let kind: Kind
    public let date: Date
    public let route: String?
    public let flightNumber: String?
    public let registration: String?
    public let type: String?
    public let km: Int?

    public init(id: UUID, kind: Kind, date: Date, route: String?, flightNumber: String?, registration: String?, type: String?, km: Int?) {
        self.id = id
        self.kind = kind
        self.date = date
        self.route = route
        self.flightNumber = flightNumber
        self.registration = registration
        self.type = type
        self.km = km
    }
}

/// Search, filter and sort of the check-in table (docs/LOGBOOK-TABLE-PLAN.md). The Android app takes the same rules from
/// `contracts/test-vectors/logbook-table.json`.
public enum LogbookTable {
    public enum SortKey: String, Sendable { case date, route, flight, registration, type, distance }

    /// Every word of `text` must appear, in any case, in the route, flight number, registration or type. A row without a
    /// value in the sorted column comes last in either direction. Equal values: newer first, then the lower id.
    public static func rows(
        _ rows: [LogbookRow], text: String, kind: LogbookRow.Kind?, year: Int?, timeZone: TimeZone,
        sortedBy key: SortKey, ascending: Bool
    ) -> [LogbookRow] {
        let words = text.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let shown = rows.filter { row in
            if let kind, row.kind != kind { return false }
            if let year, calendar.component(.year, from: row.date) != year { return false }
            let haystack = [row.route, row.flightNumber, row.registration, row.type].compactMap { $0?.lowercased() }.joined(separator: "\n")
            return words.allSatisfy { haystack.contains($0) }
        }
        func tie(_ a: LogbookRow, _ b: LogbookRow) -> Bool {
            a.date != b.date ? a.date > b.date : a.id.uuidString < b.id.uuidString
        }
        func order<T: Comparable>(_ a: T?, _ b: T?, _ x: LogbookRow, _ y: LogbookRow) -> Bool {
            switch (a, b) {
            case let (a?, b?): return a == b ? tie(x, y) : (ascending ? a < b : a > b)
            case (nil, nil): return tie(x, y)
            case (_?, nil): return true
            case (nil, _?): return false
            }
        }
        func lower(_ value: String?) -> String? { value.flatMap { $0.isEmpty ? nil : $0.lowercased() } }
        return shown.sorted { x, y in
            switch key {
            case .date: return x.date == y.date ? tie(x, y) : (ascending ? x.date < y.date : x.date > y.date)
            case .route: return order(lower(x.route), lower(y.route), x, y)
            case .flight: return order(lower(x.flightNumber), lower(y.flightNumber), x, y)
            case .registration: return order(lower(x.registration), lower(y.registration), x, y)
            case .type: return order(lower(x.type), lower(y.type), x, y)
            case .distance: return order(x.km, y.km, x, y)
            }
        }
    }
}
