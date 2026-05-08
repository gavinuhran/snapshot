import Foundation
import Combine
import UIKit

/// Single composition root for the app's long-lived services.
///
/// Owned by `SnapshotApp` and injected into the view hierarchy as an EnvironmentObject.
/// Coordinates lifecycle events (foregrounding) so each subsystem doesn't have to
/// observe `UIApplication` notifications independently.
@MainActor
final class AppEnvironment: ObservableObject {

    static let shared = AppEnvironment()

    let auth: GoogleAuthService
    let media: MediaStore
    let uploads: UploadCoordinator
    let capture: CaptureService
    let rolloverRunner: DailyRolloverRunner

    private var cancellables = Set<AnyCancellable>()

    /// The day key the app last considered "today". Used to fire rollover when the
    /// app remains running across midnight.
    @Published private(set) var currentDayKey: String

    init() {
        let auth = GoogleAuthService()
        let media = MediaStore.shared
        let client = GooglePhotosClient(auth: auth)
        let uploads = UploadCoordinator(store: media, client: client, auth: auth)
        let capture = CaptureService()
        let runner = DailyRolloverRunner(store: media)

        self.auth = auth
        self.media = media
        self.uploads = uploads
        self.capture = capture
        self.rolloverRunner = runner
        self.currentDayKey = Date().dayKey()

        // Re-evaluate rollover and resume uploads each time the app foregrounds.
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.applicationDidBecomeActive() }
            }
            .store(in: &cancellables)

        // Whenever sign-in state flips on, resume any pending uploads.
        auth.$tokens
            .sink { [weak self] tokens in
                guard tokens != nil else { return }
                Task { @MainActor in self?.uploads.kick() }
            }
            .store(in: &cancellables)
    }

    func applicationDidLaunch() {
        rolloverRunner.run()
        capture.bootstrap()
        uploads.kick()
    }

    private func applicationDidBecomeActive() {
        let today = Date().dayKey()
        if today != currentDayKey {
            currentDayKey = today
        }
        rolloverRunner.run()
        uploads.kick()
    }
}
