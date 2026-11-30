import Foundation
import Testing
import WingspotCore
@testable import Persistence

/// The made-up logbooks both apps are checked with, from `contracts/test-vectors/year-review.json`.
private struct Vectors: Decodable {
    struct Airport: Decodable { let code: String; let lat: Double?; let lon: Double?; let country: String? }
    struct Entry: Decodable {
        let id: Int
        let kind: String
        let at: String
        let registration: String?
        let type: String?
        let airport: Int?
        let origin: Int?
        let destination: Int?
        let reason: String?
        let flight: Int?
        let refused: Bool?
        let dayOnly: Bool?
    }
    struct Badge: Decodable { let id: String; let level: Int; let unlockedAt: String? }
    struct Season: Decodable { let now: String; let timeZone: String; let year: Int? }

    let airports: [String: Airport]
    let season: [Season]
}

private func vectorData() throws -> Data {
    var url = URL(filePath: #filePath)
    for _ in 0..<6 { url.deleteLastPathComponent() }
    return try Data(contentsOf: url.appending(path: "contracts/test-vectors/year-review.json"))
}

private func date(_ text: String) throws -> Date { try Date(text, strategy: .iso8601) }

private func uuid(_ number: Int) -> UUID { UUID(uuidString: String(format: "019a0000-0000-7000-8000-%012d", number))! }

private func checkIn(_ entry: Vectors.Entry, _ airports: [String: Vectors.Airport]) throws -> LocalCheckIn {
    func code(_ id: Int?) -> String? { id.flatMap { airports[String($0)]?.code } }
    return LocalCheckIn(
        id: uuid(entry.id), kind: entry.kind, registration: entry.registration, typeICAO: entry.type, typeName: nil,
        airportID: entry.airport, airportCode: code(entry.airport), latitude: nil, longitude: nil,
        occurredAt: try date(entry.at), syncState: entry.refused == true ? .rejected : .synced,
        visitContext: entry.reason, originID: entry.origin, destinationID: entry.destination,
        originCode: code(entry.origin), destinationCode: code(entry.destination),
        flightID: entry.flight.map(uuid), timeKnown: entry.dayOnly == true ? false : nil
    )
}

@Test func theSharedYearReviewCases() throws {
    let data = try vectorData()
    let vectors = try JSONDecoder().decode(Vectors.self, from: data)
    let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let cases = try #require(root["cases"] as? [[String: Any]])
    #expect(cases.count >= 15)

    func decode<T: Decodable>(_ type: T.Type, _ value: Any?) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: value ?? [Any]()))
    }

    for item in cases {
        let name = try #require(item["name"] as? String)
        let entries = try decode([Vectors.Entry].self, item["checkIns"]).map { try checkIn($0, vectors.airports) }
        let badges = try decode([Vectors.Badge].self, item["badges"]).map {
            try YearReview.Badge(id: $0.id, level: $0.level, unlockedAt: $0.unlockedAt.map(date))
        }
        let routes = (item["routes"] as? [String: Double]) ?? [:]
        let review = YearReview(
            entries, userID: nil, year: try #require(item["year"] as? Int),
            timeZone: try #require(TimeZone(identifier: item["timeZone"] as? String ?? "")),
            airport: { id in
                guard let airport = vectors.airports[String(id)], let lat = airport.lat, let lon = airport.lon else { return nil }
                return YearReview.Place(coordinate: GeoCoordinate(latitude: lat, longitude: lon), country: airport.country)
            },
            routeKm: Dictionary(uniqueKeysWithValues: routes.map { (uuid(Int($0.key)!), $0.value) }),
            badges: badges
        )
        let result = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(review)) as? NSDictionary)
        let expected = try #require(item["expected"] as? NSDictionary)
        #expect(result == expected, "\(name)")
    }
}

@Test func theSharedSeasonCases() throws {
    let vectors = try JSONDecoder().decode(Vectors.self, from: vectorData())
    for season in vectors.season {
        let zone = try #require(TimeZone(identifier: season.timeZone))
        #expect(YearReview.season(now: try date(season.now), timeZone: zone) == season.year, "\(season.now) \(season.timeZone)")
    }
}

@Test func theYearReviewLeavesOutAnotherAccount() {
    let me = UUID()
    let entries = [me, nil, UUID()].map { owner in
        LocalCheckIn(
            id: UUID(), kind: "spotted", registration: nil, typeICAO: "A320", typeName: nil, airportID: nil, airportCode: nil,
            latitude: nil, longitude: nil, occurredAt: Date(timeIntervalSince1970: 1_780_000_000), syncState: .synced, ownerID: owner
        )
    }
    let review = YearReview(entries, userID: me, year: 2026, timeZone: .gmt, airport: { _ in nil })
    #expect(review.checkIns == 2)
}

@Test func tenThousandCheckInsAreQuick() {
    let start = Date(timeIntervalSince1970: 1_767_225_600)
    let entries: [LocalCheckIn] = (0..<10_000).map { (n: Int) -> LocalCheckIn in
        let isFlight: Bool = n % 2 == 0
        let airport: Int = n % 300
        let when: Date = start.addingTimeInterval(Double(n / 2) * 3_000)
        return LocalCheckIn(
            id: UUID(), kind: isFlight ? "flown" : "airport", registration: "D-\(n % 500)", typeICAO: "A320", typeName: nil,
            airportID: isFlight ? nil : airport, airportCode: "X\(airport)", latitude: nil, longitude: nil,
            occurredAt: when, syncState: .synced, visitContext: isFlight ? nil : "arriving",
            originID: airport, destinationID: (n + 1) % 300
        )
    }
    let began = Date()
    let review = YearReview(entries, userID: nil, year: 2026, timeZone: .gmt) { id in
        YearReview.Place(coordinate: GeoCoordinate(latitude: Double(id % 90), longitude: Double(id % 180)), country: "DE")
    }
    #expect(review.flights == 5_000)
    #expect(Date().timeIntervalSince(began) < 5)
}
