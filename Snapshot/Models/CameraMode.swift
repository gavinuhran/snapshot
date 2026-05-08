import Foundation

/// What the capture button does on tap.
enum CameraMode: String, CaseIterable, Identifiable {
    case photo
    case video

    var id: String { rawValue }

    var label: String {
        switch self {
        case .photo: return "Photo"
        case .video: return "Video"
        }
    }
}

/// Hardware-side camera selection.
enum CameraPosition: String, Codable {
    case back
    case front

    mutating func toggle() {
        self = (self == .back) ? .front : .back
    }
}

/// Flash setting for photo capture / torch for video.
enum FlashMode: String, CaseIterable, Codable {
    case auto
    case on
    case off

    var symbolName: String {
        switch self {
        case .auto: return "bolt.badge.a.fill"
        case .on:   return "bolt.fill"
        case .off:  return "bolt.slash.fill"
        }
    }

    func cycled() -> FlashMode {
        switch self {
        case .auto: return .on
        case .on:   return .off
        case .off:  return .auto
        }
    }
}
