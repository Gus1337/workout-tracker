import Foundation
import Testing
@testable import WorkoutCore

@Suite struct SupabaseBackendTests {
    actor Recorder {
        var requests: [URLRequest] = []
        func add(_ r: URLRequest) { requests.append(r) }
    }
    let recorder = Recorder()

    private func backend(_ respond: @escaping @Sendable (URLRequest) throws -> (Int, String)) -> SupabaseBackend {
        SupabaseBackend(url: URL(string: "https://x.supabase.co")!, key: "publishable", token: { "jwt" }) { [recorder] r in
            await recorder.add(r)
            let (status, body) = try respond(r)
            return (Data(body.utf8), HTTPURLResponse(url: r.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test func upsertsById() async throws {
        try await backend { _ in (201, "") }.send(Op(.upsert, .session(Session(id: "s"))))
        let r = try #require(await recorder.requests.first)
        #expect(r.httpMethod == "POST")
        #expect(r.url?.absoluteString == "https://x.supabase.co/rest/v1/sessions?on_conflict=id")
        #expect(r.value(forHTTPHeaderField: "Prefer") == "resolution=merge-duplicates,return=minimal")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
        #expect(r.value(forHTTPHeaderField: "apikey") == "publishable")
        #expect(String(decoding: r.httpBody ?? Data(), as: UTF8.self).contains(#""gym_id":null"#))
    }

    @Test func settingsAreMatchedByUser() async throws {
        try await backend { _ in (201, "") }.send(Op(.upsert, .settings(Settings(restSeconds: 90, scheduleMode: nil))))
        let r = try #require(await recorder.requests.first)
        #expect(r.url?.absoluteString == "https://x.supabase.co/rest/v1/user_settings?on_conflict=user_id")
        #expect(String(decoding: r.httpBody ?? Data(), as: UTF8.self) == #"{"rest_seconds":90}"#)
    }

    @Test func downloadsTheScheduleSettings() async throws {
        _ = try await backend { _ in (200, "[]") }.pull()
        let urls = await recorder.requests.compactMap { $0.url?.absoluteString }
        #expect(urls.contains { $0.contains("user_settings") && $0.contains("schedule_mode") && $0.contains("rotation_since") })
        #expect(!urls.contains { $0.contains("mesocycles") })
    }

    /// A delete without its filter would wipe the table.
    @Test func deletesOneRow() async throws {
        try await backend { _ in (204, "") }.send(Op(.delete, .gym(Gym(id: "g", name: "x"))))
        let r = try #require(await recorder.requests.first)
        #expect(r.httpMethod == "DELETE")
        #expect(r.url?.absoluteString == "https://x.supabase.co/rest/v1/gyms?id=eq.g")
    }

    @Test func downloadsEveryPage() async throws {
        var b = backend { r in
            let query = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)!.queryItems!
            guard r.url!.lastPathComponent == "gyms" else { return (200, "[]") }
            let offset = Int(query.first { $0.name == "offset" }!.value!)!
            let rows = (0..<5).dropFirst(offset).prefix(2).map { #"{"id":"\#($0)","name":"g","user_id":"u"}"# }
            return (200, "[\(rows.joined(separator: ","))]")
        }
        b.pageSize = 2
        #expect(try await b.pull().gyms.map(\.id) == ["0", "1", "2", "3", "4"])
    }

    @Test func downloadsPicturesSignedIn() async throws {
        let data = try await backend { _ in (200, "jpg") }.media("still/0025.jpg")
        #expect(data == Data("jpg".utf8))
        let r = try #require(await recorder.requests.first)
        #expect(r.url?.absoluteString == "https://x.supabase.co/storage/v1/object/authenticated/exercise-media/still/0025.jpg")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
        #expect(r.value(forHTTPHeaderField: "apikey") == "publishable")
    }

    @Test func failuresAreClassified() async throws {
        let op = Op(.delete, .gym(Gym(id: "g", name: "x")))
        await #expect(throws: BackendError.rejected("duplicate key")) { try await backend { _ in (409, #"{"code":"23505","message":"duplicate key"}"#) }.send(op) }
        await #expect(throws: BackendError.unavailable) { try await backend { _ in (401, #"{"message":"JWT expired"}"#) }.send(op) }
        await #expect(throws: BackendError.unavailable) { try await backend { _ in throw URLError(.notConnectedToInternet) }.send(op) }
        await #expect(throws: BackendError.unavailable) { try await backend { _ in (503, "") }.pull() }
    }
}
