import Foundation

/// Where to look a flight or an aircraft up on Flightradar24. The link only opens the page; the app sends nothing else.
/// Shared with the Android app and checked against `contracts/test-vectors/flightradar24.json`.
public enum Flightradar24 {
    /// The page of a flight number such as `LH400`, which lists the aircraft that flew it.
    public static func flight(_ flightNumber: String) -> URL? {
        let code = flightNumber.filter { $0.isLetter || $0.isNumber }.lowercased()
        return code.isEmpty ? nil : URL(string: "https://www.flightradar24.com/data/flights/\(code)")
    }

    /// The page of a registration such as `D-AIMA`, which shows where the aircraft is. Nil if it isn't a valid registration.
    public static func aircraft(_ registration: String) -> URL? {
        Registration(registration).flatMap { URL(string: "https://www.flightradar24.com/data/aircraft/\($0.value.lowercased())") }
    }
}
