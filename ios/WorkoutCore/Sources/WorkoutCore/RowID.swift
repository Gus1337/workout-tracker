import CryptoKit
import Foundation

/// Row ids are lowercase UUID strings, as Postgres returns them (Swift's UUID prints uppercase).
public enum RowID {
    public static func new() -> String { UUID().uuidString.lowercased() }

    // A planned session and its sets get the same id on every device, so logging the same slot
    // twice while offline merges instead of breaking a unique constraint.
    // MUST match src/lib/ids.ts; both test suites check the same example values.

    public static func plannedSession(dayId: String, week: Int) -> String { v5("session:\(dayId):\(week)") }

    public static func set(sessionId: String, exerciseId: String, setNumber: Int) -> String {
        v5("set:\(sessionId):\(exerciseId):\(setNumber)")
    }

    private static let namespace = UUID(uuidString: "6F1D3C52-8A0B-4E57-9C1E-2B7A54D0E913")!

    /// Name-based UUID (RFC 9562, version 5).
    static func v5(_ name: String) -> String {
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var b = Array(Insecure.SHA1.hash(data: data).prefix(16))
        b[6] = (b[6] & 0x0F) | 0x50
        b[8] = (b[8] & 0x3F) | 0x80
        let uuid = b.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
        return uuid.uuidString.lowercased()
    }
}
