import Foundation

public struct GeoCoordinate: Hashable, Sendable, Codable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Great-circle math for flown distances and route badges (Equator Crosser, Dateline).
///
/// Shared with the Android app and checked against `contracts/test-vectors/distances.json`.
public enum GreatCircle {
    /// Mean Earth radius (IUGG).
    public static let earthRadiusKm = 6371.0088

    /// Haversine distance in kilometers.
    public static func distanceKm(from a: GeoCoordinate, to b: GeoCoordinate) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadiusKm * asin(min(1, sqrt(h)))
    }

    /// Positions along the great circle from `a` to `b`, both ends included, at most `stepKm` apart. The number of
    /// steps is even, so the middle one is the midpoint.
    public static func points(from a: GeoCoordinate, to b: GeoCoordinate, stepKm: Double) -> [GeoCoordinate] {
        let angle = distanceKm(from: a, to: b) / earthRadiusKm
        guard angle > 0, sin(angle) > 1e-9 else { return [a, b] }
        let steps = 2 * max(1, Int((angle * earthRadiusKm / stepKm / 2).rounded(.up)))
        func vector(_ p: GeoCoordinate) -> (x: Double, y: Double, z: Double) {
            let lat = p.latitude * .pi / 180, lon = p.longitude * .pi / 180
            return (cos(lat) * cos(lon), cos(lat) * sin(lon), sin(lat))
        }
        let u = vector(a), v = vector(b)
        return (0...steps).map { step in
            let t = Double(step) / Double(steps)
            let s = sin((1 - t) * angle) / sin(angle), e = sin(t * angle) / sin(angle)
            let x = s * u.x + e * v.x, y = s * u.y + e * v.y, z = s * u.z + e * v.z
            return GeoCoordinate(latitude: atan2(z, hypot(x, y)) * 180 / .pi, longitude: atan2(y, x) * 180 / .pi)
        }
    }

    /// How far a position is from a line through several positions, to about `stepKm / 2`. For tapping a line on a map.
    public static func distanceKm(from point: GeoCoordinate, toLine line: [GeoCoordinate], stepKm: Double) -> Double {
        var nearest = Double.infinity
        for (a, b) in zip(line, line.dropFirst()) {
            for position in points(from: a, to: b, stepKm: stepKm) { nearest = min(nearest, distanceKm(from: point, to: position)) }
        }
        return nearest
    }

    /// Whether the route connects the northern and southern hemisphere.
    public static func crossesEquator(from a: GeoCoordinate, to b: GeoCoordinate) -> Bool {
        (a.latitude < 0) != (b.latitude < 0)
    }

    /// Whether the shorter way between the two longitudes passes the 180° meridian.
    public static func crossesAntimeridian(from a: GeoCoordinate, to b: GeoCoordinate) -> Bool {
        abs(b.longitude - a.longitude) > 180
    }
}
