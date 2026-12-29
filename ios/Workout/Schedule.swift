import SwiftUI
import WorkoutCore

/// Rows of the Schedule page: a routine per weekday, or a loop to go through at your own pace.
struct ScheduleEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.editMode) private var editMode
    let v: DataView
    let open: (Route) -> Void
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
                    Button("Go to Routines", action: openRoutines).foregroundStyle(.tint)
                }
                .emptyState()
            }
        } else {
            switch v.scheduleMode {
            case .week: week
            case .rotation: rotation
            }
            Section {
                Picker("Schedule type", selection: Binding(get: { v.scheduleMode }, set: { mode in model.perform { try $0.setScheduleMode(mode) } })) {
                    Text("Fixed Week").tag(ScheduleMode.week)
                    Text("Rotation").tag(ScheduleMode.rotation)
                }
                .tint(.textSecondary)
                if v.scheduleMode == .rotation {
                    Stepper(value: Binding(get: { v.workoutsPerWeek }, set: { n in model.perform { try $0.setWorkoutsPerWeek(n) } }), in: 1...14) {
                        LabeledValue("Workouts per week", "\(v.workoutsPerWeek)")
                    }
                }
            } footer: {
                if v.scheduleMode == .rotation { Footnote("Your goal for the week on Today, and for sets per muscle in Stats.") }
            }
            if v.scheduleMode == .rotation, v.rotation.places.contains(where: { $0.doneBy != nil }) { startOver }
        }
    }

    // MARK: Fixed week

    private var week: some View {
        let plan = v.weekPlan
        return Section {
            CardTitle("Your week")
            ForEach(1...7, id: \.self) { n in
                Picker(selection: Binding(get: { plan[n]?.id }, set: { id in model.perform { try $0.setRoutine(id, onWeekday: n) } })) {
                    Text("Rest").tag(String?.none)
                    ForEach(v.routines) { Text($0.name).tag(Optional($0.id)) }
                } label: {
                    let isToday = n == v.weekday(.now)
                    Text(Weekday.full(n)).fontWeight(isToday ? .semibold : .regular).foregroundStyle(isToday ? Color.accentColor : .textPrimary)
                }
                .tint(plan[n] == nil ? .textSecondary : .accentColor)
            }
        } footer: {
            Footnote("Every weekday has its own routine or is a rest day. A missed one can still be done later that week.")
        }
    }

    // MARK: Rotation

    private var rotation: some View {
        let rotation = v.rotation
        // The first set of a workout ticks off its place, so "next" is already the one after it.
        let inProgress = v.openWorkout(at: .now)
        let canStart = inProgress == nil && editMode?.wrappedValue.isEditing != true
        return Section {
            CardTitle("Your rotation")
            ForEach(Array(rotation.places.enumerated()), id: \.element.id) { i, place in
                PlaceRow(
                    place: place, detail: detail(place, isNext: i == rotation.next, inProgress: inProgress), isNext: i == rotation.next,
                    isFirst: i == 0, isLast: i == rotation.places.count - 1,
                    start: i == rotation.next && canStart ? place.routine.map { routine in { open(.start(routineId: routine.id)) } } : nil)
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
        } footer: {
            if let last = rotation.places.last(where: { $0.routine != nil })?.routine {
                Footnote("The next one waits until you train. After \(last.name) it starts again.")
            } else {
                Footnote("Add your routines in the order you want to do them.")
            }
        }
    }

    /// "Done Friday", "Next up · 6 exercises"
    private func detail(_ place: Rotation.Place, isNext: Bool, inProgress: Session?) -> String? {
        guard let routine = place.routine else { return nil }
        if let done = place.doneBy { return done.id == inProgress?.id ? "In progress" : v.date[done.id].map { "Done \($0.dayPhrase)" } ?? "Done" }
        return (isNext ? "Next up · " : "") + v.exercises(of: routine.id).count.counted("exercise")
    }

    private var startOver: some View {
        Section {
            Button("Start Rotation Over") { confirmRestart = true }
                .buttonStyle(SecondaryButtonStyle(fill: .control))
                .confirmationDialog("Start the rotation over from the first routine?", isPresented: $confirmRestart, titleVisibility: .visible) {
                    Button("Start Over") { model.perform { try $0.restartRotation() } }
                } message: {
                    Text("Your logged workouts are kept.")
                }
                .bareRow()
        }
    }
}

/// A stop on the timeline of the rotation.
private struct PlaceRow: View {
    let place: Rotation.Place
    let detail: String?
    let isNext: Bool
    let isFirst: Bool
    let isLast: Bool
    /// nil when it can't be started now.
    let start: (() -> Void)?

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                line.opacity(isFirst ? 0 : 1)
                marker.frame(width: 34, height: 34)
                line.opacity(isLast ? 0 : 1)
            }
            .accessibilityHidden(true)
            ValueRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.routine?.name ?? "Rest day")
                        .font(isNext ? .title3 : .body).fontWeight(place.routine == nil ? .regular : .semibold)
                        .foregroundStyle(place.routine == nil ? .textSecondary : .textPrimary)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(.textSecondary) }
                }
                .accessibilityElement(children: .combine)
            } value: {
                if let start {
                    Button("Start", action: start).buttonStyle(CapsuleButtonStyle())
                        .accessibilityLabel("Start \(place.routine?.name ?? "")")
                }
            }
            .padding(.vertical, 8)
        }
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20)) // so the line runs on into the next row
        .listRowSeparator(.hidden)
    }

    private var line: some View { Rectangle().fill(.track).frame(width: 2).frame(maxHeight: .infinity) }

    /// In fixed sizes: the circle doesn't grow with the text.
    @ViewBuilder private var marker: some View {
        if let number = place.number {
            if place.doneBy != nil {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.progress)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(.progressSoft, in: .circle)
            } else {
                Text("\(number)").font(.system(size: 16, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isNext ? .onAccent : .textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { if isNext { Circle().fill(.tint) } else { Circle().strokeBorder(.track, lineWidth: 2) } }
            }
        } else {
            Image(systemName: "moon.zzz").font(.system(size: 14)).foregroundStyle(.textSecondary)
        }
    }
}
