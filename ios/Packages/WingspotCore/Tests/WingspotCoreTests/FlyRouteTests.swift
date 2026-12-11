import Foundation
import Testing
@testable import WingspotCore

private struct Vectors: Decodable {
    struct Frame: Decodable {
        let progress: Double
        let lat: Double
        let lon: Double
        let heading: Double
        let distanceKm: Double
        let pitch: Double
        let flown: Int
    }
    struct Case: Decodable {
        let name: String
        let points: [[Double]]
        let km: Int
        let duration: Double
        let frames: [Frame]
    }
    let cases: [Case]
}

@Test func flyRouteMatchesTheSharedVectors() {
    let vectors: Vectors = TestVectors.load("fly-route")
    #expect(vectors.cases.count >= 5)
    for entry in vectors.cases {
        let route = FlyRoute(points: entry.points.map { GeoCoordinate(latitude: $0[0], longitude: $0[1]) }, km: entry.km)
        #expect(abs(route.duration - entry.duration) < 1e-6, "\(entry.name) duration")
        for expected in entry.frames {
            let frame = route.frame(progress: expected.progress)
            let label = "\(entry.name) at \(expected.progress)"
            #expect(abs(frame.position.latitude - expected.lat) < 1e-4, "\(label) latitude")
            #expect(abs(frame.position.longitude - expected.lon) < 1e-4, "\(label) longitude")
            #expect(abs(frame.heading - expected.heading) < 0.01, "\(label) heading")
            #expect(abs(frame.distanceKm - expected.distanceKm) < 0.1, "\(label) distance")
            #expect(abs(frame.pitch - expected.pitch) < 0.01, "\(label) pitch")
            #expect(frame.flown.count == expected.flown, "\(label) flown")
        }
    }
}
