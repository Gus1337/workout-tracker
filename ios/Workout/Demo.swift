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
        s.exercises = names.map { Exercise(id: $0.0, name: $0.0, variant: $0.0 == "Lateral raise" ? "Cable" : "", primaryMuscle: $0.1, catalogueId: entries[$0.0]) }
        s.gyms = [Gym(id: "g1", name: "City Gym"), Gym(id: "g2", name: "Home")]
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
        s.settings = Settings(scheduleMode: ProcessInfo.processInfo.arguments.contains("-rotation") ? .rotation : .week, rotationSince: Timestamp.string(calendar.date(byAdding: .day, value: -14, to: monday)!))
        return s
    }
}
#endif
