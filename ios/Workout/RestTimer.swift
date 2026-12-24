import SwiftUI
import UserNotifications

/// Countdown between sets. Based on an end time, so it stays right while the phone is locked; a
/// notification then says when it is over.
@Observable
final class RestTimer {
    private(set) var interval: ClosedRange<Date>?

    private static let notificationId = "rest"

    func start(_ seconds: Int) {
        guard seconds > 0 else { return }
        set(.now, .now.addingTimeInterval(Double(seconds)))
    }

    func adjust(by seconds: Double) {
        guard let interval else { return }
        set(interval.lowerBound, max(.now, interval.upperBound.addingTimeInterval(seconds)))
    }

    func stop() {
        interval = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationId])
    }

    private func set(_ start: Date, _ end: Date) {
        interval = min(start, end)...end
        Task { await notify(at: end) }
    }

    private func notify(at end: Date) async {
        let center = UNUserNotificationCenter.current()
        // Asks the first time only. Without permission the timer still works on screen.
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        // Skipped or changed while the question was open?
        guard interval?.upperBound == end, end.timeIntervalSinceNow > 0.5 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Rest done"
        content.body = "Time for your next set."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.notificationId, content: content, trigger: trigger))
        if interval == nil { stop() } // skipped while it was being scheduled
    }
}

struct RestTimerView: View {
    @Environment(AppModel.self) private var model
    @State private var done = false

    var body: some View {
        let rest = model.rest
        if let interval = rest.interval {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(done ? "Rest done" : "Rest").font(.footnote).foregroundStyle(.secondary)
                        Group {
                            if done { Text("Go") } else { Text(timerInterval: interval, countsDown: true) }
                        }
                        .font(.title.weight(.semibold).monospacedDigit())
                    }
                    Spacer()
                    if !done {
                        Button("−15") { rest.adjust(by: -15) }.accessibilityLabel("15 seconds less")
                        Button("+15") { rest.adjust(by: 15) }.accessibilityLabel("15 seconds more")
                    }
                    Button(done ? "Close" : "Skip") { rest.stop() }
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                ProgressView(timerInterval: interval, countsDown: false, label: {}, currentValueLabel: {})
            }
            .sensoryFeedback(.success, trigger: done) { _, now in now }
            .task(id: interval.upperBound) {
                done = false
                try? await Task.sleep(for: .seconds(max(0, interval.upperBound.timeIntervalSinceNow)))
                guard !Task.isCancelled else { return }
                done = true
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { rest.stop() }
            }
        }
    }
}
