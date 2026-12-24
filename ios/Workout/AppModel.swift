import Foundation
import Observation
import WorkoutCore

/// App-wide state: the local store and whether someone is signed in.
@Observable
final class AppModel {
    let store: Store
    private(set) var signedIn: Bool
    /// Why the last sign-in link didn't work.
    private(set) var linkError: String?
    /// Shown as an alert over whatever screen is open.
    var problem: String?
    let rest = RestTimer()
    private let account: Account?

    private init(directory: URL, backend: any Backend, account: Account?) {
        do {
            store = try Store(directory: directory, backend: backend)
        } catch {
            fatalError("Can't create the data folder: \(error)")
        }
        self.account = account
        signedIn = account?.isSignedIn ?? true
        problem = store.loadError
    }

    static func launch() -> AppModel {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { return .demo() }
        #endif
        let config = Config.load()
        let account = Account(config)
        let backend = SupabaseBackend(url: config.url, key: config.key, token: { () async throws(BackendError) in try await account.token() })
        return AppModel(directory: .applicationSupportDirectory.appending(path: "Workout"), backend: backend, account: account)
    }

    #if DEBUG
    /// Sample data and no server, for previews and screenshots.
    static func demo() -> AppModel {
        AppModel(directory: .temporaryDirectory.appending(path: "Demo-\(UUID().uuidString)"), backend: DemoBackend(), account: nil)
    }
    #endif

    // MARK: Account

    func sendLink(to email: String) async throws {
        linkError = nil
        try await account?.sendLink(to: email)
    }

    func open(_ link: URL) async {
        guard !signedIn else { return }
        do {
            try await account?.signIn(from: link)
            linkError = nil
            signedIn = true
        } catch {
            linkError = "That link didn't work. Request a new one and use the latest email. (\(error.localizedDescription))"
        }
    }

    /// Clears this phone's copy first, and refuses while sets are still unsynced.
    func signOut() async throws {
        try store.clear()
        rest.stop()
        signedIn = false
        await account?.signOut()
    }

    // MARK: Writes and sync

    /// Save a change on the phone, then send it in the background. Returns false, and shows why,
    /// if it couldn't be saved.
    @discardableResult
    func perform(_ change: (Store) throws -> Void) -> Bool {
        do {
            try change(store)
        } catch {
            problem = error.localizedDescription
            return false
        }
        syncNow()
        return true
    }

    func syncNow() { Task { await store.sync() } }

    /// Sync now, then check every 15 seconds. Runs while the app is in front.
    func keepSynced() async {
        while !Task.isCancelled {
            if store.needsSync { await store.sync() }
            if store.signedOut { signedIn = false } // unsynced sets stay on the phone until the next sign-in
            try? await Task.sleep(for: .seconds(15))
        }
    }
}

struct Config: Sendable {
    let url: URL
    let key: String

    /// The values configure.sh put in the build.
    static func load() -> Config {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let host = info["SupabaseHost"] as? String, !host.isEmpty, let url = URL(string: "https://\(host)"),
              let key = info["SupabasePublishableKey"] as? String, !key.isEmpty
        else { fatalError("Supabase isn't configured. Run ios/configure.sh, then build again.") }
        return Config(url: url, key: key)
    }
}
