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

    var body: some View {
        if Self.isAvailable {
            Button { start() } label: {
                Text("Sign in with Google").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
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
