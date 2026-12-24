import Auth
import Foundation
import WorkoutCore

/// Sign-in with an emailed link that opens the app. (Supabase's built-in email can't include a
/// code: editing its template needs a custom SMTP server.) The session is kept in the Keychain.
nonisolated struct Account: Sendable {
    /// Must be listed in Supabase under Authentication → URL Configuration → Redirect URLs.
    static let redirect = URL(string: "com.gustavhillmann.workout://auth")!

    private let auth: AuthClient

    init(_ config: Config) {
        auth = AuthClient(
            url: config.url.appending(path: "auth/v1"),
            headers: ["apikey": config.key, "Authorization": "Bearer \(config.key)"],
            flowType: .pkce, // the link only works in the app that asked for it
            localStorage: KeychainLocalStorage(),
            logger: nil
        )
    }

    var isSignedIn: Bool { auth.currentSession != nil }

    /// Only for existing accounts: create yours in the Supabase dashboard (see README.md).
    func sendLink(to email: String) async throws {
        try await auth.signInWithOTP(email: email, redirectTo: Self.redirect, shouldCreateUser: false)
    }

    /// Finishes sign-in with the URL the emailed link opened the app with.
    func signIn(from link: URL) async throws { _ = try await auth.session(from: link) }

    /// Signs out this phone only.
    func signOut() async { try? await auth.signOut(scope: .local) }

    /// A valid access token. Having no signal is not the same as being signed out.
    func token() async throws(BackendError) -> String {
        do {
            return try await auth.session.accessToken
        } catch AuthError.sessionMissing {
            throw .signedOut
        } catch AuthError.api(_, _, _, let response) where [400, 401, 403].contains(response.statusCode) {
            throw .signedOut // the refresh token was refused
        } catch {
            throw .unavailable
        }
    }
}
