import Account
import SwiftUI

/// The spotting location of a sighting: a picker with the places of the sighting's airport, "None" by default. Not shown without a place at the
/// airport, or while a spotting session runs (the session has the place, `inSession`). The places come from `sightingSpots` on the form.
struct SightingSpotRow: View {
    let places: [SpotLocation]
    var inSession = false
    @Binding var choice: SpotLocation?

    var body: some View {
        if !inSession, !places.isEmpty {
            Picker("Spotting location", selection: Binding(
                get: { choice?.id },
                set: { id in choice = places.first { $0.id == id } }
            )) {
                Text("None").tag(Int?.none)
                ForEach(places) { Text(verbatim: $0.name).tag(Int?.some($0.id)) }
            }
        }
    }
}

/// Loads the places of the sighting's airport. It sits on the form, which always has content: the row draws nothing until the places are
/// there, and a view with nothing in it never runs its own task (#497).
private struct SightingSpotsLoader: ViewModifier {
    let airportID: Int?
    @Binding var places: [SpotLocation]
    @Binding var choice: SpotLocation?
    /// True once the places of the airport were read, so an edit knows whether "None" was a real choice.
    @Binding var loaded: Bool

    @Environment(AccountStore.self) private var account
    @Environment(SpotStore.self) private var spots

    private struct Key: Hashable {
        let airportID: Int?
        let userID: UUID?
    }

    func body(content: Content) -> some View {
        content.task(id: Key(airportID: airportID, userID: account.userID)) {
            guard let airportID, account.userID != nil else { places = []; loaded = false; return }
            let found = await spots.locations(at: airportID)
            places = found
            // An empty answer may be a failed request: then nothing is decided, and an edit leaves the place as it was.
            loaded = !found.isEmpty
            // A place from another airport does not fit this one.
            if loaded, let current = choice, !found.contains(where: { $0.id == current.id }) { choice = nil }
        }
    }
}

extension View {
    func sightingSpots(airportID: Int?, places: Binding<[SpotLocation]>, choice: Binding<SpotLocation?>, loaded: Binding<Bool>) -> some View {
        modifier(SightingSpotsLoader(airportID: airportID, places: places, choice: choice, loaded: loaded))
    }
}
