import Foundation

/// A single captured photo or video tracked by the app.
///
/// Files live inside the app's documents directory at:
///     Documents/Media/<dayKey>/<id>.<ext>
///
/// `dayKey` is the YYYY-MM-DD calendar day (in the user's local timezone) on which
/// the item was captured. The "today's roll" view filters strictly by today's dayKey;
/// items from earlier days are purged on rollover once they have been uploaded.
struct MediaItem: Identifiable, Codable, Equatable {

    let id: UUID
    let kind: MediaKind
    let capturedAt: Date
    let dayKey: String
    /// Filename relative to the per-day directory, e.g. `"3F2A...jpg"`.
    let fileName: String
    /// Cached video duration in seconds, populated for video items.
    let durationSeconds: Double?

    var status: UploadStatus
    var uploadAttempts: Int
    var lastUploadAttempt: Date?

    init(
        id: UUID = UUID(),
        kind: MediaKind,
        capturedAt: Date,
        dayKey: String,
        fileName: String,
        durationSeconds: Double? = nil,
        status: UploadStatus = .pending,
        uploadAttempts: Int = 0,
        lastUploadAttempt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.capturedAt = capturedAt
        self.dayKey = dayKey
        self.fileName = fileName
        self.durationSeconds = durationSeconds
        self.status = status
        self.uploadAttempts = uploadAttempts
        self.lastUploadAttempt = lastUploadAttempt
    }
}
