import Foundation

/// Talks to Supabase's REST API (PostgREST) directly, so sync sees the exact HTTP status.
public struct SupabaseBackend: Backend {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    let url: URL
    let key: String
    /// A valid access token, refreshed if needed.
    let token: @Sendable () async throws(BackendError) -> String
    let transport: Transport
    /// PostgREST's default maximum rows per request.
    var pageSize = 1000

    public init(
        url: URL, key: String, token: @escaping @Sendable () async throws(BackendError) -> String,
        transport: @escaping Transport = { try await URLSession.shared.data(for: $0) }
    ) {
        self.url = url
        self.key = key
        self.token = token
        self.transport = transport
    }

    public func send(_ op: Op) async throws(BackendError) {
        switch op.kind {
        case .upsert:
            let body: Data
            do { body = try JSONEncoder().encode(op.row.payload) } catch { throw .rejected(error.localizedDescription) }
            _ = try await request("POST", op.row.table, ["on_conflict": op.row.conflictColumn], body: body)
        case .delete:
            _ = try await request("DELETE", op.row.table, ["id": "eq.\(op.row.id)"])
        }
    }

    public func pull() async throws(BackendError) -> Snapshot {
        do {
            async let exercises: [Exercise] = all("exercises")
            async let routines: [Routine] = all("routines")
            async let routineExercises: [RoutineExercise] = all("routine_exercises")
            async let schedule: [ScheduleEntry] = all("schedule_entries")
            async let sessions: [Session] = all("sessions")
            async let setLogs: [SetLog] = all("set_logs")
            async let gyms: [Gym] = all("gyms")
            async let sessionExercises: [SessionExercise] = all("session_exercises")
            async let settings: [Settings] = page("user_settings", ["select": Settings.CodingKeys.allCases.map(\.rawValue).joined(separator: ",")])
            var s = Snapshot()
            s.exercises = try await exercises
            s.routines = try await routines
            s.routineExercises = try await routineExercises
            s.schedule = try await schedule
            s.sessions = try await sessions
            s.setLogs = try await setLogs
            s.gyms = try await gyms
            s.sessionExercises = try await sessionExercises
            s.settings = try await settings.first
            return s
        } catch {
            throw error as? BackendError ?? .unavailable
        }
    }

    private func all<R: Decodable>(_ table: String) async throws -> [R] {
        var rows: [R] = []
        while true {
            let next: [R] = try await page(table, ["select": "*", "order": "id", "limit": "\(pageSize)", "offset": "\(rows.count)"])
            rows += next
            if next.count < pageSize { return rows }
        }
    }

    private func page<R: Decodable>(_ table: String, _ query: [String: String]) async throws -> [R] {
        let data = try await request("GET", table, query)
        do {
            return try JSONDecoder().decode([R].self, from: data)
        } catch {
            throw BackendError.rejected("Unexpected data in \(table): \(error)")
        }
    }

    private func request(_ method: String, _ table: String, _ query: [String: String], body: Data? = nil) async throws(BackendError) -> Data {
        var r = URLRequest(url: url.appending(path: "rest/v1/\(table)")
            .appending(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }))
        r.httpMethod = method
        r.httpBody = body
        if body != nil {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue("resolution=merge-duplicates,return=minimal", forHTTPHeaderField: "Prefer")
        }
        return try await perform(r)
    }

    /// Download an exercise picture from the private storage bucket, e.g. "still/0025.jpg".
    public func media(_ path: String) async throws(BackendError) -> Data {
        try await perform(URLRequest(url: url.appending(path: "storage/v1/object/authenticated/exercise-media/\(path)")))
    }

    private func perform(_ request: URLRequest) async throws(BackendError) -> Data {
        var r = request
        r.timeoutInterval = 15
        r.cachePolicy = .reloadIgnoringLocalCacheData
        r.setValue(key, forHTTPHeaderField: "apikey")
        r.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        let data: Data, response: URLResponse
        do { (data, response) = try await transport(r) } catch { throw .unavailable }
        let status = (response as? HTTPURLResponse)?.statusCode
        if let status, (200..<300).contains(status) { return data }
        struct Problem: Decodable { let message: String }
        let message = (try? JSONDecoder().decode(Problem.self, from: data))?.message
        throw BackendError(status: status, message: message ?? "Server error \(status ?? 0)")
    }
}
