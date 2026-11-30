import Foundation
import WingspotCore

/// The numbers of "Your year in review" (docs/YEAR-IN-REVIEW-PLAN.md). A value that is `nil` means its line is hidden.
/// Shared with the Android app and checked against `contracts/test-vectors/year-review.json`.
public struct YearReview: Equatable, Sendable, Encodable {
    /// With fewer check-ins than this, a friendly page shows instead of the cards.
    public static let minimumCheckIns = 5
    private static let earthKm = 40_075.0

    /// What the reference data knows about an airport.
    public struct Place: Sendable {
        public let coordinate: GeoCoordinate
        public let country: String?

        public init(coordinate: GeoCoordinate, country: String?) {
            self.coordinate = coordinate
            self.country = country
        }
    }

    public struct Badge: Sendable {
        public let id: String
        public let level: Int
        public let unlockedAt: Date?

        public init(id: String, level: Int, unlockedAt: Date?) {
            self.id = id
            self.level = level
            self.unlockedAt = unlockedAt
        }
    }

    public struct Top: Equatable, Sendable, Encodable {
        public let name: String
        public let count: Int
    }

    /// A flight's airports in the direction it was flown, with its distance (longest flight) or how often (most flown route).
    public struct Leg: Equatable, Sendable, Encodable {
        public let from: String
        public let to: String
        public var km: Int?
        public var count: Int?
    }

    /// The counted check-ins of the year, without the airport visits a flight adds.
    public private(set) var checkIns = 0
    public private(set) var tooThin = true
    public private(set) var sightings: Int?
    public private(set) var flights: Int?
    public private(set) var visits: Int?
    public private(set) var daysOut: Int?
    /// 1 is January.
    public private(set) var busiestMonth: Int?

    public private(set) var flightKm: Int?
    /// The distance as a share of the way around the Earth.
    public private(set) var earthPercent: Int?
    public private(set) var longest: Leg?
    public private(set) var topRoute: Leg?
    /// From the saved routes, for `flownRoutes` of the flights.
    public private(set) var flownKm: Int?
    public private(set) var flownRoutes: Int?

    public private(set) var airports: Int?
    /// Country codes in alphabetical order.
    public private(set) var countries: [String]?
    public private(set) var topAirport: Top?
    public private(set) var newAirports: Int?

    public private(set) var aircraft: Int?
    public private(set) var newAircraft: Int?
    public private(set) var topAircraft: Top?
    public private(set) var types: Int?
    /// The type code. The screen shows the type's name when the reference data has it.
    public private(set) var topType: Top?

    /// How many badges were unlocked or levelled up in the year.
    public private(set) var newBadges: Int?
    /// Up to six of them, newest first.
    public private(set) var badges: [String]?

    /// The year to show at this moment: the current one in December, the past one in January, otherwise none.
    public static func season(now: Date, timeZone: TimeZone) -> Int? {
        let parts = calendar(timeZone).dateComponents([.year, .month], from: now)
        switch parts.month {
        case 12: return parts.year
        case 1: return parts.year.map { $0 - 1 }
        default: return nil
        }
    }

