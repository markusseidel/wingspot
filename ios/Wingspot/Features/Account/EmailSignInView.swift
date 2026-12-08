import Account
import SwiftUI
import UIKit

/// Requests a sign-in link. Opening the link in the email finishes sign-in, see `AccountStore.handle`.
struct EmailSignInView: View {
    @Environment(AccountStore.self) private var account
    @State private var email = ""
    @State private var sentTo: String?
    @State private var isSending = false
    @State private var error: LocalizedStringResource?
    @FocusState private var isFocused: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if let sentTo {
                linkSent(to: sentTo)
            } else {
                form
            }
        }
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var form: some View {
        Form {
            Section {
                TextField("Email address", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .focused($isFocused)
                    .onSubmit(send)
            } footer: {
                if let error {
                    Text(error).foregroundStyle(.red)
                } else {
                    Text("We'll email you a link to sign in. You don't need a password.")
                }
            }
            Section {
                Button(action: send) {
                    if isSending {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Send link")
                    }
                }
                .disabled(isSending || email.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Section {
                NavigationLink("Sign in with a password") { PasswordSignInView() }
            } footer: {
                Text("Only for the demo account used by App Review. Everyone else signs in with a link or Sign in with Apple.")
            }
            LegalLinksSection(compact: true)
        }
        .readableList()
        .onAppear { isFocused = true }
    }

    private func linkSent(to address: String) -> some View {
        ContentUnavailableView {
            Label("Check your email", systemImage: "envelope.open")
        } description: {
            Text("We sent a link to \(address). Open it on this iPhone to sign in.")
        } actions: {
            openMailButton
            Button("Use a different email") {
                sentTo = nil
            }
        }
    }

    /// Opens the mail app, so nobody has to leave the app to find the link. One installed app opens straight away; with
    /// several the person picks one. Hidden when none of the known apps is installed.
    @ViewBuilder private var openMailButton: some View {
        let apps = MailApp.installed
        if apps.count == 1, let app = apps.first {
            Button("Open mail app") { openURL(app.url) }
                .buttonStyle(.borderedProminent)
        } else if apps.count > 1 {
            Menu("Open mail app") {
                ForEach(apps) { app in
                    Button { openURL(app.url) } label: { Text(verbatim: app.name) }
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func send() {
        guard !isSending else { return }
        isSending = true
        error = nil
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let language = Locale.current.language.languageCode?.identifier
        Task {
            defer { isSending = false }
            do {
                try await account.sendSignInLink(email: address, language: language)
                sentTo = address
            } catch {
                self.error = error.accountMessage
            }
        }
    }
}

/// The mail apps the "Open mail app" button knows, each with the link that opens it. They cover most iPhones. Every
/// scheme is listed under `LSApplicationQueriesSchemes` in Info.plist, so the app may ask whether it is installed.
struct MailApp: Identifiable {
    let name: String
    let url: URL
    var id: String { name }

    static let known: [MailApp] = [
        MailApp(name: "Mail", url: URL(string: "message://")!),
        MailApp(name: "Gmail", url: URL(string: "googlegmail://")!),
        MailApp(name: "Outlook", url: URL(string: "ms-outlook://")!),
        MailApp(name: "Yahoo Mail", url: URL(string: "ymail://")!),
        MailApp(name: "Spark", url: URL(string: "readdle-spark://")!),
        MailApp(name: "Proton Mail", url: URL(string: "protonmail://")!),
    ]

    @MainActor static var installed: [MailApp] {
        known.filter { UIApplication.shared.canOpenURL($0.url) }
    }
}
