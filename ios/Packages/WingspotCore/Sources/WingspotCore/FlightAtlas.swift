import Foundation

/// The route list and totals of the Flight atlas (docs/IPAD-PLAN.md). The caller passes the flights that count: flown
/// check-ins of this account that the server did not refuse (`CheckInStats.counted`).
/// The Android app takes the same rules from `contracts/test-vectors/flight-atlas.json`.
public struct FlightAtlas: Equatable, Sendable {
    public struct Flight: Equatable, Sendable {
        public let id: UUID
        public let originID: Int?
        public let destinationID: Int?
        public let originCode: String?
        public let destinationCode: String?
        public let date: Date

        public init(id: UUID, originID: Int?, destinationID: Int?, originCode: String?, destinationCode: String?, date: Date) {
            self.id = id
            self.originID = originID
            self.destinationID = destinationID
            self.originCode = originCode
            self.destinationCode = destinationCode
            self.date = date
        }
    }

    /// The flights between two airports, both directions together.
    public struct Route: Equatable, Identifiable, Sendable {
        /// Newest first. The first one gives the route its direction.
        public let flights: [Flight]
        /// The great-circle distance of one flight. `nil` when an airport is not known.
        public let km: Int?
        /// The two airports, lower id first. It stays the same when the year changes.
        public var id: [Int] { [flights[0].originID ?? 0, flights[0].destinationID ?? 0].sorted() }
    }

    /// Most flown first. Equal count: the most recent, then the first name.
    public let routes: [Route]
    /// Every year with a flight, newest first, whatever year is selected.
    public let years: [Int]
    public let flights: Int
    public let km: Int
    /// Most used first, then the lowest id.
    public let airportIDs: [Int]
    /// Country codes in alphabetical order.
    public let countries: [String]

    /// - Parameter year: the year to show, `nil` for all time.
    public init(
        _ all: [Flight], year: Int?, timeZone: TimeZone,
        coordinate: (Int) -> GeoCoordinate?, country: (Int) -> String?
    ) {
        // Always Gregorian: an iPhone can be set to another calendar.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func yearOf(_ flight: Flight) -> Int { calendar.component(.year, from: flight.date) }
        func name(_ flight: Flight) -> String { "\(flight.originCode ?? "")-\(flight.destinationCode ?? "")" }
        func comesFirst(_ a: Flight, _ b: Flight) -> Bool {
            if a.date != b.date { return a.date > b.date }
            if name(a) != name(b) { return name(a) < name(b) }
            return a.id.uuidString < b.id.uuidString
        }

        let selected = all.filter { year == nil || yearOf($0) == year }
        years = Set(all.map(yearOf)).sorted(by: >)
        flights = selected.count

        // A flight without both airports counts as a flight, but has no route.
        var pairs = [[Int]: [Flight]]()
        for flight in selected {
            guard let origin = flight.originID, let destination = flight.destinationID else { continue }
            pairs[[min(origin, destination), max(origin, destination)], default: []].append(flight)
        }

        var uses = [Int: Int]()
        for (pair, list) in pairs {
            for id in Set(pair) { uses[id, default: 0] += list.count }
        }
        airportIDs = uses.keys.sorted { uses[$0]! != uses[$1]! ? uses[$0]! > uses[$1]! : $0 < $1 }
        countries = Set(airportIDs.compactMap(country)).sorted()

        let found = pairs.map { pair, list in
            var distance: Int?
            if let from = coordinate(pair[0]), let to = coordinate(pair[1]) {
                distance = Int(GreatCircle.distanceKm(from: from, to: to).rounded())
            }
            return Route(flights: list.sorted(by: comesFirst), km: distance)
        }
        routes = found.sorted {
            $0.flights.count != $1.flights.count ? $0.flights.count > $1.flights.count : comesFirst($0.flights[0], $1.flights[0])
        }
        // Rounded per flight, then added up, as the Profile and the server do.
        km = found.reduce(0) { $0 + ($1.km ?? 0) * $1.flights.count }
    }
}
