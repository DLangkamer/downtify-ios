import SwiftUI

enum Theme {
    static let accent = Color(red: 0.102, green: 0.816, blue: 0.361)   // #1ad05c, mesma cor do web app
}

@main
struct DowntifyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppState.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack {
                RootView()
                SplashView()
            }
                .background(Color.black.ignoresSafeArea())
                .environmentObject(app)
                .environmentObject(app.player)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onChange(of: scenePhase) { phase in
                    if phase == .active { app.appBecameActive() }
                }
        }
    }
}
