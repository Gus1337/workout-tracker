#if DEBUG
import ImageIO
import UIKit
import UniformTypeIdentifiers
import WorkoutCore

/// Made-up data and a server that accepts everything. Used by previews and the -demo launch argument.
actor DemoBackend: Backend {
    private var data = DemoBackend.sample()

    func send(_ op: Op) async throws(BackendError) { data.apply(op) }

    func pull() async throws(BackendError) -> Snapshot { data }

    /// Stands in for the real pictures: a bar moving up and down.
    static let picture: MediaStore.Download = { path async throws(BackendError) in
        let still = path.hasPrefix("still")
        let data = NSMutableData()
        let output = CGImageDestinationCreateWithData(data, (still ? UTType.jpeg : .gif).identifier as CFString, still ? 1 : 12, nil)!
        for i in 0..<(still ? 1 : 12) {
            let context = CGContext(data: nil, width: 180, height: 180, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill([CGRect(x: 0, y: 0, width: 180, height: 180)])
            context.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.6, alpha: 1))
            let y = 40 + 15 * Double(min(i, 12 - i))
            context.fill([CGRect(x: 30, y: y + 12, width: 120, height: 6), CGRect(x: 30, y: y, width: 12, height: 30), CGRect(x: 138, y: y, width: 12, height: 30)])
            CGImageDestinationAddImage(output, context.makeImage()!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        CGImageDestinationFinalize(output)
        return data as Data
    }

    private static func sample() -> Snapshot {
        var s = Snapshot()
        let names = [("Bench press", "Chest"), ("Chest-supported row", "Back"), ("Lateral raise", "Shoulders"), ("Squat", "Quads"), ("Leg curl", "Hamstrings")]
        let entries = ["Bench press": "0025", "Lateral raise": "0178", "Squat": "0043", "Leg curl": "0599"]
        let long = ["Leg curl": "Seated Pin-Loaded Machine Hamstring Curl"] // to see names wrap
        s.exercises = names.map { Exercise(id: $0.0, name: long[$0.0] ?? $0.0, variant: $0.0 == "Lateral raise" ? "Cable" : "", primaryMuscle: $0.1, catalogueId: entries[$0.0]) }
        s.gyms = [Gym(id: "g1", name: "City Gym"), Gym(id: "g2", name: "Harbour")]
        for i in s.exercises.indices where s.exercises[i].name != "Squat" { s.exercises[i].gymId = "g1" } // a barbell is the same everywhere
        // Not in a routine: a second version of one lift, one without an entry, and an archived one.
        let others = [
            Exercise(id: "Leg curl 2", name: "Leg curl", variant: "Matrix", gymId: "g2", primaryMuscle: "Hamstrings", catalogueId: "0599"),
            Exercise(id: "Pec deck", name: "Pec Deck", gymId: "g2", primaryMuscle: "Chest"),
            Exercise(id: "Old press", name: "Machine shoulder press", gymId: "g1", archived: true, primaryMuscle: "Shoulders"),
        ]
        s.routines = ["Upper A", "Lower A", "Upper B", "Lower B"].enumerated().map { Routine(id: "r\($0)", name: $1, position: $0 + 1) }
        for routine in s.routines {
            let exercises = routine.name.hasPrefix("Upper") ? s.exercises.prefix(3) : s.exercises.suffix(2)
            s.routineExercises += exercises.enumerated().map { RoutineExercise(routineId: routine.id, exerciseId: $1.id, position: $0 + 1) }
        }
        // Both ways of scheduling are set up, so either can be tried.
        s.schedule = zip([1, 2, 4, 5], s.routines).map { ScheduleEntry(kind: .week, position: $0, routineId: $1.id) }
        s.schedule += ["r0", "r1", nil, "r2", "r3"].enumerated().map { ScheduleEntry(kind: .rotation, position: $0 + 1, routineId: $1) }

        // Fifteen weeks up to yesterday, with a two-week break and one missed day this week.
        let calendar = Calendar.trainingWeek
        let monday = calendar.dateInterval(of: .weekOfYear, for: .now)!.start
        let yesterday = calendar.startOfDay(for: .now)
        for week in 0..<15 where week != 6 && week != 7 {
            for (i, weekday) in [0, 1, 3, 4].enumerated() where !(week == 14 && i == 1) {
                let start = calendar.date(byAdding: DateComponents(day: (week - 14) * 7 + weekday, hour: 17), to: monday)!
                guard start < yesterday else { continue }
                let id = "s\(week)-\(i)"
                s.sessions.append(Session(id: id, routineId: "r\(i)", gymId: "g1", startedAt: Timestamp.string(start), finishedAt: Timestamp.string(start + 3600)))
                for item in s.routineExercises where item.routineId == "r\(i)" && item.exerciseId != "Lateral raise" {
                    s.sessionExercises.append(SessionExercise(sessionId: id, exerciseId: item.exerciseId, position: item.position, targetSets: 3, repMin: 5, repMax: 10))
                    s.setLogs += (1...3).map {
                        SetLog(id: "\(id)-\(item.exerciseId)-\($0)", sessionId: id, exerciseId: item.exerciseId, setNumber: $0, weightKg: 60 + 2.5 * Double(week / 2), reps: 11 - $0, loggedAt: Timestamp.string(start))
                    }
                }
            }
        }
        let freestyle = calendar.date(byAdding: DateComponents(day: -5, hour: 10), to: monday)!
        s.sessions.append(Session(id: "f", startedAt: Timestamp.string(freestyle), finishedAt: Timestamp.string(freestyle + 1800)))
        s.setLogs.append(SetLog(id: "f", sessionId: "f", exerciseId: "Bench press", setNumber: 1, weightKg: 57.5, reps: 9))
        s.exercises += others // last: the routines take theirs from the list above
        s.settings = Settings(scheduleMode: ProcessInfo.processInfo.arguments.contains("-rotation") ? .rotation : .week, rotationSince: Timestamp.string(calendar.date(byAdding: .day, value: -14, to: monday)!))
        return s
    }
}

/// Made-up weights: a slow cut over fifteen months, from a scale, with today's logged in the app.
final class DemoWeights: WeightSource {
    private var all = DemoWeights.sample()
    private var listener: AsyncThrowingStream<[WeightReading], any Error>.Continuation?

    let isAvailable = true
    func isConnected() async throws -> Bool { true }
    func connect() async throws {}

    func readings() -> AsyncThrowingStream<[WeightReading], any Error> {
        let (stream, listener) = AsyncThrowingStream.makeStream(of: [WeightReading].self, throwing: (any Error).self)
        self.listener = listener
        listener.yield(all)
        return stream
    }

    func save(kg: Double, date: Date) async throws {
        all.append(WeightReading(date: date, kg: kg, source: "Workout", isOwn: true))
        listener?.yield(all)
    }

    func delete(_ reading: WeightReading) async throws {
        all.removeAll { $0.id == reading.id }
        listener?.yield(all)
    }

    private static func sample() -> [WeightReading] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        return (0..<450).filter { $0 == 0 || $0 % 5 != 2 }.map { ago in
            let x = Double(ago)
            let kg = 78.2 + x * 0.018 + 0.5 * sin(x / 11) + 0.45 * sin(x * 2.4) + 0.3 * sin(x * 5.1)
            // Today's at midnight, so it is never in the future.
            let date = calendar.date(byAdding: DateComponents(day: -ago, minute: ago == 0 ? 0 : 7 * 60 + ago % 40), to: today)!
            return WeightReading(date: date, kg: (kg * 10).rounded() / 10, source: ago == 0 ? "Workout" : "Smart Scale", isOwn: ago == 0)
        }
    }
}
#endif
