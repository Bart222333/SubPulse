import SwiftUI

@main
struct SubPulseApp: App {
    @ObservedObject private var store = SubscriptionStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .tint(AppTheme.forestGreen)
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                store.refreshIfNeeded(minIntervalSeconds: 30)
            }
        }
    }
}
