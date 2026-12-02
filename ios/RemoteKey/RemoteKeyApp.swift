import SwiftUI

@main
struct RemoteKeyApp: App {
    @StateObject private var transport = TransportManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(transport)
                // Keep the socket alive: iOS suspends background sockets,
                // so the app must stay foreground while in use.
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }
}
