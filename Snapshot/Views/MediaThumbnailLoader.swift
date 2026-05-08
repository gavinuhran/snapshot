import Foundation
import UIKit
import AVFoundation

/// Cheap, synchronous thumbnail resolver for the today-roll grid and the
/// camera screen's bottom-left preview. Caches by item id to avoid re-decoding
/// large JPEGs / re-running AVFoundation thumbnail generation on scroll.
enum MediaThumbnailLoader {

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 200
        return cache
    }()

    static func thumbnail(for item: MediaItem, store: MediaStore, size: CGFloat = 240) -> UIImage? {
        let key = NSString(string: "\(item.id.uuidString)-\(Int(size))")
        if let cached = cache.object(forKey: key) { return cached }
        let url = store.fileURL(for: item)
        guard url.fileExists else { return nil }
        let image: UIImage?
        switch item.kind {
        case .photo: image = downscaledImage(at: url, maxDimension: size)
        case .video: image = videoFrame(at: url, maxDimension: size)
        }
        if let image { cache.setObject(image, forKey: key) }
        return image
    }

    static func clear() { cache.removeAllObjects() }

    // MARK: -

    private static func downscaledImage(at url: URL, maxDimension: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension * UIScreen.main.scale),
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    private static func videoFrame(at url: URL, maxDimension: CGFloat) -> UIImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        guard let cg = try? generator.copyCGImage(at: time, actualTime: nil) else { return nil }
        return UIImage(cgImage: cg)
    }
}
