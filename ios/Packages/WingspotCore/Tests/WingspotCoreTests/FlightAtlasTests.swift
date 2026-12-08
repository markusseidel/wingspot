import Foundation
import Testing
@testable import WingspotCore

private struct Vectors: Decodable {
    struct Airport: Decodable {
        let code: String
        let lat: Double?
        let lon: Double?
        let country: String?
    }
    struct Flight: Decodable {
        let id: Int
        let at: String
        let origin: Int?
        let destination: Int?
    }
    struct Route: Decodable, Equatable {
        let name: String
        let flights: [Int]
        let km: Int?
    }
    struct Expected: Decodable {
        let flights: Int
        let km: Int
        let years: [Int]
        let airports: [Int]
        let countries: [String]
        let routes: [Route]
    }
    struct Case: Decodable {
        let name: String
        let year: Int?
        let timeZone: String
        let flights: [Flight]
        let expected: Expected
    }
    let airports: [String: Airport]
    let cases: [Case]
}

@Test func flightAtlasMatchesTheSharedVectors() throws {
    let vectors: Vectors = TestVectors.load("flight-atlas")
    func airport(_ id: Int?) -> Vectors.Airport? { id.flatMap { vectors.airports[String($0)] } }
    let iso = ISO8601DateFormatter()

    for entry in vectors.cases {
        var numbers = [UUID: Int]()
        let flights = try entry.flights.map { flight in
            let id = try #require(UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", flight.id)))
            numbers[id] = flight.id
            return FlightAtlas.Flight(
                id: id, originID: flight.origin, destinationID: flight.destination,
                originCode: airport(flight.origin)?.code, destinationCode: airport(flight.destination)?.code,
                date: try #require(iso.date(from: flight.at))
            )
        }
        let atlas = FlightAtlas(
            flights, year: entry.year, timeZone: try #require(TimeZone(identifier: entry.timeZone)),
            coordinate: { id in
                guard let found = airport(id), let lat = found.lat, let lon = found.lon else { return nil }
                return GeoCoordinate(latitude: lat, longitude: lon)
            },
            country: { airport($0)?.country }
        )
        let routes = atlas.routes.map { route in
            Vectors.Route(
                name: "\(route.flights[0].originCode ?? "")-\(route.flights[0].destinationCode ?? "")",
                flights: route.flights.compactMap { numbers[$0.id] }, km: route.km
            )
        }
        let expected = entry.expected
        #expect(atlas.flights == expected.flights, "\(entry.name)")
        #expect(atlas.km == expected.km, "\(entry.name)")
        #expect(atlas.years == expected.years, "\(entry.name)")
        #expect(atlas.airportIDs == expected.airports, "\(entry.name)")
        #expect(atlas.countries == expected.countries, "\(entry.name)")
        #expect(routes == expected.routes, "\(entry.name)")
    }
}

@Test func aGreatCircleLineAcrossTheDateLineIsFoundByATap() {
    let tokyo = GeoCoordinate(latitude: 35.55, longitude: 139.78)
    let honolulu = GeoCoordinate(latitude: 21.32, longitude: -157.92)
    let way = GreatCircle.points(from: tokyo, to: honolulu, stepKm: 20)
    let middle = way[way.count / 2]
    #expect(abs(GreatCircle.distanceKm(from: tokyo, to: middle) - GreatCircle.distanceKm(from: middle, to: honolulu)) < 1)
    #expect(GreatCircle.distanceKm(from: middle, toLine: [tokyo, honolulu], stepKm: 20) < 1)
    #expect(GreatCircle.distanceKm(from: GeoCoordinate(latitude: 0, longitude: 0), toLine: [tokyo, honolulu], stepKm: 20) > 1000)
}
