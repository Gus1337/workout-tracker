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

    var body: some View {
        Group {
            if model.signedIn { TodayView() } else { LoginView() }
        }
        .animation(.default, value: model.signedIn)
        .onOpenURL { link in Task { await model.open(link) } }
        // Restarts whenever the app comes to the front or someone signs in; stops in the background.
        .task(id: [scenePhase == .active, model.signedIn]) {
            guard scenePhase == .active, model.signedIn else { return }
            await model.keepSynced()
        }
    }
}
