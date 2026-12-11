import Foundation

/// The camera of "Fly this route" in the Flight atlas (docs/ATLAS-FLY-ROUTE-PLAN.md). The Android app takes the same
/// rules from `contracts/test-vectors/fly-route.json`. The line must have points at most about 100 km apart: a shortest
/// way is first made dense with `GreatCircle.points`.
public struct FlyRoute: Sendable {
    public struct Frame: Equatable, Sendable {
        public let position: GeoCoordinate
        /// Compass degrees, 0 to 360.
        public let heading: Double
        public let distanceKm: Double
        public let pitch: Double
        /// The points behind the plane, then the plane: the part of the line already flown.
        public let flown: [GeoCoordinate]
    }

    private let points: [GeoCoordinate]
    private let cumulative: [Double]
    private let km: Int

    public init(points: [GeoCoordinate], km: Int) {
        self.points = points
        self.km = km
        var sum = 0.0
        cumulative = points.enumerated().map { index, point in
            if index > 0 { sum += GreatCircle.distanceKm(from: points[index - 1], to: point) }
            return sum
        }
    }

    /// Seconds for the whole flight.
    public var duration: Double { min(12, 6 + Double(km) / 2000) }

    private var total: Double { cumulative.last ?? 0 }

    private static func smoothstep(_ x: Double) -> Double { x * x * (3 - 2 * x) }

    private static func wrap(_ degrees: Double) -> Double {
        var value = degrees
        while value >= 180 { value -= 360 }
        while value < -180 { value += 360 }
        return value
    }

    private func position(at length: Double) -> GeoCoordinate {
        guard points.count > 1 else { return points.first ?? GeoCoordinate(latitude: 0, longitude: 0) }
        let s = min(max(length, 0), total)
        let index = (0..<(points.count - 1)).first { s <= cumulative[$0 + 1] } ?? points.count - 2
        let segment = cumulative[index + 1] - cumulative[index]
        let f = segment == 0 ? 0 : (s - cumulative[index]) / segment
        let a = points[index], b = points[index + 1]
        return GeoCoordinate(
            latitude: a.latitude + f * (b.latitude - a.latitude),
            longitude: Self.wrap(a.longitude + f * Self.wrap(b.longitude - a.longitude))
        )
    }

    private static func bearing(from a: GeoCoordinate, to b: GeoCoordinate) -> Double {
        let p1 = a.latitude * .pi / 180, p2 = b.latitude * .pi / 180
        let dl = wrap(b.longitude - a.longitude) * .pi / 180
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// `progress` is the share of the flight time, 0 to 1.
    public func frame(progress t: Double) -> Frame {
        let t = min(max(t, 0), 1)
        let s = Self.smoothstep(t) * total
        let here = position(at: s)
        let ahead = min(total, s + 0.05 * total)
        let heading: Double
        if total == 0 { heading = 0 }
        else if ahead - s > 1e-9 { heading = Self.bearing(from: here, to: position(at: ahead)) }
        else { heading = Self.bearing(from: position(at: max(0, s - 0.05 * total)), to: here) }
        // 1 at take-off and landing, 0 in cruise.
        let ends = t < 0.2 ? 1 - Self.smoothstep(t / 0.2) : t > 0.8 ? Self.smoothstep((t - 0.8) / 0.2) : 0
        let cruise = min(20_000, max(1_000, Double(km) * 2.5))
        let behind = zip(points, cumulative).filter { $0.1 < s }.map(\.0)
        return Frame(
            position: here, heading: heading, distanceKm: cruise + (300 - cruise) * ends, pitch: 35 + 30 * ends,
            flown: behind + [here]
        )
    }
}
