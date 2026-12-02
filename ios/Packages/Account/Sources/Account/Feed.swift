import Foundation
import Observation

/// One check-in in the feed, as `get_feed` returns it.
public struct FeedItem: Hashable, Sendable, Identifiable, Decodable {
    public let id: UUID
    public let userID: UUID
    public let username: String
    public let displayName: String?
    /// `spotted`, `flown` or `airport`. An open set, so newer kinds still show.
    public let kind: String
    public let occurredAt: Date
    /// The time exactly as the server sent it. Paging sends it back unchanged, because rounding it would skip or repeat rows.
    public let cursorTime: String
    public let registration: String?
    public let typeICAO: String?
    public let typeName: String?
    public let airportCode: String?
    /// The airport's ID in the reference data, for opening its page.
    public let airportID: Int?
    public let originCode: String?
    public let destinationCode: String?
    public let flightNumber: String?
    public let distanceKm: Int?
    /// The airports of a flight, for opening their pages. Only from `get_checkin`.
    public let originID: Int?
    public let destinationID: Int?
    /// Your own flight's cabin and seat. Never sent for other people's check-ins.
    public let cabin: String?
    public let seat: String?
    public let salutes: Int
    public let comments: Int
    public let saluted: Bool
    /// `false` when only the day is known (a date-only entry): then no time of day is shown.
    public let timeKnown: Bool

    public init(
        id: UUID, userID: UUID, username: String, displayName: String? = nil, kind: String, occurredAt: Date,
        cursorTime: String? = nil, registration: String? = nil, typeICAO: String? = nil, typeName: String? = nil,
        airportCode: String? = nil, airportID: Int? = nil, originCode: String? = nil, destinationCode: String? = nil,
        flightNumber: String? = nil, distanceKm: Int? = nil, originID: Int? = nil, destinationID: Int? = nil,
        cabin: String? = nil, seat: String? = nil, salutes: Int = 0, comments: Int = 0, saluted: Bool = false, timeKnown: Bool = true
    ) {
        self.id = id
        self.userID = userID
        self.username = username
        self.displayName = displayName
        self.kind = kind
        self.occurredAt = occurredAt
        self.cursorTime = cursorTime ?? ISO8601DateFormatter().string(from: occurredAt)
        self.registration = registration
        self.typeICAO = typeICAO
        self.typeName = typeName
        self.airportCode = airportCode
        self.airportID = airportID
        self.originCode = originCode
        self.destinationCode = destinationCode
        self.flightNumber = flightNumber
        self.distanceKm = distanceKm
        self.originID = originID
        self.destinationID = destinationID
        self.cabin = cabin
        self.seat = seat
        self.salutes = salutes
        self.comments = comments
        self.saluted = saluted
        self.timeKnown = timeKnown
    }

    /// The same check-in with new counts, for updates that don't need another request.
    public func updating(salutes: Int? = nil, comments: Int? = nil, saluted: Bool? = nil) -> FeedItem {
        FeedItem(
            id: id, userID: userID, username: username, displayName: displayName, kind: kind, occurredAt: occurredAt,
            cursorTime: cursorTime, registration: registration, typeICAO: typeICAO, typeName: typeName,
            airportCode: airportCode, airportID: airportID, originCode: originCode, destinationCode: destinationCode,
            flightNumber: flightNumber, distanceKm: distanceKm, originID: originID, destinationID: destinationID,
            cabin: cabin, seat: seat, salutes: salutes ?? self.salutes,
            comments: comments ?? self.comments, saluted: saluted ?? self.saluted, timeKnown: timeKnown
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id, username, kind, registration, salutes, comments, saluted
        case userID = "user_id"
        case displayName = "display_name"
        case occurredAt = "occurred_at"
        case typeICAO = "type_icao"
        case typeName = "type_name"
        case airportCode = "airport_code"
        case airportID = "airport_id"
        case originCode = "origin_code"
        case destinationCode = "destination_code"
        case flightNumber = "flight_number"
        case distanceKm = "distance_km"
        case originID = "origin_id"
        case destinationID = "destination_id"
        case cabin, seat
        case cursorTime = "cursor_time"
        case timeKnown = "time_known"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        userID = try c.decode(UUID.self, forKey: .userID)
        username = try c.decode(String.self, forKey: .username)
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName)
        kind = try c.decode(String.self, forKey: .kind)
        let time = try c.decode(String.self, forKey: .occurredAt)
        guard let date = Self.parse(time) else {
            throw DecodingError.dataCorruptedError(forKey: .occurredAt, in: c, debugDescription: "Not a date: \(time)")
        }
        occurredAt = date
        // The time the list is sorted by, for asking for the next page. Without it the day of the event is used.
        cursorTime = try c.decodeIfPresent(String.self, forKey: .cursorTime) ?? time
        registration = try c.decodeIfPresent(String.self, forKey: .registration)
        typeICAO = try c.decodeIfPresent(String.self, forKey: .typeICAO)
        typeName = try c.decodeIfPresent(String.self, forKey: .typeName)
        airportCode = try c.decodeIfPresent(String.self, forKey: .airportCode)
        airportID = try c.decodeIfPresent(Int.self, forKey: .airportID)
        originCode = try c.decodeIfPresent(String.self, forKey: .originCode)
        destinationCode = try c.decodeIfPresent(String.self, forKey: .destinationCode)
        flightNumber = try c.decodeIfPresent(String.self, forKey: .flightNumber)
        distanceKm = try c.decodeIfPresent(Int.self, forKey: .distanceKm)
        originID = try c.decodeIfPresent(Int.self, forKey: .originID)
        destinationID = try c.decodeIfPresent(Int.self, forKey: .destinationID)
        cabin = try c.decodeIfPresent(String.self, forKey: .cabin)
        seat = try c.decodeIfPresent(String.self, forKey: .seat)
        salutes = try c.decodeIfPresent(Int.self, forKey: .salutes) ?? 0
        comments = try c.decodeIfPresent(Int.self, forKey: .comments) ?? 0
        saluted = try c.decodeIfPresent(Bool.self, forKey: .saluted) ?? false
        timeKnown = try c.decodeIfPresent(Bool.self, forKey: .timeKnown) ?? true
    }

