import Account
import Persistence
import ReferenceData
import SwiftUI
import WingspotCore

/// Whether "Your year in review" shows, and for which year (docs/YEAR-IN-REVIEW-PLAN.md, section 5).
enum YearReviewGate {
    /// Where the last answer of the server switch is kept (UserDefaults), so it works offline. A missing flag means off.
    static let flagKey = "yearReviewOn"
    static let flagName = "year_review"

    /// The moment the season is worked out for. A debug build can force one, with the switch on:
    /// `SIMCTL_CHILD_WINGSPOT_YEAR_REVIEW=2026-12-15`. TestFlight and App Store builds are not debug builds.
    private static var forced: Date? {
        #if DEBUG
        if let text = ProcessInfo.processInfo.environment["WINGSPOT_YEAR_REVIEW"] {
            return try? Date(text + "T12:00:00Z", strategy: .iso8601)
        }
        #endif
        return nil
    }

    static var now: Date { forced ?? Date() }

    static func year(flagOn: Bool) -> Int? {
        guard flagOn || forced != nil else { return nil }
        return YearReview.season(now: now, timeZone: .current)
    }

    /// In December the year is not over yet.
    static func isSoFar(_ year: Int) -> Bool {
        Calendar(identifier: .gregorian).component(.year, from: now) == year
    }
}

/// What the button on the last card or the friendly page asks the Profile to do after the review closed.
enum YearReviewNext { case checkIn, importFiles }

/// The button on the Profile that opens the review.
struct YearReviewButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            // Not a Label: in a form its icon takes the tint, which is the button's own colour.
            HStack(spacing: 4) {
                Image(systemName: "sparkles").accessibilityHidden(true)
                Text("Your year in review")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(PillButtonStyle())
    }
}

private struct Loaded {
    var review: YearReview
    var typeName: String?
    var badges: [BadgeProgress] = []
    var level: Int?
}

