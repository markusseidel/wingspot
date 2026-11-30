import Foundation
import Testing
@testable import WingspotCore

private struct Links: Decodable {
    struct Case: Decodable { let input: String; let url: String? }
    let aircraft: [Case]
    let flight: [Case]
}

@Test func theFlightradarLinksMatchTheSharedVector() throws {
    var file = URL(filePath: #filePath)
    for _ in 0..<6 { file.deleteLastPathComponent() }
    let links = try JSONDecoder().decode(Links.self, from: Data(contentsOf: file.appending(path: "contracts/test-vectors/flightradar24.json")))
    for item in links.aircraft {
        #expect(Flightradar24.aircraft(item.input)?.absoluteString == item.url, "aircraft '\(item.input)'")
    }
    for item in links.flight {
        #expect(Flightradar24.flight(item.input)?.absoluteString == item.url, "flight '\(item.input)'")
    }
}
