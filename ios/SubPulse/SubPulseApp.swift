import SwiftUI
import BackgroundTasks
import SubPulseCore

@main
struct SubPulseApp: App {
    @ObservedObject private var store = SubscriptionStore.shared
    @Environment(\.scenePhase) private var scenePhase

    private static let bgRefreshTaskID = "com.subpulse.ios.refresh"

    init() {
        Self.registerBackgroundRefresh()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .tint(store.themePreset.color)
                .onOpenURL { url in
                    if url.scheme == "subpulse" && url.host == "refresh" {
                        Task { await store.refreshAll() }
                    }
                }
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                store.reconcileFromWidget()
                store.refreshIfNeeded(minIntervalSeconds: 30)
            } else if newPhase == .background {
                Self.scheduleBackgroundRefresh()
            }
        }
    }

    private static func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: bgRefreshTaskID, using: nil) { task in
            guard let appRefreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            scheduleBackgroundRefresh()

            let refreshTask = Task { @MainActor in
                await SubscriptionStore.shared.refreshAll()
                appRefreshTask.setTaskCompleted(success: true)
            }

            appRefreshTask.expirationHandler = {
                refreshTask.cancel()
                appRefreshTask.setTaskCompleted(success: false)
            }
        }
    }

    private static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: bgRefreshTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
