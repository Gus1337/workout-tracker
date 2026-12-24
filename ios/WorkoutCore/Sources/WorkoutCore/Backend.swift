import Foundation

/// The server, as sync sees it. The app implements this with Supabase; tests use a fake.
public protocol Backend: Sendable {
    /// Upsert or delete one row. Must be safe to repeat.
    func send(_ op: Op) async throws(BackendError)
    /// Download everything.
    func pull() async throws(BackendError) -> Snapshot
}

public enum BackendError: Error, Equatable {
    /// No connection or a temporary server problem: keep the write and try again later.
    case unavailable
    /// There is no session: the user must sign in again.
    case signedOut
    /// The server refused this data (e.g. a constraint): retrying alone won't help.
    case rejected(String)

    /// Classifies a failed request. No status means it never got a response.
    public init(status: Int?, message: String) {
        switch status {
        case nil, 0, 401, 408, 429: self = .unavailable
        case let s? where s >= 500: self = .unavailable
        default: self = .rejected(message)
        }
    }
}