/// The full-screen cards, or one friendly page when the year has too few check-ins.
struct YearReviewView: View {
    let year: Int
    let checkIns: [LocalCheckIn]
    let userID: UUID?
    let progress: UserProgress?
    /// Who may be named on the share picture; nil signed out.
    let myName: String?
    let next: (YearReviewNext) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ReferenceDataStore.self) private var referenceData
    @AppStorage(DistanceUnit.storageKey) private var unit = DistanceUnit.kilometres
    @AppStorage(KmlSwitches.importKey) private var kmlImportOn = true
    @State private var loaded: Loaded?
    @State private var page = 0
    @State private var isSharing = false

    private static let orange = Color(red: 1.0, green: 0.42, blue: 0.10)

    private enum CardKind: Hashable { case year, flights, airports, aircraft, badges, summary }

    private var yearText: String { String(year) }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            LinearGradient(
                colors: [Color(red: 0.04, green: 0.09, blue: 0.20), Color(red: 0.08, green: 0.14, blue: 0.30)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            if let loaded {
                if loaded.review.tooThin { friendlyPage } else { pages(loaded) }
            } else {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.title3.bold()).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
            .padding(.trailing, 8)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $isSharing) {
            if let loaded { YearSharePreview(model: shareModel(loaded), myName: myName) }
        }
        .task(id: referenceData.database?.dataVersion) { await load() }
    }

    // MARK: - Data

    private func load() async {
        let database = referenceData.database
        let ids = Set(checkIns.flatMap { [$0.airportID, $0.originID, $0.destinationID].compactMap { $0 } })
        var places = [Int: YearReview.Place]()
        if let database {
            let countries = (try? await database.countryCodes(airportIDs: ids)) ?? [:]
            for id in ids {
                if let airport = try? await database.airport(id: id) {
                    places[id] = YearReview.Place(coordinate: airport.coordinate, country: countries[id])
                }
            }
        }
        let flights = checkIns.filter { $0.kind == "flown" }.map(\.id)
        let routes = await Task.detached {
            var routes = [UUID: Double]()
            for id in flights {
                if let track = FlightTrackFiles.standard.load(id: id), track.count >= 2 { routes[id] = FlightTrack.lengthKm(track) }
            }
            return routes
        }.value
        // The calculation reads SwiftData objects, so it stays on the main actor.
        // shortcut: fine for thousands of entries (10,000 take under a second); copy them to plain values if that gets slow.
        let review = YearReview(
            checkIns, userID: userID, year: year, timeZone: .current, airport: { places[$0] }, routeKm: routes,
            badges: (progress?.badges ?? []).map { YearReview.Badge(id: $0.id, level: $0.level, unlockedAt: $0.unlockedAt) }
        )
        var typeName: String?
        if let code = review.topType?.name {
            typeName = (try? await database?.aircraftType(icao: code))?.name ?? checkIns.first { $0.typeICAO == code && $0.typeName != nil }?.typeName
        }
        let badges = (review.badges ?? []).compactMap { id in progress?.badges.first { $0.id == id } }
        loaded = Loaded(review: review, typeName: typeName, badges: badges, level: progress?.level)
    }

    // MARK: - Pages

    private var friendlyPage: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "sparkles").font(.system(size: 56)).foregroundStyle(Self.orange).accessibilityHidden(true)
                Text("Your \(yearText) is just getting started").font(.title.bold()).multilineTextAlignment(.center)
                Text("Your year in review needs at least \(YearReview.minimumCheckIns) check-ins from \(yearText).")
                    .multilineTextAlignment(.center).opacity(0.8)
                Button { choose(.checkIn) } label: { Text("Check in").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                if kmlImportOn {
                    Button { choose(.importFiles) } label: { Text("Import KML files").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .padding(24)
            .padding(.top, 80)
        }
    }

    private func choose(_ action: YearReviewNext) {
        next(action)
        dismiss()
    }

    private func cards(_ review: YearReview) -> [CardKind] {
        var cards: [CardKind] = [.year]
        if review.flights != nil { cards.append(.flights) }
        if review.airports != nil { cards.append(.airports) }
        if review.aircraft != nil || review.types != nil { cards.append(.aircraft) }
        if review.newBadges != nil { cards.append(.badges) }
        cards.append(.summary)
        return cards
    }

    private func pages(_ loaded: Loaded) -> some View {
        let cards = cards(loaded.review)
        return GeometryReader { screen in
            TabView(selection: $page) {
                ForEach(Array(cards.enumerated()), id: \.element) { index, kind in
                    ScrollView {
                        VStack(spacing: 24) {
                            VStack(alignment: .leading, spacing: 16) {
                                card(kind, loaded)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            // One element for VoiceOver: the card reads as its title and then its lines.
                            .accessibilityElement(children: .combine)
                            .accessibilityValue(Text("Card \(index + 1) of \(cards.count)"))
                            if kind == .summary {
                                Button { isSharing = true } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "square.and.arrow.up").accessibilityHidden(true)
                                        Text("Share")
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.large)
                            }
                        }
                        .padding(32)
                        .frame(minHeight: screen.size.height - 60, alignment: .center)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    // A tap on the right half moves on, on the left half back, like a story.
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        let step = location.x < screen.size.width / 2 ? -1 : 1
                        withAnimation { page = min(max(page + step, 0), cards.count - 1) }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
        }
        .padding(.top, 44)
    }

    /// The numbers and favourites of the summary card.
    private func shareModel(_ loaded: Loaded) -> YearShareModel {
        let review = loaded.review
        var numbers = [YearShareModel.Row(label: String(localized: "Check-ins"), value: review.checkIns.formatted())]
        if let value = review.flights { numbers.append(.init(label: String(localized: "Flights"), value: value.formatted())) }
        if let km = review.flightKm { numbers.append(.init(label: String(localized: "Distance"), value: unit.format(km: km))) }
        if let value = review.airports { numbers.append(.init(label: String(localized: "Airports"), value: value.formatted())) }
        if let countries = review.countries { numbers.append(.init(label: String(localized: "Countries"), value: countries.count.formatted())) }
        if let value = review.aircraft { numbers.append(.init(label: String(localized: "Aircraft"), value: value.formatted())) }
        var favourites = [YearShareModel.Row]()
        if let top = review.topType { favourites.append(.init(label: String(localized: "Favourite type"), value: loaded.typeName ?? top.name)) }
        if let top = review.topAirport { favourites.append(.init(label: String(localized: "Most visited airport"), value: top.name)) }
        return YearShareModel(year: yearText, numbers: numbers, favourites: favourites)
    }

    // MARK: - Cards

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.headline).textCase(.uppercase).foregroundStyle(Self.orange)
    }

    @ViewBuilder private func big(_ value: String, _ caption: LocalizedStringKey) -> some View {
        Text(verbatim: value).font(.system(size: 64, weight: .heavy, design: .rounded)).minimumScaleFactor(0.5).lineLimit(1)
        Text(caption).font(.title2).padding(.bottom, 8)
    }

    private func line(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.title3)
    }

    @ViewBuilder private func card(_ kind: CardKind, _ loaded: Loaded) -> some View {
        let review = loaded.review
        switch kind {
        case .year:
            label("Your \(yearText)")
            if YearReviewGate.isSoFar(year) { Text("so far").opacity(0.7) }
            big(review.checkIns.formatted(), "check-ins")
            if let value = review.sightings { line("Spotted: \(value)") }
            if let value = review.flights { line("Flights: \(value)") }
            if let value = review.visits { line("Airport visits: \(value)") }
            if let value = review.daysOut { line("Days out: \(value)") }
            if let month = review.busiestMonth { line("Busiest month: \(monthName(month))") }
        case .flights:
            label("Your flights")
            if let km = review.flightKm {
                big(unit.format(km: km), "flown in \(yearText)")
                if let value = review.flights { line("Flights: \(value)") }
            } else {
                big((review.flights ?? 0).formatted(), "flights")
            }
            if let percent = review.earthPercent {
                if percent >= 100 {
                    line("\((Double(percent) / 100).formatted(.number.precision(.fractionLength(1)))) times around the Earth")
                } else {
                    line("\(percent)% of the way around the Earth")
                }
            }
            if let leg = review.longest, let km = leg.km { line("Longest: \("\(leg.from) → \(leg.to) · \(unit.format(km: km))")") }
            if let leg = review.topRoute, let count = leg.count { line("Most flown: \("\(leg.from) ↔ \(leg.to) · \(count)×")") }
            if let km = review.flownKm, let routes = review.flownRoutes, let flights = review.flights {
                line("Real distance flown: \(unit.format(km: km)) (from \(routes) of \(flights) flights)")
            }
        case .airports:
            label("Your airports")
            big((review.airports ?? 0).formatted(), "airports")
            if let countries = review.countries {
                line("Countries: \(countries.count)")
                Text(verbatim: flags(countries)).font(.largeTitle).accessibilityLabel(Text(verbatim: countryNames(countries)))
            }
            if let top = review.topAirport { line("Most visited: \("\(top.name) · \(top.count)×")") }
            if let value = review.newAirports { line("New airports: \(value)") }
        case .aircraft:
            label("Your aircraft")
            if let value = review.aircraft {
                big(value.formatted(), "different aircraft")
                if let types = review.types { line("Different types: \(types)") }
            } else {
                big((review.types ?? 0).formatted(), "aircraft types")
            }
            if let value = review.newAircraft { line("New to you: \(value)") }
            if let top = review.topAircraft { line("Seen most often: \("\(top.name) · \(top.count)×")") }
            if let top = review.topType { line("Favourite type: \(loaded.typeName ?? top.name)") }
        case .badges:
            label("Your badges")
            big((review.newBadges ?? 0).formatted(), "new or levelled up")
            ForEach(loaded.badges) { badge in
                HStack(spacing: 12) {
                    BadgeIcon(badge: badge, size: 36)
                    Text(verbatim: localized(badge.name)).font(.title3)
                }
            }
            if let level = loaded.level { line("Level \(level) · \(String(localized: Rank(level: level).title))") }
        case .summary:
            label("Your \(yearText)")
            line("Check-ins: \(review.checkIns)")
            if let value = review.flights { line("Flights: \(value)") }
            if let km = review.flightKm { line("Distance: \(unit.format(km: km))") }
            if let value = review.airports { line("Airports: \(value)") }
            if let countries = review.countries { line("Countries: \(countries.count)") }
            if let value = review.aircraft { line("Aircraft: \(value)") }
            if let top = review.topType { line("Favourite type: \(loaded.typeName ?? top.name)") }
            if let top = review.topAirport { line("Most visited: \(top.name)") }
            Text("From the check-ins on this iPhone.").font(.footnote).opacity(0.7).padding(.top, 8)
            Text(kmlImportOn ? "Missing flights? Import KML files or add earlier check-ins." : "Missing flights? Add earlier check-ins.")
                .font(.footnote).opacity(0.7)
        }
    }

    private func monthName(_ month: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        let names = calendar.standaloneMonthSymbols
        return names.indices.contains(month - 1) ? names[month - 1] : String(month)
    }

    /// Up to 12 flags, then "+3" for the rest.
    private func flags(_ codes: [String]) -> String {
        let shown = codes.prefix(12).map { code in
            String(String.UnicodeScalarView(code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }))
        }
        return shown.joined(separator: " ") + (codes.count > 12 ? " +\(codes.count - 12)" : "")
    }

    private func countryNames(_ codes: [String]) -> String {
        codes.map { Locale.current.localizedString(forRegionCode: $0) ?? $0 }.joined(separator: ", ")
    }
}
