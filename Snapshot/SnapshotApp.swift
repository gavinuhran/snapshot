import SwiftUI

@main
struct SnapshotApp: App {

    @StateObject private var environment = AppEnvironment.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(environment)
                .environmentObject(environment.auth)
                .environmentObject(environment.media)
                .environmentObject(environment.uploads)
                .preferredColorScheme(.dark)
                .onAppear { environment.applicationDidLaunch() }
        }
    }
}
