import Foundation

/// State of a media item's upload to Google Photos.
enum UploadStatus: Codable, Equatable {
    case pending
    case uploading
    case uploaded(googleMediaItemID: String)
    case failed(message: String)

    var isUploaded: Bool {
        if case .uploaded = self { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var displayLabel: String {
        switch self {
        case .pending:    return "Pending"
        case .uploading:  return "Uploading…"
        case .uploaded:   return "Uploaded"
        case .failed:     return "Failed"
        }
    }
}
