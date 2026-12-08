import Account
import SwiftUI

extension Bundle {
    /// The version of this build as the person sees it, "0.2.0 (2026112308)".
    var versionLine: String {
        let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// The build number, which the notes are compared with. 0 when it is not a number.
    var buildNumber: Int64 { Int64(object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0 }
}

/// The version of the app, and the way to "What's new". A tester needs the version when writing a bug report.
struct AboutSection: View {
    var body: some View {
        Section("About") {
            LabeledContent("Version") { Text(verbatim: Bundle.main.versionLine).textSelection(.enabled) }
            NavigationLink("What's new") { ReleaseNotesView() }
            NavigationLink("Credits and licences") { LicensesView() }
        }
    }
}

/// The data and the open-source libraries the app uses, with their licences. The full texts are in docs/THIRD-PARTY-NOTICES.md, which
/// lists the same libraries: keep the two (and the Android page) in step.
struct LicensesView: View {
    private struct Library: Identifiable {
        let name: String
        let licence: String
        let url: String
        var id: String { name }
    }

    private static let libraries: [Library] = [
        Library(name: "AppAuth-iOS", licence: "Apache 2.0", url: "https://github.com/openid/AppAuth-iOS"),
        Library(name: "app-check", licence: "Apache 2.0", url: "https://github.com/google/app-check"),
        Library(name: "GoogleSignIn-iOS", licence: "Apache 2.0", url: "https://github.com/google/GoogleSignIn-iOS"),
        Library(name: "GoogleUtilities", licence: "Apache 2.0", url: "https://github.com/google/GoogleUtilities"),
        Library(name: "GRDB.swift", licence: "MIT", url: "https://github.com/groue/GRDB.swift"),
        Library(name: "GTMAppAuth", licence: "Apache 2.0", url: "https://github.com/google/GTMAppAuth"),
        Library(name: "gtm-session-fetcher", licence: "Apache 2.0", url: "https://github.com/google/gtm-session-fetcher"),
        Library(name: "interop-ios-for-google-sdks", licence: "Apache 2.0", url: "https://github.com/google/interop-ios-for-google-sdks"),
        Library(name: "supabase-swift", licence: "MIT", url: "https://github.com/supabase/supabase-swift"),
        Library(name: "swift-asn1", licence: "Apache 2.0", url: "https://github.com/apple/swift-asn1"),
        Library(name: "swift-clocks", licence: "MIT", url: "https://github.com/pointfreeco/swift-clocks"),
        Library(name: "swift-concurrency-extras", licence: "MIT", url: "https://github.com/pointfreeco/swift-concurrency-extras"),
        Library(name: "swift-crypto", licence: "Apache 2.0", url: "https://github.com/apple/swift-crypto"),
        Library(name: "swift-http-types", licence: "Apache 2.0", url: "https://github.com/apple/swift-http-types"),
        Library(name: "swift-issue-reporting", licence: "MIT", url: "https://github.com/pointfreeco/swift-issue-reporting"),
        Library(name: "xctest-dynamic-overlay", licence: "MIT", url: "https://github.com/pointfreeco/xctest-dynamic-overlay"),
    ]

    var body: some View {
        List {
            Section("Data") {
                Link(destination: URL(string: "https://ourairports.com/data/")!) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "OurAirports").foregroundStyle(Color.primary)
                        Text("Airport data, public domain.").font(.caption).foregroundStyle(Color.secondary)
                    }
                }
            }
            Section {
                ForEach(Self.libraries) { library in
                    Link(destination: URL(string: library.url)!) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: library.name).foregroundStyle(Color.primary)
                            Text(verbatim: library.licence).font(.caption).foregroundStyle(Color.secondary)
                        }
                    }
                }
            } header: {
                Text("Open-source libraries")
            } footer: {
                Text("The full licence texts are in the open-source repository of the app, in docs/THIRD-PARTY-NOTICES.md.")
            }
        }
        .readableList()
        .navigationTitle("Credits and licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// What changed in each build, newest first, with the installed build marked. Builds newer than the installed one come first, under
/// their own heading: they show what the next update brings.
struct ReleaseNotesView: View {
    @Environment(ReleaseNotesStore.self) private var store
    @Environment(\.locale) private var locale
    private let installed = Bundle.main.buildNumber

    var body: some View {
        List {
            if store.loadFailed {
                Section {
                    Text("Couldn't load the latest notes. Showing what was loaded before.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            let newer = store.newer(than: installed)
            if !newer.isEmpty {
                Section("Newer than your version") { ForEach(newer) { row($0) } }
            }
            let older = store.installedAndOlder(than: installed)
            if !older.isEmpty {
                Section { ForEach(older) { row($0) } }
            }
            if store.notes.isEmpty && !store.isLoading {
                ContentUnavailableView("No release notes yet", systemImage: "text.document")
            }
        }
        .readableList()
        .navigationTitle("What's new")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if store.isLoading && store.notes.isEmpty { ProgressView() } }
        .task { await store.refresh() }
        .refreshable { await store.refresh() }
    }

    private func row(_ note: ReleaseNote) -> some View {
        let text = note.text(language: locale.language.languageCode?.identifier ?? "en")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(verbatim: "\(note.version) (\(note.build))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize()
                if note.isBeta { badge("Beta") }
                if note.build == installed { badge("Installed") }
                Spacer(minLength: 4)
                Text(note.releasedAt, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(verbatim: text.title).font(.headline)
            ForEach(Array(text.lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: "•")
                    Text(verbatim: line)
                }
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func badge(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption2.bold())
            .foregroundStyle(Color.accentColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.opacity(0.18)))
    }
}