    /// Always Gregorian: an iPhone can be set to another calendar.
    private static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// - Parameters:
    ///   - all: the whole logbook, because "new this year" needs the earlier years.
    ///   - userID: as in `CheckInStats`.
    ///   - routeKm: the flown length of each flight that has a saved route.
    public init(
        _ all: [LocalCheckIn], userID: UUID?, year: Int, timeZone: TimeZone,
        airport: (Int) -> Place?, routeKm: [UUID: Double] = [:], badges allBadges: [Badge] = []
    ) {
        let calendar = Self.calendar(timeZone)
        func yearOf(_ date: Date) -> Int { calendar.component(.year, from: date) }

        let logbook = CheckInStats.counted(all, userID: userID)
        let inYear = logbook.filter { yearOf($0.occurredAt) == year }
        let before = logbook.filter { yearOf($0.occurredAt) < year }

        // A flight also saves a departing and an arriving airport visit. Visits without a link are found by time and
        // airport, as `updateFlown` does. The owner is not compared: the list is already one account's.
        var flightAirports = [Date: Set<Int>]()
        for flight in logbook where flight.kind == "flown" {
            flightAirports[flight.occurredAt, default: []].formUnion([flight.originID, flight.destinationID].compactMap { $0 })
        }
        let own = inYear.filter { entry in
            guard entry.kind == "airport", entry.visitContext == "departing" || entry.visitContext == "arriving" else { return true }
            if entry.flightID != nil { return false }
            guard let id = entry.airportID else { return true }
            return !(flightAirports[entry.occurredAt]?.contains(id) ?? false)
        }

        checkIns = own.count
        tooThin = checkIns < Self.minimumCheckIns
        let flown = inYear.filter { $0.kind == "flown" }
        sightings = Self.positive(own.count { $0.kind == "spotted" })
        flights = Self.positive(flown.count)
        visits = Self.positive(own.count { $0.kind == "airport" })

        let days = Set(own.map { calendar.startOfDay(for: $0.occurredAt) }).count
        daysOut = days >= 2 ? days : nil
        let months = Dictionary(grouping: own) { calendar.component(.month, from: $0.occurredAt) }.mapValues(\.count)
        if months.count >= 2 {
            busiestMonth = months.max { ($0.value, $0.key) < ($1.value, $1.key) }?.key
        }

        // Flights. Equal distance or count: the most recent wins, then the first name.
        var places = [Int: Place]()
        for id in Set(flown.flatMap { [$0.originID, $0.destinationID].compactMap { $0 } }) { places[id] = airport(id) }
        func name(_ flight: LocalCheckIn) -> String { "\(flight.originCode ?? "")-\(flight.destinationCode ?? "")" }
        func older(_ a: LocalCheckIn, _ b: LocalCheckIn) -> Bool {
            a.occurredAt != b.occurredAt ? a.occurredAt < b.occurredAt : name(a) > name(b)
        }

        let measured: [(flight: LocalCheckIn, km: Int)] = flown.compactMap { flight in
            guard let origin = flight.originID, let destination = flight.destinationID,
                  let from = places[origin], let to = places[destination] else { return nil }
            return (flight, Int(GreatCircle.distanceKm(from: from.coordinate, to: to.coordinate).rounded()))
        }
        let total = measured.reduce(0) { $0 + $1.km }
        flightKm = Self.positive(total)
        let share = Double(total) / Self.earthKm
        earthPercent = share >= 0.05 ? Int((share * 100).rounded()) : nil
        if let top = measured.max(by: { $0.km != $1.km ? $0.km < $1.km : older($0.flight, $1.flight) }), top.km > 0 {
            longest = Leg(from: top.flight.originCode ?? "", to: top.flight.destinationCode ?? "", km: top.km)
        }

        // Both directions are one route.
        var routes = [Set<Int>: [LocalCheckIn]]()
        for flight in flown {
            guard let origin = flight.originID, let destination = flight.destinationID else { continue }
            routes[[origin, destination], default: []].append(flight)
        }
        let ranked = routes.values.compactMap { list in list.max(by: older).map { (latest: $0, count: list.count) } }
        if let top = ranked.max(by: { $0.count != $1.count ? $0.count < $1.count : older($0.latest, $1.latest) }), top.count >= 2 {
            topRoute = Leg(from: top.latest.originCode ?? "", to: top.latest.destinationCode ?? "", count: top.count)
        }

        let saved = flown.compactMap { routeKm[$0.id] }
        flownKm = Self.positive(Int(saved.reduce(0, +).rounded()))
        flownRoutes = flownKm == nil ? nil : saved.count

        // Airports and aircraft, with the automatic visits, so they count as on the Profile and in Collections.
        let stats = CheckInStats(inYear, userID: userID)
        let collections = CheckInCollections(inYear, userID: userID)
        airports = Self.positive(stats.airports)
        let codes = Set(stats.airportIDs.compactMap { airport($0)?.country }).sorted()
        countries = codes.isEmpty ? nil : codes
        topAirport = Self.top(collections.airports)
        aircraft = Self.positive(stats.aircraft)
        topAircraft = Self.top(collections.aircraft)
        types = Self.positive(stats.types)
        topType = Self.top(collections.types)

        if !before.isEmpty {
            var seenAirports = CheckInStats(before, userID: userID).airportIDs
            for flight in before where flight.kind == "flown" {
                seenAirports.formUnion([flight.originID, flight.destinationID].compactMap { $0 })
            }
            newAirports = Self.positive(stats.airportIDs.subtracting(seenAirports).count)
            newAircraft = Self.positive(Set(inYear.compactMap(\.registration)).subtracting(before.compactMap(\.registration)).count)
        }

        // Spelled out with types: an older compiler gives up on this as one chain.
        let inThisYear: [(id: String, at: Date)] = allBadges.compactMap { (badge: Badge) -> (id: String, at: Date)? in
            guard badge.level > 0, let at = badge.unlockedAt, yearOf(at) == year else { return nil }
            return (badge.id, at)
        }
        let unlocked = inThisYear.sorted { (a: (id: String, at: Date), b: (id: String, at: Date)) -> Bool in
            if a.at != b.at { return a.at > b.at }
            return a.id < b.id
        }
        newBadges = Self.positive(unlocked.count)
        badges = unlocked.isEmpty ? nil : unlocked.prefix(6).map(\.id)
    }

    /// A result is never shown as zero.
    private static func positive(_ value: Int) -> Int? { value > 0 ? value : nil }

    /// The lists are already in the fixed tie order. A "most …" line needs a count of 2.
    private static func top(_ entries: [CheckInCollections.Entry]) -> Top? {
        entries.first.flatMap { $0.count >= 2 ? Top(name: $0.title, count: $0.count) : nil }
    }
}
