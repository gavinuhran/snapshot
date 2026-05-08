import Foundation
import Combine

/// On-disk store of captured media items.
///
/// Layout:
///     Documents/Media/<dayKey>/<id>.<ext>     — raw photo/video files
///     Documents/MediaIndex.json               — array of MediaItem records
///
/// All mutations go through this actor's main-thread published `items`, so views
/// can `@ObservedObject` it directly. File I/O is synchronous to keep ordering
/// straightforward; capture and upload volumes are tiny relative to disk speed.
@MainActor
final class MediaStore: ObservableObject {

    static let shared = MediaStore()

    @Published private(set) var items: [MediaItem] = []

    private let fileManager: FileManager
    private let indexURL: URL
    private let mediaRoot: URL

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.mediaRoot = docs.appendingPathComponent("Media", isDirectory: true)
        self.indexURL = docs.appendingPathComponent("MediaIndex.json")
        try? fileManager.createDirectory(at: mediaRoot, withIntermediateDirectories: true)
        load()
    }

    // MARK: - Querying

    /// Items whose dayKey matches the supplied day, sorted newest-first.
    func items(forDayKey dayKey: String) -> [MediaItem] {
        items
            .filter { $0.dayKey == dayKey }
            .sorted { $0.capturedAt > $1.capturedAt }
    }

    /// All items, regardless of day, sorted newest-first.
    var allSorted: [MediaItem] {
        items.sorted { $0.capturedAt > $1.capturedAt }
    }

    func item(withID id: UUID) -> MediaItem? {
        items.first(where: { $0.id == id })
    }

    // MARK: - File-system layout

    /// Directory used for items captured on `dayKey`. Created on demand.
    func dayDirectory(forDayKey dayKey: String) throws -> URL {
        let dir = mediaRoot.appendingPathComponent(dayKey, isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func fileURL(for item: MediaItem) -> URL {
        mediaRoot
            .appendingPathComponent(item.dayKey, isDirectory: true)
            .appendingPathComponent(item.fileName)
    }

    // MARK: - Mutations

    func insert(_ item: MediaItem) {
        items.append(item)
        persist()
    }

    func update(_ item: MediaItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx] = item
        persist()
    }

    /// Remove an item record and its underlying file.
    func remove(id: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items[idx]
        let url = fileURL(for: item)
        try? fileManager.removeItem(at: url)
        items.remove(at: idx)
        persist()
    }

    /// Remove every record + file. Used on sign-out.
    func clearAll() {
        for item in items {
            try? fileManager.removeItem(at: fileURL(for: item))
        }
        items.removeAll()
        try? fileManager.removeItem(at: mediaRoot)
        try? fileManager.createDirectory(at: mediaRoot, withIntermediateDirectories: true)
        persist()
    }

    /// Remove orphan day directories (no remaining records).
    func pruneEmptyDayDirectories() {
        guard let entries = try? fileManager.contentsOfDirectory(atPath: mediaRoot.path) else { return }
        let activeDays = Set(items.map(\.dayKey))
        for entry in entries where !activeDays.contains(entry) {
            try? fileManager.removeItem(at: mediaRoot.appendingPathComponent(entry))
        }
    }

    // MARK: - Persistence

    private func persist() {
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            EventLogger.shared.logError(.storeWriteFailed, error: error)
        }
    }

    private func load() {
        guard fileManager.fileExists(atPath: indexURL.path),
              let data = try? Data(contentsOf: indexURL) else {
            items = []
            return
        }
        do {
            items = try JSONDecoder().decode([MediaItem].self, from: data)
            EventLogger.shared.log(.storeLoaded, metadata: ["count": String(items.count)])
        } catch {
            EventLogger.shared.logError(.storeWriteFailed, error: error)
            items = []
        }
    }
}