    /// Postgres sends times with or without fractions of a second.
    static func parse(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text) ?? plain.date(from: text)
    }
}

/// Where the next page starts: the last item of the page before.
public struct FeedCursor: Equatable, Sendable {
    public let time: String
    public let id: UUID

    public init(time: String, id: UUID) {
        self.time = time
        self.id = id
    }
}

/// What the Feed tab is sorted by. The raw values are what the server expects.
public enum FeedSort: String, CaseIterable, Sendable {
    /// The day of the event: the flight, the sighting or the visit.
    case occurred
    /// When it was checked in, so a flight added later shows at the top.
    case created
}

/// A photo on a check-in, with a link that works for a limited time.
public struct FeedPhoto: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let checkInID: UUID
    public let url: URL
    public let width: Int?
    public let height: Int?

    public init(id: UUID, checkInID: UUID, url: URL, width: Int? = nil, height: Int? = nil) {
        self.id = id
        self.checkInID = checkInID
        self.url = url
        self.width = width
        self.height = height
    }
}

/// A few numbers about one airport over the last 30 days, among the check-ins the caller may see.
public struct AirportActivity: Equatable, Sendable, Decodable {
    public struct Spotter: Equatable, Sendable, Identifiable, Decodable {
        public let userID: UUID
        public let username: String
        public let displayName: String?
        public let checkIns: Int
        public var id: UUID { userID }

        public init(userID: UUID, username: String, displayName: String? = nil, checkIns: Int) {
            self.userID = userID
            self.username = username
            self.displayName = displayName
            self.checkIns = checkIns
        }

        private enum CodingKeys: String, CodingKey {
            case username
            case userID = "user_id"
            case displayName = "display_name"
            case checkIns = "checkins"
        }
    }

    public let checkIns: Int
    public let aircraft: Int
    public let topSpotters: [Spotter]

    public init(checkIns: Int, aircraft: Int, topSpotters: [Spotter] = []) {
        self.checkIns = checkIns
        self.aircraft = aircraft
        self.topSpotters = topSpotters
    }

    private enum CodingKeys: String, CodingKey {
        case aircraft
        case checkIns = "checkins_30d"
        case aircraft30 = "aircraft_30d"
        case topSpotters = "top_spotters"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        checkIns = try c.decodeIfPresent(Int.self, forKey: .checkIns) ?? 0
        aircraft = try c.decodeIfPresent(Int.self, forKey: .aircraft30) ?? 0
        topSpotters = try c.decodeIfPresent([Spotter].self, forKey: .topSpotters) ?? []
    }
}

/// A few numbers about one aircraft type over the last 30 days, among the check-ins the caller may see.
public struct TypeActivity: Equatable, Sendable, Decodable {
    public let checkIns: Int
    public let airports: Int
    public let topSpotters: [AirportActivity.Spotter]

