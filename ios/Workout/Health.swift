import Foundation
import HealthKit
import Observation
import WorkoutCore

/// Where weights are kept. The app uses Apple Health; demos use made-up data.
protocol WeightSource {
    var isAvailable: Bool { get }
    /// Whether the user has answered the permission question. Not what they answered.
    func isConnected() async throws -> Bool
    func connect() async throws
    /// All readings, now and again after every change.
    func readings() -> AsyncThrowingStream<[WeightReading], any Error>
    func save(kg: Double, date: Date) async throws
    func delete(_ reading: WeightReading) async throws
}

/// Body weight as the screens see it. Apple Health is on the phone, so unlike the rest of the data
/// this needs no outbox and no server.
@Observable
final class WeightLog {
    enum Status { case checking, unavailable, notConnected, connected }

    private(set) var status = Status.checking
    private(set) var history = WeightHistory()
    /// Why the readings couldn't be loaded.
    private(set) var problem: String?
    /// Goes up when `follow` has to start again.
    private(set) var attempt = 0
    @ObservationIgnored private let source: any WeightSource

    init(source: any WeightSource) {
        self.source = source
        if !source.isAvailable { status = .unavailable }
    }

    /// Keeps the history up to date until cancelled. Runs while the app is in front: Apple Health
    /// can't be read while the phone is locked.
    func follow() async {
        guard status != .unavailable else { return }
        do {
            guard try await source.isConnected() else {
                status = .notConnected
                return
            }
            for try await readings in source.readings() {
                history = WeightHistory(readings)
                status = .connected
                problem = nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            status = .connected
            problem = error.localizedDescription
        }
    }

    /// Shows Apple's permission screen, once. After that it does nothing.
    func connect() async throws {
        try await source.connect()
        attempt += 1
    }

    func save(kg: Double, date: Date) async throws { try await source.save(kg: kg, date: date) }

    func delete(_ reading: WeightReading) async throws { try await source.delete(reading) }
}

struct AppleHealth: WeightSource {
    /// Where to change what the app may read and write.
    static let permissionPath = "Settings → Apps → Health → Data Access & Devices → Workout"

    private let store = HKHealthStore()
    private let type = HKQuantityType(.bodyMass)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func isConnected() async throws -> Bool {
        try await store.statusForAuthorizationRequest(toShare: [type], read: [type]) == .unnecessary
    }

    func connect() async throws { try await store.requestAuthorization(toShare: [type], read: [type]) }

    func readings() -> AsyncThrowingStream<[WeightReading], any Error> {
        let query = HKAnchoredObjectQueryDescriptor(predicates: [.quantitySample(type: type)], anchor: nil)
        return AsyncThrowingStream { continuation in
            let task = Task {
                // The first result has everything, later ones only what changed.
                var all: [UUID: WeightReading] = [:]
                do {
                    for try await change in query.results(for: store) {
                        for sample in change.addedSamples { all[sample.uuid] = WeightReading(sample) }
                        for deleted in change.deletedObjects { all[deleted.uuid] = nil }
                        continuation.yield(Array(all.values))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func save(kg: Double, date: Date) async throws {
        // Unlike reading, whether writing is allowed can be checked.
        guard store.authorizationStatus(for: type) != .sharingDenied else {
            throw HealthProblem("Workout isn't allowed to add weights to Apple Health. Allow it under \(Self.permissionPath).")
        }
        let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg)
        try await store.save(HKQuantitySample(type: type, quantity: quantity, start: date, end: date, metadata: [HKMetadataKeyWasUserEntered: true]))
    }

    func delete(_ reading: WeightReading) async throws {
        try await store.deleteObjects(of: type, predicate: HKQuery.predicateForObject(with: reading.id))
    }
}

extension WeightReading {
    fileprivate init(_ sample: HKQuantitySample) {
        let source = sample.sourceRevision.source
        self.init(
            id: sample.uuid, date: sample.startDate, kg: sample.quantity.doubleValue(for: .gramUnit(with: .kilo)),
            source: source.name, isOwn: source == .default())
    }
}

private struct HealthProblem: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
