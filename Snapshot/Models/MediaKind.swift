import Foundation

/// Whether a captured item is a still photo or a video clip.
enum MediaKind: String, Codable, CaseIterable {
    case photo
    case video

    var fileExtension: String {
        switch self {
        case .photo: return "jpg"
        case .video: return "mov"
        }
    }

    /// MIME type used in the Google Photos upload header.
    var mimeType: String {
        switch self {
        case .photo: return "image/jpeg"
        case .video: return "video/quicktime"
        }
    }
}