    public init(checkIns: Int, airports: Int, topSpotters: [AirportActivity.Spotter] = []) {
        self.checkIns = checkIns
        self.airports = airports
        self.topSpotters = topSpotters
    }

    private enum CodingKeys: String, CodingKey {
        case checkIns = "checkins_30d"
        case airports = "airports_30d"
        case topSpotters = "top_spotters"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        checkIns = try c.decodeIfPresent(Int.self, forKey: .checkIns) ?? 0
        airports = try c.decodeIfPresent(Int.self, forKey: .airports) ?? 0
        topSpotters = try c.decodeIfPresent([AirportActivity.Spotter].self, forKey: .topSpotters) ?? []
    }
}

/// An airport with many check-ins lately, among those the caller may see.
public struct ActiveAirport: Equatable, Sendable, Identifiable, Decodable {
    public let airportID: Int
    public let code: String
    public let name: String
    public let city: String?
    public let checkIns: Int
    public let people: Int
    public var id: Int { airportID }

    public init(airportID: Int, code: String, name: String, city: String? = nil, checkIns: Int, people: Int) {
        self.airportID = airportID
        self.code = code
        self.name = name
        self.city = city
        self.checkIns = checkIns
        self.people = people
    }

    private enum CodingKeys: String, CodingKey {
        case people, city
        case airportID = "airport_id"
        case code = "airport_code"
        case name = "airport_name"
        case checkIns = "checkins"
    }
}

public protocol FeedBackend: Sendable {
    func feed(after cursor: FeedCursor?, pageSize: Int, sort: FeedSort) async throws -> [FeedItem]
    /// One check-in by id, or `nil` when it doesn't exist or the caller may not see it.
    func checkIn(_ id: UUID) async throws -> FeedItem?
    /// Deletes one of your own check-ins, with its photos, salutes and comments. Does nothing if it is already gone.
    func deleteCheckIn(_ id: UUID) async throws
    /// Deletes one photo of your own check-in for good, file included. The check-in, its other photos, salutes and comments
    /// stay. Does nothing if the photo is already gone.
    func deletePhoto(checkIn: UUID, photo: UUID) async throws
    /// One person's check-ins that the caller may see, newest first.
    func personCheckIns(of person: UUID, after cursor: FeedCursor?, pageSize: Int) async throws -> [FeedItem]
    /// The check-ins at one airport that the caller may see, newest first.
    func airportCheckIns(at airport: Int, after cursor: FeedCursor?, pageSize: Int) async throws -> [FeedItem]
    func airportActivity(at airport: Int) async throws -> AirportActivity
    /// The check-ins of one aircraft type that the caller may see, newest first.
    func typeCheckIns(of type: String, after cursor: FeedCursor?, pageSize: Int) async throws -> [FeedItem]
    func typeActivity(of type: String) async throws -> TypeActivity
    /// The check-ins of one aircraft, by registration, that the caller may see, newest first.
    func registrationCheckIns(of registration: String, after cursor: FeedCursor?, pageSize: Int) async throws -> [FeedItem]
    /// The airports with the most check-ins in the last `days` days, busiest first.
    func activeAirports(days: Int, limit: Int) async throws -> [ActiveAirport]
    /// The photos of these check-ins that the caller may see, in order, with signed links.
    func photos(for checkIns: [UUID]) async throws -> [FeedPhoto]
    /// The friends tagged on these check-ins, for the ones the caller may see.
    func tags(for checkIns: [UUID]) async throws -> [UUID: [PersonTag]]
    /// The badges these check-ins earned, for the ones the caller may see. Hidden badges are never in it.
    func badges(for checkIns: [UUID]) async throws -> [UUID: [FeedBadge]]
    /// The caller's mutual friends who allow being tagged.
    func taggableFriends() async throws -> [PersonTag]
    /// The friends who added this check-in of the caller's to their own logbook. Empty for anyone but its author.
    func checkInCopies(_ checkIn: UUID) async throws -> [PersonTag]
    /// The friends' flights and visits the caller is tagged on and has not taken over (#273).
    func companionRequests() async throws -> [CompanionRequest]
    /// The caller's own flights that are the same flight as this one they were tagged on, best first.
    func matchingFlights(for source: UUID) async throws -> [MatchingFlight]
    /// "Keep mine": links a check-in the caller has to the friend's. False when the server refuses.
    func linkCompanion(mine: UUID, source: UUID) async throws -> Bool
    /// "Replace the flight data": the new facts, or nil when the server refuses.
    func replaceFlightData(mine: UUID, source: UUID) async throws -> ReplacedFlight?
    /// On a copy: the person whose check-in it was taken from.
    func checkInSource(_ copy: UUID) async throws -> PersonTag?
    /// The caller leaves a check-in they are tagged on, for good.
    func removeMyTag(_ checkIn: UUID) async throws
    /// Whether friends may tag the caller, and changing it.
    func allowsTags(of me: UUID) async throws -> Bool
    func setAllowsTags(_ allowed: Bool, as me: UUID) async throws
}

