import SwiftUI

@main
struct RemoteKeyApp: App {
    @StateObject private var transport = TransportManager()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(transport)
                // v1.6.16: with the background keep-alive toggle on,
                // the app stays alive in the background (silent
                // audio), so the socket and clipboard sync keep
                // working without the app in the foreground. The idle
                // timer is still disabled while the app is open.
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
                .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }
}
