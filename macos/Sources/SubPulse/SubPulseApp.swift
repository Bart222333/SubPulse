import SwiftUI

@main
struct SubPulseApp: App {
    @ObservedObject private var store = SubscriptionStore.shared

    var body: some Scene {
        MenuBarExtra {
            ContentView(store: store)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "waveform.path.ecg")
                if !store.menuBarTitle.isEmpty {
                    Text(store.menuBarTitle)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}