extension FeedBackend {
    public func tags(for checkIns: [UUID]) async throws -> [UUID: [PersonTag]] { [:] }
    public func badges(for checkIns: [UUID]) async throws -> [UUID: [FeedBadge]] { [:] }
    public func taggableFriends() async throws -> [PersonTag] { [] }
    public func checkInCopies(_ checkIn: UUID) async throws -> [PersonTag] { [] }
    public func companionRequests() async throws -> [CompanionRequest] { [] }
    public func matchingFlights(for source: UUID) async throws -> [MatchingFlight] { [] }
    public func linkCompanion(mine: UUID, source: UUID) async throws -> Bool { false }
    public func replaceFlightData(mine: UUID, source: UUID) async throws -> ReplacedFlight? { nil }
    public func checkInSource(_ copy: UUID) async throws -> PersonTag? { nil }
    public func removeMyTag(_ checkIn: UUID) async throws {}
    public func allowsTags(of me: UUID) async throws -> Bool { true }
    public func setAllowsTags(_ allowed: Bool, as me: UUID) async throws {}
}

/// A friend who is tagged on a check-in, or who can be.
public struct PersonTag: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let username: String
    public let displayName: String?

    public init(id: UUID, username: String, displayName: String?) {
        self.id = id
        self.username = username
        self.displayName = displayName
    }

    /// The name to show: the display name if there is one, otherwise the username.
    public var name: String {
        if let displayName, !displayName.trimmingCharacters(in: .whitespaces).isEmpty { return displayName }
        return username
    }
}

/// The Feed tab's data: your check-ins and those of people you follow, newest first, in pages.
@MainActor
@Observable
public final class FeedStore {
    public static let pageSize = 30

    public private(set) var items: [FeedItem] = []
    public private(set) var isLoading = false
    /// The last page was short, so there is nothing older.
    public private(set) var reachedEnd = false
    public private(set) var failure: AccountError?
    /// True once a first page was loaded, so an empty feed isn't shown while it is still loading.
    public private(set) var hasLoaded = false
    /// The photos of the check-ins in `items`. A card shows its photos once they arrive.
    public private(set) var photos: [UUID: [FeedPhoto]] = [:]
    /// The friends tagged on the check-ins in `items`. A card shows them once they arrive.
    public private(set) var tags: [UUID: [PersonTag]] = [:]
    /// The badges the check-ins in `items` earned. A card shows them once they arrive.
    public private(set) var badges: [UUID: [FeedBadge]] = [:]

    /// How the Feed tab is sorted. The lists of a person, an airport or an aircraft are always by the day of the event.
    /// Changing it needs a refresh.
    public var sort: FeedSort = .created

    /// Told after the person saluted or commented, so the app can offer notifications at a good moment.
    @ObservationIgnored public var onSocialAction: (@MainActor () -> Void)?

    private let backend: FeedBackend
    /// A person's page lists only their check-ins. `nil` is the Feed tab.
    private let person: UUID?
    /// An airport's page lists the check-ins there.
    private let airport: Int?
    /// An aircraft type's page lists the check-ins of that type (its ICAO code).
    private let type: String?
    /// An aircraft's page lists the check-ins of that registration.
    private let registration: String?
    private let reactions: ReactionBackend
    private let userID: @MainActor () -> UUID?
    /// Changes whenever the list restarts, so an answer to an older request is dropped.
    private var generation = 0

    public init(backend: FeedBackend, reactions: ReactionBackend, person: UUID? = nil, airport: Int? = nil, type: String? = nil,
                registration: String? = nil, userID: @escaping @MainActor () -> UUID?) {
        self.backend = backend
        self.person = person
        self.airport = airport
        self.type = type
        self.registration = registration
        self.reactions = reactions
        self.userID = userID
    }

    /// One check-in by id, for opening it from a notification. `nil` when it doesn't exist or can't be seen.
    public func checkIn(_ id: UUID) async -> FeedItem? {
        try? await backend.checkIn(id)
    }

