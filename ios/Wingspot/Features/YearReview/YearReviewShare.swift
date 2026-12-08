import Account
import SwiftUI

/// What the year's share picture says (docs/YEAR-IN-REVIEW-PLAN.md, section 8). Only the summary: no photos, dates,
/// flight numbers, seats, registrations, notes, friends or badges.
struct YearShareModel {
    struct Row: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    let year: String
    let numbers: [Row]
    let favourites: [Row]
}

/// The picture: 1080 x 1920 (360 x 640 at scale 3). The top and bottom 250 pixels stay free, story apps put buttons there.
private struct YearShareCard: View {
    let model: YearShareModel
    /// Both nil unless the switch "Show my name and invite code" is on.
    let name: String?
    let code: String?

    private let orange = Color(red: 1.0, green: 0.42, blue: 0.10)

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.04, green: 0.09, blue: 0.20), Color(red: 0.08, green: 0.14, blue: 0.30)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "scope").foregroundStyle(orange)
                    Text(verbatim: "Wingspotted").foregroundStyle(.white)
                    Spacer()
                    // The address only once the website is up.
                    if LegalLinks.pagesAreLive {
                        Text(verbatim: "wingspotted.app").font(.system(size: 15, weight: .bold)).foregroundStyle(orange)
                    }
                }
                .font(.system(size: 20, weight: .heavy))
                Text("My \(model.year)")
                    .font(.system(size: 52, weight: .heavy, design: .rounded))
                    .foregroundStyle(orange)
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                ForEach(model.numbers) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: row.label).font(.system(size: 17)).foregroundStyle(.white.opacity(0.75))
                        Spacer(minLength: 12)
                        Text(verbatim: row.value).font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.vertical, 2)
                }
                ForEach(model.favourites) { row in
                    Text(verbatim: row.label.uppercased()).font(.system(size: 12, weight: .bold)).foregroundStyle(orange).padding(.top, 14)
                    Text(verbatim: row.value)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        // One line: a second one would push into the name.
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                Spacer(minLength: 8)
                if let name { Text(verbatim: name).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1) }
                if let code { Text(verbatim: code).font(.system(size: 15, design: .monospaced)).foregroundStyle(.white.opacity(0.75)) }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 84)
        }
        .frame(width: 360, height: 640)
    }
}

/// The preview with the name switch. Its Share button opens the system share sheet; the app posts nothing by itself.
struct YearSharePreview: View {
    let model: YearShareModel
    /// Nil signed out: then there is no switch.
    let myName: String?

    /// The picture that was drawn last, with the switch position it was drawn for.
    private struct Drawn {
        let withName: Bool
        let image: Image
        let message: String
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(InviteStore.self) private var invites
    @State private var showName = false
    @State private var drawn: Drawn?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                // Never share a picture that doesn't match the switch.
                if let drawn, drawn.withName == showName {
                    drawn.image.resizable().scaledToFit().clipShape(.rect(cornerRadius: 12))
                        .accessibilityLabel(Text(verbatim: spokenPicture))
                    nameSwitch
                    ShareLink(item: drawn.image, message: Text(verbatim: drawn.message), preview: SharePreview(String(localized: "My \(model.year)"), image: drawn.image)) {
                        Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    ProgressView().frame(maxHeight: .infinity)
                    nameSwitch
                }
            }
            .controlSize(.large)
            .padding()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
            }
        }
        .task(id: showName) { await draw(withName: showName) }
    }

    @ViewBuilder private var nameSwitch: some View {
        if myName != nil { Toggle("Show my name and invite code", isOn: $showName) }
    }

    private var spokenPicture: String {
        (model.numbers + model.favourites).map { "\($0.label): \($0.value)" }.joined(separator: ", ")
    }

    private func draw(withName: Bool) async {
        let code = withName ? await invites.code() : nil
        guard !Task.isCancelled else { return }
        let renderer = ImageRenderer(content: YearShareCard(model: model, name: withName ? myName : nil, code: code))
        renderer.scale = 3
        guard let picture = renderer.uiImage else { return }
        var message = String(localized: "My \(model.year) on Wingspotted.")
        if let code, let link = InviteLink.url(for: code) {
            message += " " + String(localized: "Join me on Wingspotted! My invite code is \(code), or open \(link.absoluteString)")
        }
        drawn = Drawn(withName: withName, image: Image(uiImage: picture), message: message)
    }
}
