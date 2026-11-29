import SwiftUI

@main
struct CaffApp: App {
    @StateObject private var sessions = WakeSessions()

    var body: some Scene {
        MenuBarExtra {
            ContentView(sessions: sessions)
        } label: {
            Image(systemName: sessions.status.symbol)
                .accessibilityLabel("Caff · \(sessions.status.title)")
        }
        .menuBarExtraStyle(.window)
    }
}