    /// Deletes one of your own check-ins on the server and takes it out of this list. Returns `false` if that failed,
    /// in which case the check-in stays.
    public func deleteCheckIn(_ id: UUID) async -> Bool {
        do {
            try await backend.deleteCheckIn(id)
            remove(id)
            return true
        } catch {
            failure = (error as? AccountError) ?? .unknown
            return false
        }
    }

    /// Deletes one photo of your own check-in on the server and takes it out of this list. Returns `false` if that failed,
    /// in which case the photo stays. The check-in stays either way, also when it was the last photo.
    public func deletePhoto(_ photo: FeedPhoto) async -> Bool {
        do {
            try await backend.deletePhoto(checkIn: photo.checkInID, photo: photo.id)
            forget(photo)
            return true
        } catch {
            failure = (error as? AccountError) ?? .unknown
            return false
        }
    }

    /// A photo taken out of the list for a moment, so it can go back (#437).
    public struct HeldPhoto {
        fileprivate let photo: FeedPhoto
        fileprivate let index: Int
    }

    /// Takes a photo out of the list at once and hands it back as `HeldPhoto`, for an undo window before it is deleted.
    /// `nil` if it is not in this list.
    public func holdPhoto(_ photo: FeedPhoto) -> HeldPhoto? {
        guard let index = photos[photo.checkInID]?.firstIndex(where: { $0.id == photo.id }) else { return nil }
        forget(photo)
        return HeldPhoto(photo: photo, index: index)
    }

    /// Puts a held photo back where it was, unless it is already there.
    public func restorePhoto(_ held: HeldPhoto) {
        var list = photos[held.photo.checkInID] ?? []
        guard !list.contains(where: { $0.id == held.photo.id }) else { return }
        list.insert(held.photo, at: min(held.index, list.count))
        photos[held.photo.checkInID] = list
    }

    /// Takes a photo out of this list, for example one that was deleted from another list.
    public func forget(_ photo: FeedPhoto) {
        photos[photo.checkInID]?.removeAll { $0.id == photo.id }
    }

    /// A check-in taken out of the list for a moment, with its photos, friends and badges, so it can go back (#437).
    public struct Held {
        fileprivate let item: FeedItem
        fileprivate let index: Int
        fileprivate let photos: [FeedPhoto]?
        fileprivate let tags: [PersonTag]?
        fileprivate let badges: [FeedBadge]?
    }

    /// Takes a check-in out of the list at once and hands it back as `Held`, for an undo window before it is deleted.
    /// `nil` if it is not in this list.
    public func hold(_ id: UUID) -> Held? {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
        let held = Held(item: items[index], index: index, photos: photos[id], tags: tags[id], badges: badges[id])
        remove(id)
        return held
    }

    /// Puts a held check-in back where it was, unless it is already in the list.
    public func restore(_ held: Held) {
        guard !items.contains(where: { $0.id == held.item.id }) else { return }
        items.insert(held.item, at: min(held.index, items.count))
        photos[held.item.id] = held.photos
        tags[held.item.id] = held.tags
        badges[held.item.id] = held.badges
    }

