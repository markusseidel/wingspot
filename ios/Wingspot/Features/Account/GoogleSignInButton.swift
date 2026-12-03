import Account
import GoogleSignIn
import SwiftUI
import UIKit

/// Sign in with Google (#438): Google's account sheet gives an identity token, and the backend turns it into a session.
/// The button is hidden until the build knows the iOS client ID (`WINGSPOT_GOOGLE_IOS_CLIENT_ID` in Config/Wingspot.xcconfig),
/// the same as on Android.
struct GoogleSignInButton: View {
    @Environment(AccountStore.self) private var account
    @State private var failed = false
    @State private var isWorking = false

    static var isAvailable: Bool {
        !((Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String) ?? "").isEmpty
    }

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var textSize = PillButtonStyle.textSize

    var body: some View {
        if Self.isAvailable {
            let dark = colorScheme == .dark
            // Google's rules for a custom button (#438): the standard colour "G" from its pre-approved assets, and the fill, border
            // and text colours of its light or dark theme. The G keeps Google's proportions (20 of a 44 point button; this is 50).
            Button { start() } label: {
                HStack(spacing: 8) {
                    Image(dark ? "GoogleGDark" : "GoogleGLight")
                        .resizable()
                        .frame(width: 18, height: 18)
                    Text("Sign in with Google")
                        .font(.system(size: textSize, weight: .medium))
                }
                .foregroundStyle(dark ? Color(red: 0xE3 / 255, green: 0xE3 / 255, blue: 0xE3 / 255) : Color(red: 0x1F / 255, green: 0x1F / 255, blue: 0x1F / 255))
                .frame(maxWidth: .infinity, minHeight: PillButtonStyle.height)
                .background(dark ? Color(red: 0x13 / 255, green: 0x13 / 255, blue: 0x14 / 255) : Color.white, in: Capsule())
                .overlay(Capsule().strokeBorder(dark ? Color(red: 0x8E / 255, green: 0x91 / 255, blue: 0x8F / 255) : Color(red: 0x74 / 255, green: 0x77 / 255, blue: 0x75 / 255), lineWidth: 1))
                .opacity(isWorking ? 0.6 : 1)
            }
            .buttonStyle(.plain)
            .disabled(isWorking)
            .alert("Couldn't sign in", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Google sign-in didn't work. Please try again, or use your email.")
            }
        }
    }

    private func start() {
        isWorking = true
        Task {
            defer { isWorking = false }
            // A new nonce for each attempt. Google puts the hash of it into the token; the backend checks the raw one.
            let raw = Nonce.random()
            do {
                guard let presenting = Self.topViewController() else { throw AccountError.unknown }
                let result = try await GIDSignIn.sharedInstance.signIn(
                    withPresenting: presenting, hint: nil, additionalScopes: nil, nonce: Nonce.sha256(raw)
                )
                guard let idToken = result.user.idToken?.tokenString else { throw AccountError.unknown }
                try await account.signInWithGoogle(idToken: idToken, accessToken: result.user.accessToken.tokenString, nonce: raw)
            } catch {
                // Closing Google's sheet is not an error.
                if (error as NSError).domain == kGIDSignInErrorDomain, (error as NSError).code == GIDSignInError.canceled.rawValue { return }
                failed = true
            }
        }
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

/// The filled buttons next to the Apple and Google buttons (year in review, sign in with email): the same height, text size and
/// centring, so the four look like one set. The text size is what Apple's own button uses on this height.
struct PillButtonStyle: ButtonStyle {
    static let height: CGFloat = 50
    static let textSize: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        PillLabel(configuration: configuration)
    }

    private struct PillLabel: View {
        let configuration: Configuration
        @ScaledMetric(relativeTo: .body) private var textSize = PillButtonStyle.textSize

        var body: some View {
            configuration.label
                .font(.system(size: textSize, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: PillButtonStyle.height)
                .background(Color.accentColor, in: Capsule())
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}
