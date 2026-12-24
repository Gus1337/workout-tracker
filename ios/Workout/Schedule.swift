import SwiftUI
import WorkoutCore

/// Rows of the Schedule page: a routine per weekday, or a loop to go through at your own pace.
struct ScheduleEditor: View {
    @Environment(AppModel.self) private var model
    let v: DataView
    let openRoutines: () -> Void
    @State private var confirmRestart = false

    var body: some View {
        if v.routines.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("No Routines Yet", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Make a routine first, then choose when to do it.")
                } actions: {
                    Button("Go to Routines", action: openRoutines)
                }
            }
        } else {
            Section {
                Picker("Type", selection: Binding(get: { v.scheduleMode }, set: { mode in model.perform { try $0.setScheduleMode(mode) } })) {
                    Text("Fixed Week").tag(ScheduleMode.week)
                    Text("Rotation").tag(ScheduleMode.rotation)
                }
            } footer: {
                Text(v.scheduleMode == .week
                    ? "Every weekday has its own routine or is a rest day. A missed one can still be done later that week."
                    : "Go through your routines in order, on whichever days you train. The next one waits until you do it.")
            }
            switch v.scheduleMode {
            case .week: week
            case .rotation: rotation
            }
        }
    }

    // MARK: Fixed week

    private var week: some View {
        let plan = v.weekPlan
        return Section("Week") {
            ForEach(1...7, id: \.self) { n in
                Picker(selection: Binding(get: { plan[n]?.id }, set: { id in model.perform { try $0.setRoutine(id, onWeekday: n) } })) {
                    Text("Rest").tag(String?.none)
                    ForEach(v.routines) { Text($0.name).tag(Optional($0.id)) }
                } label: {
                    Text(Weekday.full(n)).fontWeight(n == v.weekday(.now) ? .semibold : .regular)
                }
                .tint(plan[n] == nil ? .secondary : .accentColor)
            }
        }
    }

    // MARK: Rotation

    @ViewBuilder private var rotation: some View {
        let rotation = v.rotation
        Section {
            ForEach(Array(rotation.places.enumerated()), id: \.element.id) { i, place in
                HStack(spacing: 12) {
                    Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 20)
                    Text(place.routine?.name ?? "Rest day").foregroundStyle(place.routine == nil ? .secondary : .primary)
                    Spacer()
                    if place.doneBy != nil {
                        Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel("Done this round")
                    } else if i == rotation.next {
                        Text("Next").font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityRemoveTraits(.isSelected) // the checkmark symbol adds it
            }
            .onMove { from, to in model.perform { try $0.moveRotation(from: from, to: to) } }
            .onDelete { offsets in
                if let i = offsets.first { model.perform { try $0.removeFromRotation(rotation.places[i].entry) } }
            }
            Menu {
                ForEach(v.routines) { routine in Button(routine.name) { model.perform { try $0.addToRotation(routine.id) } } }
                Divider()
                Button("Rest Day", systemImage: "moon.zzz") { model.perform { try $0.addToRotation(nil) } }
            } label: {
                // The whole row opens the menu, not just the text.
                Label("Add to Rotation", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
        } header: {
            Text("Rotation")
        } footer: {
            Text("After the last one it starts again. A routine can be in it more than once. A rest day is one day off after the workout before it. Swipe left to remove.")
        }
        Section {
            Stepper(value: Binding(get: { v.workoutsPerWeek }, set: { n in model.perform { try $0.setWorkoutsPerWeek(n) } }), in: 1...14) {
                LabeledContent("Workouts per week", value: "\(v.workoutsPerWeek)")
            }
        } footer: {
            Text("Your goal for the week on Today, and for sets per muscle in Stats.")
        }
        if rotation.places.contains(where: { $0.doneBy != nil }) {
            Section {
                Button("Start Over") { confirmRestart = true }
                    .confirmationDialog("Start the rotation over from the first routine?", isPresented: $confirmRestart, titleVisibility: .visible) {
                        Button("Start Over") { model.perform { try $0.restartRotation() } }
                    }
            } footer: {
                Text("Your logged workouts are kept.")
            }
        }
    }
}