    /// Takes a check-in out of this list, for example one that was deleted from another list.
    public func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        photos[id] = nil
        tags[id] = nil
        badges[id] = nil
    }

    /// Salutes or un-salutes a check-in. The card changes at once, and goes back if the request fails.
    public func toggleSalute(_ id: UUID) async {
        guard let me = userID(), let index = items.firstIndex(where: { $0.id == id }) else { return }
        let before = items[index]
        let on = !before.saluted
        items[index] = before.updating(salutes: max(0, before.salutes + (on ? 1 : -1)), saluted: on)
        do {
            try await reactions.setSalute(on, checkIn: id, as: me)
            failure = nil
            if on { onSocialAction?() }
        } catch {
            if let now = items.firstIndex(where: { $0.id == id }) { items[now] = items[now].updating(salutes: before.salutes, saluted: before.saluted) }
            failure = (error as? AccountError) ?? .unknown
        }
    }

    /// A list of one person's check-ins, with the same cards, salutes and comments as the feed.
    public func personStore(for id: UUID) -> FeedStore {
        let store = FeedStore(backend: backend, reactions: reactions, person: id, userID: userID)
        store.onSocialAction = onSocialAction
        return store
    }

    /// A list of the check-ins at one airport.
    public func airportStore(for id: Int) -> FeedStore {
        let store = FeedStore(backend: backend, reactions: reactions, airport: id, userID: userID)
        store.onSocialAction = onSocialAction
        return store
    }

    /// A list of the check-ins of one aircraft type.
    public func typeStore(for code: String) -> FeedStore {
        let store = FeedStore(backend: backend, reactions: reactions, type: code, userID: userID)
        store.onSocialAction = onSocialAction
        return store
    }

    /// A list of the check-ins of one aircraft, by registration.
    public func registrationStore(for registration: String) -> FeedStore {
        let store = FeedStore(backend: backend, reactions: reactions, registration: registration, userID: userID)
        store.onSocialAction = onSocialAction
        return store
    }

    /// The counts for one aircraft type page.
    public func typeActivity(of code: String) async throws -> TypeActivity {
        try await backend.typeActivity(of: code)
    }

    /// The counts for one airport page.
    public func airportActivity(at id: Int) async throws -> AirportActivity {
        try await backend.airportActivity(at: id)
    }

    /// The busiest airports lately, for the Explore tab.
    public func activeAirports(days: Int = 7, limit: Int = 10) async throws -> [ActiveAirport] {
        try await backend.activeAirports(days: days, limit: limit)
    }

    /// The comments of one check-in. Its count is kept in step with the card.
    public func commentStore(for id: UUID) -> CheckInCommentStore {
        CheckInCommentStore(
            checkIn: id, backend: reactions, userID: userID,
            onCountChange: { [weak self] count in self?.setCommentCount(count, for: id) },
            onPosted: { [weak self] in self?.onSocialAction?() }
        )
    }

    /// Keeps a card's comment count in step with the comments screen.
    public func setCommentCount(_ count: Int, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].comments != count else { return }
        items[index] = items[index].updating(comments: count)
    }

    /// Loads the newest page and replaces the list. Keeps the old list when it fails. The first load tries a second time
    /// after a moment, because right after the app starts the network or the sign-in is often not ready yet, and an error
    /// that goes away by itself should not be shown.
    public func refresh() async {
        generation += 1
        let mine = generation
        isLoading = true
        // A new attempt is not a failure yet: without this the old error stays on screen while the list loads again.
        if !hasLoaded { failure = nil }
        defer { if mine == generation { isLoading = false } }
        for attempt in 1...2 {
            do {
                let page = try await fetch(after: nil)
                guard mine == generation else { return }
                items = Self.unique(page)
                reachedEnd = page.count < Self.pageSize
                failure = nil
                hasLoaded = true
                // What is on screen stays until the new data is there, and each part is swapped in one step: emptying them first made
                // every card lose its photo, tags and badges for a moment and come back one by one (#345).
                await loadPhotos(for: items.map(\.id), generation: mine, replacing: true)
                await loadTags(for: items.map(\.id), generation: mine, replacing: true)
                await loadBadges(for: items.map(\.id), generation: mine, replacing: true)
                return
            } catch {
                guard mine == generation else { return }
                if attempt == 1, !hasLoaded {
                    try? await Task.sleep(for: retryDelay)
                    guard mine == generation else { return }
                    continue
                }
                failure = (error as? AccountError) ?? .unknown
            }
        }
    }

    /// How long the first load waits before it tries again. Tests make it short.
    public var retryDelay: Duration = .seconds(1.5)

    /// Loads the next older page. Does nothing while loading, at the end, or before the first page.
    public func loadMore() async {
        guard hasLoaded, !isLoading, !reachedEnd, let last = items.last else { return }
        let mine = generation
        isLoading = true
        defer { if mine == generation { isLoading = false } }
        do {
            let page = try await fetch(after: FeedCursor(time: last.cursorTime, id: last.id))
            guard mine == generation else { return }
            let known = Set(items.map(\.id))
            let added = Self.unique(page).filter { !known.contains($0.id) }
            items += added
            reachedEnd = page.count < Self.pageSize
            failure = nil
            await loadPhotos(for: added.map(\.id), generation: mine)
            await loadTags(for: added.map(\.id), generation: mine)
            await loadBadges(for: added.map(\.id), generation: mine)
        } catch {
            guard mine == generation else { return }
            failure = (error as? AccountError) ?? .unknown
        }
    }

    private func fetch(after cursor: FeedCursor?) async throws -> [FeedItem] {
        if let person {
            return try await backend.personCheckIns(of: person, after: cursor, pageSize: Self.pageSize)
        }
        if let registration {
            return try await backend.registrationCheckIns(of: registration, after: cursor, pageSize: Self.pageSize)
        }
        if let type {
            return try await backend.typeCheckIns(of: type, after: cursor, pageSize: Self.pageSize)
        }
        if let airport {
            return try await backend.airportCheckIns(at: airport, after: cursor, pageSize: Self.pageSize)
        }
        return try await backend.feed(after: cursor, pageSize: Self.pageSize, sort: sort)
    }

    /// Photos are a bonus: if they can't be loaded, the cards stay as they are.
    /// `replacing` swaps the whole set in one step (a refresh); otherwise the new ones are added to what is there (a next page).
    private func loadPhotos(for ids: [UUID], generation mine: Int, replacing: Bool = false) async {
        guard !ids.isEmpty, let found = try? await backend.photos(for: ids), mine == generation else { return }
        let grouped = Dictionary(grouping: found, by: \.checkInID)
        if replacing { photos = grouped } else { photos.merge(grouped) { _, new in new } }
    }

    /// Tags are a bonus too: if they can't be loaded, the cards stay as they are.
    private func loadTags(for ids: [UUID], generation mine: Int, replacing: Bool = false) async {
        guard !ids.isEmpty, let found = try? await backend.tags(for: ids), mine == generation else { return }
        if replacing { tags = found } else { tags.merge(found) { _, new in new } }
    }

    /// Badges are a bonus as well: if they can't be loaded, the cards stay as they are.
    private func loadBadges(for ids: [UUID], generation mine: Int, replacing: Bool = false) async {
        guard !ids.isEmpty, let found = try? await backend.badges(for: ids), mine == generation else { return }
        if replacing { badges = found } else { badges.merge(found) { _, new in new } }
    }

    /// The tags of one check-in, loaded again, for example after they were changed.
    public func reloadTags(for id: UUID) async {
        guard let found = try? await backend.tags(for: [id]) else { return }
        tags[id] = found[id] ?? []
    }

    /// Your mutual friends who allow being tagged. Empty if they can't be loaded.
    public func taggableFriends() async -> [PersonTag] {
        (try? await backend.taggableFriends()) ?? []
    }

    /// The open requests: friends' flights and visits you are tagged on and have not taken over. Loaded again after each answer.
    public private(set) var companionRequests: [CompanionRequest] = []

    public func loadCompanionRequests() async {
        guard let found = try? await backend.companionRequests() else { return }
        companionRequests = found
    }

    /// Your own flights that are the same flight as this request's. Empty when there are none or it can't be asked (offline).
    public func matches(for source: UUID) async -> [MatchingFlight] {
        (try? await backend.matchingFlights(for: source)) ?? []
    }

    /// Links your flight to the friend's. Throws when the server can't be reached; false when it refuses.
    public func link(mine: UUID, to source: UUID) async throws -> Bool {
        let done = try await backend.linkCompanion(mine: mine, source: source)
        if done { companionRequests.removeAll { $0.checkInID == source } }
        return done
    }

    /// Takes the friend's flight data over into your flight. Throws when the server can't be reached; nil when it refuses.
    public func replace(mine: UUID, with source: UUID) async throws -> ReplacedFlight? {
        let facts = try await backend.replaceFlightData(mine: mine, source: source)
        if facts != nil { companionRequests.removeAll { $0.checkInID == source } }
        return facts
    }

    /// The request was answered some other way (the copy was made on this phone): it is not open any more.
    public func requestAnswered(_ source: UUID) {
        companionRequests.removeAll { $0.checkInID == source }
    }

    /// The person a copy of yours was taken from, if any.
    public func source(of copy: UUID) async -> PersonTag? {
        (try? await backend.checkInSource(copy)) ?? nil
    }

    /// The friends who added your check-in to their own logbook. Empty if there are none or it can't be loaded.
    public func copies(of checkIn: UUID) async -> [PersonTag] {
        (try? await backend.checkInCopies(checkIn)) ?? []
    }

    /// Leaves a check-in you are tagged on. Returns `false` if that failed, in which case you stay on it.
    public func removeMyTag(_ id: UUID) async -> Bool {
        do {
            try await backend.removeMyTag(id)
            if let me = userID() { tags[id]?.removeAll { $0.id == me } }
            return true
        } catch {
            failure = (error as? AccountError) ?? .unknown
            return false
        }
    }

    /// Whether friends may tag you, and changing it.
    public func allowsTags() async -> Bool {
        guard let me = userID() else { return true }
        return (try? await backend.allowsTags(of: me)) ?? true
    }

    public func setAllowsTags(_ allowed: Bool) async -> Bool {
        guard let me = userID() else { return false }
        do {
            try await backend.setAllowsTags(allowed, as: me)
            return true
        } catch {
            failure = (error as? AccountError) ?? .unknown
            return false
        }
    }

    /// Forgets everything, for example after signing out.
    public func clear() {
        generation += 1
        items = []
        photos = [:]
        tags = [:]
        badges = [:]
        isLoading = false
        reachedEnd = false
        failure = nil
        hasLoaded = false
    }

    private static func unique(_ page: [FeedItem]) -> [FeedItem] {
        var seen = Set<UUID>()
        return page.filter { seen.insert($0.id).inserted }
    }
}

