import SwiftUI
import WorkoutCore

@main
struct WorkoutApp: App {
    @State private var model = AppModel.launch()

    var body: some Scene {
        WindowGroup {
            RootView().environment(model)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Theme.key) private var theme = Theme.automatic

    var body: some View {
        @Bindable var model = model
        Group {
            if model.signedIn { MainTabs() } else { LoginView() }
        }
        .preferredColorScheme(theme.colorScheme)
        .problemAlert($model.problem)
        .animation(.default, value: model.signedIn)
        .onOpenURL { link in Task { await model.open(link) } }
        // Restarts whenever the app comes to the front or someone signs in; stops in the background.
        .task(id: [scenePhase == .active, model.signedIn]) {
            guard scenePhase == .active, model.signedIn else { return }
            await model.keepSynced()
        }
        .task(id: [scenePhase == .active, model.signedIn, model.weight.attempt] as [AnyHashable]) {
            guard scenePhase == .active, model.signedIn else { return }
            await model.weight.follow()
        }
    }
}

private struct MainTabs: View {
    private enum Page { case today, plan, exercises, stats }
    @State private var page = Page.today

    var body: some View {
        TabView(selection: $page) {
            Tab("Today", systemImage: "figure.strengthtraining.traditional", value: Page.today) { TodayView { page = .plan } }
            Tab("Plan", systemImage: "calendar", value: Page.plan) { PlanView() }
            Tab("Exercises", systemImage: "dumbbell", value: Page.exercises) { ExercisesView() }
            Tab("Stats", systemImage: "chart.line.uptrend.xyaxis", value: Page.stats) { StatsView() }
        }
    }
}
