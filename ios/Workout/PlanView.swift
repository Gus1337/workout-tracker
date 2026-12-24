import SwiftUI
import WorkoutCore

/// The Plan tab: your routines, and the schedule that says when to do which.
struct PlanView: View {
    private enum Page { case schedule, routines }
    @State private var page = Page.schedule
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            WithData { v in
                List {
                    Picker("Show", selection: $page) {
                        Text("Schedule").tag(Page.schedule)
                        Text("Routines").tag(Page.routines)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear).listRowInsets(.init())
                    switch page {
                    case .schedule: ScheduleEditor(v: v) { page = .routines }
                    case .routines: RoutineList(v: v) { path.append(.routine(id: $0)) }
                    }
                }
                .toolbar { if page == .routines ? v.routines.count > 1 : v.scheduleMode == .rotation && !v.rotation.places.isEmpty { EditButton() } }
            }
            .navigationTitle("Plan")
            .routes()
        }
    }
}
