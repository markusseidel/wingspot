/// What saving a sighting or an airport visit does to the running spotting session (#493). Same rule on Android.
public enum SpotSessionPlan: Equatable, Sendable {
    /// The sighting joins the running session.
    case join
    /// No session before, none after.
    case none
    /// The running session ends, because this is at another airport; nothing new starts.
    case endOnly
    /// A session starts with this sighting.
    case start
    /// The running session ends (other airport) and a new one starts.
    case endAndStart

    public var endsCurrent: Bool { self == .endOnly || self == .endAndStart }
    public var startsNew: Bool { self == .start || self == .endAndStart }

    /// - Parameters:
    ///   - sessionAirportID: the airport of the running session, nil when none runs.
    ///   - airportID: the airport of the sighting, nil when none was chosen (it then belongs to the session).
    ///   - spotID: the chosen spotting location.
    ///   - startSession: the switch "Start a spotting session here".
    public static func decide(sessionAirportID: Int?, airportID: Int?, spotID: Int?, startSession: Bool) -> SpotSessionPlan {
        let wantsStart = airportID != nil && spotID != nil && startSession
        if let session = sessionAirportID {
            if airportID == nil || airportID == session { return .join }
            return wantsStart ? .endAndStart : .endOnly
        }
        return wantsStart ? .start : .none
    }
}