/// One of your own check-ins as `get_my_checkins` returns it: everything the app keeps on the device, nothing hidden.
public struct MyCheckIn: Hashable, Sendable, Decodable {
    public let id: UUID
    public let kind: String
    public let occurredAt: Date
    /// The time exactly as the server sent it, for asking for the next page.
    public let cursorTime: String
    public let registration: String?
    public let typeICAO: String?
    public let airportID: Int?
    public let airportCode: String?
    public let originID: Int?
    public let destinationID: Int?
    public let originCode: String?
    public let destinationCode: String?
    public let flightNumber: String?
    public let cabin: String?
    public let seat: String?
    public let visitContext: String?
    public let latitude: Double?
    public let longitude: Double?
    /// `false` when the server only has a day for it.
    public let timeKnown: Bool

    private enum CodingKeys: String, CodingKey {
        case id, kind, registration, cabin, seat, latitude, longitude
        case timeKnown = "time_known"
        case occurredAt = "occurred_at"
        case typeICAO = "type_icao"
        case airportID = "airport_id"
        case airportCode = "airport_code"
        case originID = "origin_id"
        case destinationID = "destination_id"
        case originCode = "origin_code"
        case destinationCode = "destination_code"
        case flightNumber = "flight_number"
        case visitContext = "visit_context"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(String.self, forKey: .kind)
        let time = try c.decode(String.self, forKey: .occurredAt)
        guard let date = FeedItem.parse(time) else {
            throw DecodingError.dataCorruptedError(forKey: .occurredAt, in: c, debugDescription: "Not a date: \(time)")
        }
        occurredAt = date
        cursorTime = time
        registration = try c.decodeIfPresent(String.self, forKey: .registration)
        typeICAO = try c.decodeIfPresent(String.self, forKey: .typeICAO)
        airportID = try c.decodeIfPresent(Int.self, forKey: .airportID)
        airportCode = try c.decodeIfPresent(String.self, forKey: .airportCode)
        originID = try c.decodeIfPresent(Int.self, forKey: .originID)
        destinationID = try c.decodeIfPresent(Int.self, forKey: .destinationID)
        originCode = try c.decodeIfPresent(String.self, forKey: .originCode)
        destinationCode = try c.decodeIfPresent(String.self, forKey: .destinationCode)
        flightNumber = try c.decodeIfPresent(String.self, forKey: .flightNumber)
        cabin = try c.decodeIfPresent(String.self, forKey: .cabin)
        seat = try c.decodeIfPresent(String.self, forKey: .seat)
        visitContext = try c.decodeIfPresent(String.self, forKey: .visitContext)
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        timeKnown = try c.decodeIfPresent(Bool.self, forKey: .timeKnown) ?? true
    }
}

/// The signed-in person's own check-ins, for putting them back on a device that has none of them.
public protocol MyCheckInsBackend: Sendable {
    /// One page, oldest first, after the check-in with this time and id.
    func myCheckIns(after cursor: FeedCursor?, pageSize: Int) async throws -> [MyCheckIn]
}

/// A badge a check-in earned, as its card shows it.
public struct FeedBadge: Identifiable, Hashable, Sendable {
    public let id: String
    /// The name by language code, English always there.
    public let name: [String: String]
    public let category: String
    /// The value needed for each level, ascending. One entry for a single badge.
    public let levels: [Int]
    /// The level the check-in reached.
    public let level: Int

    public init(id: String, name: [String: String], category: String, levels: [Int], level: Int) {
        self.id = id
        self.name = name
        self.category = category
        self.levels = levels
        self.level = level
    }

    public var isSingle: Bool { levels.count <= 1 }

    /// The name in the first of `languages` that has one, then English.
    public func title(preferring languages: [String]) -> String {
        for language in languages {
            let code = language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? language
            if let text = name[code] { return text }
        }
        return name["en"] ?? name.values.sorted().first ?? ""
    }
}
