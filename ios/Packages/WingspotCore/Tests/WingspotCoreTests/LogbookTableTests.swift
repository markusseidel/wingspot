import Foundation
import Testing
@testable import WingspotCore

private struct Vectors: Decodable {
    struct Row: Decodable {
        let id: Int
        let kind: String
        let at: String
        let route: String?
        let flight: String?
        let registration: String?
        let type: String?
        let km: Int?
    }
    struct Case: Decodable {
        let name: String
        let text: String
        let kind: String?
        let year: Int?
        let timeZone: String
        let sort: String
        let ascending: Bool
        let expected: [Int]
    }
    let rows: [Row]
    let cases: [Case]
}

@Test func logbookTableMatchesTheSharedVectors() throws {
    let vectors: Vectors = TestVectors.load("logbook-table")
    let iso = ISO8601DateFormatter()
    var numbers = [UUID: Int]()
    let rows = try vectors.rows.map { row in
        let id = try #require(UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", row.id)))
        numbers[id] = row.id
        return LogbookRow(
            id: id, kind: try #require(LogbookRow.Kind(rawValue: row.kind)), date: try #require(iso.date(from: row.at)),
            route: row.route, flightNumber: row.flight, registration: row.registration, type: row.type, km: row.km
        )
    }
    for entry in vectors.cases {
        let shown = LogbookTable.rows(
            rows, text: entry.text, kind: entry.kind.flatMap(LogbookRow.Kind.init(rawValue:)), year: entry.year,
            timeZone: try #require(TimeZone(identifier: entry.timeZone)),
            sortedBy: try #require(LogbookTable.SortKey(rawValue: entry.sort)), ascending: entry.ascending
        )
        #expect(shown.compactMap { numbers[$0.id] } == entry.expected, "\(entry.name)")
    }
}
