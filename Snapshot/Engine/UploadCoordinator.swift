import Foundation
import Combine

/// Drains the MediaStore's pending items into Google Photos.
///
/// Behavior:
///   - On `kick()`, scans the store for items that are `.pending` or `.failed`
///     (with attempts < maxAttempts) and uploads them serially.
///   - Updates each item's `status` as it progresses.
///   - Triggered automatically after each capture and on app foreground.
///
/// Serial uploads (rather than concurrent) keep the request pattern simple and
/// stay well below Google Photos' per-user QPS — this app captures one item at a
/// time, so parallelism wouldn't materially help.
@MainActor
final class UploadCoordinator: ObservableObject {

    @Published private(set) var isUploading = false
    @Published private(set) var pendingCount = 0

    private let store: MediaStore
    private let client: GooglePhotosClient
    private let auth: GoogleAuthService
    private var workTask: Task<Void, Never>?

    private let maxAttempts = 5

    init(store: MediaStore, client: GooglePhotosClient, auth: GoogleAuthService) {
        self.store = store
        self.client = client
        self.auth = auth
        recomputePending()
    }

    /// Begin (or coalesce into) a drain pass. Safe to call frequently.
    func kick() {
        guard auth.isSignedIn else { return }
        if let existing = workTask, !existing.isCancelled { return }
        workTask = Task { [weak self] in
            await self?.drain()
            self?.workTask = nil
        }
    }

    private func drain() async {
        isUploading = true
        defer { isUploading = false }

        while let next = nextEligibleItem() {
            await uploadOne(next)
            recomputePending()
        }
    }

    private func nextEligibleItem() -> MediaItem? {
        store.items.first { item in
            switch item.status {
            case .pending, .failed:
                return item.uploadAttempts < maxAttempts
            case .uploading, .uploaded:
                return false
            }
        }
    }

    private func uploadOne(_ item: MediaItem) async {
        var working = item
        working.status = .uploading
        working.uploadAttempts += 1
        working.lastUploadAttempt = Date()
        store.update(working)

        let url = store.fileURL(for: working)
        guard url.fileExists else {
            // File missing on disk — drop the record so it stops being retried.
            store.remove(id: working.id)
            return
        }

        EventLogger.shared.log(.uploadStart, metadata: [
            "id": working.id.uuidString,
            "kind": working.kind.rawValue,
        ])

        do {
            let result = try await client.upload(
                fileURL: url,
                mediaKind: working.kind,
                description: "Snapshot — \(working.dayKey)"
            )
            working.status = .uploaded(googleMediaItemID: result.mediaItemID)
            store.update(working)
            EventLogger.shared.log(.uploadSucceeded, metadata: [
                "id": working.id.uuidString,
                "googleId": result.mediaItemID,
            ])
        } catch {
            working.status = .failed(message: error.localizedDescription)
            store.update(working)
            EventLogger.shared.logError(.uploadFailed, error: error, metadata: [
                "id": working.id.uuidString,
                "attempt": String(working.uploadAttempts),
            ])
            // Backoff before the next item to avoid hammering on systemic failure.
            try? await Task.sleep(nanoseconds: UInt64(Self.backoffSeconds(attempt: working.uploadAttempts) * 1_000_000_000))
        }
    }

    private static func backoffSeconds(attempt: Int) -> Double {
        // 1s, 2s, 4s, 8s, capped at 16s.
        min(pow(2.0, Double(attempt - 1)), 16)
    }

    private func recomputePending() {
        pendingCount = store.items.filter { item in
            switch item.status {
            case .pending, .uploading, .failed: return true
            case .uploaded: return false
            }
        }.count
    }
}
