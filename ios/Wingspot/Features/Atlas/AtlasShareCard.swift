import Account
import SwiftUI
import WingspotCore

/// The picture of the Flight atlas that is shared: the shortest-way lines of the chosen year and the totals.
/// Only the great circles are drawn, never a stored route: a picture is public once it is shared, and an imported
/// track can come from a flight tracker (docs/ATLAS-AND-ANDROID-TABLETS.md, E1).
struct AtlasShareCardView: View {
    /// The airport pairs of the routes.
    let pairs: [(GeoCoordinate, GeoCoordinate)]
    let title: String
    /// Value and label, in this order: flights, distance, airports, countries.
    let totals: [(String, LocalizedStringResource)]
    let name: String
    let code: String?

    private let orange = Color(red: 1.0, green: 0.42, blue: 0.10)

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.04, green: 0.09, blue: 0.20), Color(red: 0.08, green: 0.14, blue: 0.30)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Image(systemName: "scope").font(.title2.bold()).foregroundStyle(orange)
                    Text(verbatim: "Wingspotted").font(.title3.weight(.heavy)).foregroundStyle(.white)
                    Spacer()
                    Text(verbatim: title.uppercased())
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(orange, in: Capsule())
                        .foregroundStyle(.white)
                }
                Text("Flight atlas").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(.white).padding(.top, 20)
                Canvas { context, size in draw(&context, size) }
                    .frame(height: 190)
                    .background(.white.opacity(0.06), in: .rect(cornerRadius: 12))
                    .padding(.top, 14)
                HStack(alignment: .top) {
                    ForEach(totals.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: totals[index].0).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(orange)
                                .minimumScaleFactor(0.6).lineLimit(1)
                            Text(totals[index].1).font(.caption2).foregroundStyle(.white.opacity(0.75))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 18)
                Spacer()
                Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
                HStack {
                    Text(verbatim: name).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    if let code { Text(verbatim: code).font(.subheadline.monospaced()).foregroundStyle(.white.opacity(0.75)) }
                }
                .padding(.top, 12)
            }
            .padding(28)
        }
        .frame(width: 360, height: 450)
    }

    /// Longitude and latitude straight onto the plane. The same drawing as on Android (AtlasShareCard.kt).
    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let lines = pairs.map { GreatCircle.points(from: $0.0, to: $0.1, stepKm: 150) }
        let all = lines.flatMap { $0 }
        guard let minLon = all.map(\.longitude).min(), let maxLon = all.map(\.longitude).max(),
              let minLat = all.map(\.latitude).min(), let maxLat = all.map(\.latitude).max() else { return }
        let lonSpan = max(maxLon - minLon, 20) * 1.16, latSpan = max(maxLat - minLat, 20) * 1.16
        let scale = min(size.width / lonSpan, size.height / latSpan)
        let centre = (lon: (minLon + maxLon) / 2, lat: (minLat + maxLat) / 2)
        func point(_ p: GeoCoordinate) -> CGPoint {
            CGPoint(x: size.width / 2 + (p.longitude - centre.lon) * scale, y: size.height / 2 - (p.latitude - centre.lat) * scale)
        }
        var path = Path()
        for line in lines {
            // One piece per line (a new one after a jump over the antimeridian), so the dashes run on.
            for (index, p) in line.enumerated() {
                if index == 0 || abs(p.longitude - line[index - 1].longitude) >= 180 { path.move(to: point(p)) } else { path.addLine(to: point(p)) }
            }
        }
        context.stroke(path, with: .color(orange.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [4, 3]))
        for p in Set(pairs.flatMap { [$0.0, $0.1] }) {
            let c = point(p)
            context.fill(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)), with: .color(.white))
        }
    }
}

/// A Share button for the atlas: draws the card as a picture and opens the system share sheet.
struct AtlasShareButton: View {
    let pairs: [(GeoCoordinate, GeoCoordinate)]
    let title: String
    let totals: [(String, LocalizedStringResource)]
    let name: String
    @Environment(InviteStore.self) private var invites
    @State private var image: Image?
    @State private var code: String?

    /// What changes the picture.
    private var key: [String] {
        pairs.map { "\($0.0.latitude),\($0.0.longitude)>\($0.1.latitude),\($0.1.longitude)" } + [title, name] + totals.map(\.0)
    }

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, message: Text(verbatim: message), preview: SharePreview(String(localized: "Flight atlas"), image: image)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            } else {
                Label("Share", systemImage: "square.and.arrow.up").foregroundStyle(.secondary)
            }
        }
        .task(id: key) {
            code = await invites.code()
            let renderer = ImageRenderer(content: AtlasShareCardView(pairs: pairs, title: title, totals: totals, name: name, code: code))
            renderer.scale = 3
            if let ui = renderer.uiImage { image = Image(uiImage: ui) }
        }
    }

    private var message: String {
        guard let code, let link = InviteLink.url(for: code) else { return "" }
        return String(localized: "Join me on Wingspotted! My invite code is \(code), or open \(link.absoluteString)")
    }
}
