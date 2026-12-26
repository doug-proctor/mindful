import SwiftUI

struct ContentView: View {
    /// The user's habits: saved on the device and synced through iCloud Drive.
    @State private var store = HabitStore.saved()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        HomeView()
            .environment(store)
            .onChange(of: scenePhase) { _, phase in
                // Stop watching the iCloud file in the background, and read it
                // again on return, as iOS expects.
                store.setActive(phase == .active)
            }
    }
}

#Preview {
    HomeView()
        .environment(HabitStore.sample())
}
