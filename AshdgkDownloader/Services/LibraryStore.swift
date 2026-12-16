import Foundation
import AVFoundation

@MainActor
final class LibraryStore: ObservableObject {
    @Published var items: [MediaItem] = []
    @Published var folders: [MediaFolder] = []
    @Published var playlists: [Playlist] = []

    static let shared = LibraryStore()

    nonisolated static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    nonisolated static var mediaDirectory: URL {
        let dir = documentsDirectory.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var metadataURL: URL {
        Self.documentsDirectory.appendingPathComponent("library_metadata.json")
    }

    private struct Snapshot: Codable {
        var items: [MediaItem]
        var folders: [MediaFolder]
        var playlists: [Playlist]
    }

    init() {
        load()
        purgeExpiredTrash()
    }

    func activeItems(in folderID: UUID? = nil) -> [MediaItem] {
        items.filter { !$0.isTrashed && $0.folderID == folderID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var allPlayableItems: [MediaItem] {
        items.filter { !$0.isTrashed && ($0.kind == .audio || $0.kind == .video) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var trashedItems: [MediaItem] {
        items.filter { $0.isTrashed }
            .sorted { ($0.trashedAt ?? .distantPast) > ($1.trashedAt ?? .distantPast) }
    }

    nonisolated static func sanitizeFileName(_ raw: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let parts = raw.components(separatedBy: illegal).filter { !$0.isEmpty }
        let joined = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? "Download" : String(joined.prefix(160))
    }

    nonisolated static func uniqueDestinationURL(forFileName fileName: String) -> URL {
        let sanitized = sanitizeFileName(fileName)
        let ns = sanitized as NSString
        let ext = ns.pathExtension
        let base = ns.deletingPathExtension.isEmpty ? "Download" : ns.deletingPathExtension

        var candidate = mediaDirectory.appendingPathComponent(ext.isEmpty ? base : "\(base).\(ext)")
        var counter = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = ext.isEmpty ? "\(base) (\(counter))" : "\(base) (\(counter)).\(ext)"
            candidate = mediaDirectory.appendingPathComponent(numbered)
            counter += 1
        }
        return candidate
    }

    func registerDownloadedFile(
        at tempOrTargetURL: URL,
        preferredFileName: String? = nil,
        title: String,
        artist: String? = nil,
        folderID: UUID? = nil
    ) async throws -> MediaItem {
        let fallbackName: String = {
            let ext = tempOrTargetURL.pathExtension
            let cleanTitle = Self.sanitizeFileName(title)
            return ext.isEmpty ? cleanTitle : "\(cleanTitle).\(ext)"
        }()
        let targetName = preferredFileName?.isEmpty == false ? preferredFileName! : fallbackName
        let destination = Self.uniqueDestinationURL(forFileName: targetName)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempOrTargetURL, to: destination)

        let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        let kind = MediaKind.infer(from: destination)
        var seconds: Double?
        var resolvedTitle = title
        var resolvedArtist = artist

        if kind == .video || kind == .audio {
            let asset = AVURLAsset(url: destination)
            if let duration = try? await asset.load(.duration) {
                let s = CMTimeGetSeconds(duration)
                if s.isFinite && s > 0 { seconds = s }
            }
            if let metadata = try? await asset.load(.commonMetadata) {
                for meta in metadata {
                    if meta.commonKey == .commonKeyTitle,
                       let value = try? await meta.load(.stringValue),
                       !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       resolvedTitle == destination.deletingPathExtension().lastPathComponent {
                        resolvedTitle = value
                    }
                    if meta.commonKey == .commonKeyArtist,
                       let value = try? await meta.load(.stringValue),
                       !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       resolvedArtist == nil {
                        resolvedArtist = value
                    }
                }
            }
        }

        let item = MediaItem(
            id: UUID(),
            title: resolvedTitle,
            artist: resolvedArtist,
            fileName: destination.lastPathComponent,
            kind: kind,
            folderID: folderID,
            createdAt: Date(),
            durationSeconds: seconds,
            fileSizeBytes: size,
            trashedAt: nil
        )
        items.append(item)
        save()
        return item
    }

    func createFolder(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        folders.append(MediaFolder(id: UUID(), name: trimmed, createdAt: Date()))
        save()
    }

    func createPlaylist(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        playlists.append(Playlist(id: UUID(), name: trimmed, itemIDs: [], createdAt: Date()))
        save()
    }

    func add(_ item: MediaItem, to playlist: Playlist) {
        guard let idx = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        if !playlists[idx].itemIDs.contains(item.id) {
            playlists[idx].itemIDs.append(item.id)
            save()
        }
    }

    func moveToTrash(_ item: MediaItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].trashedAt = Date()
        save()
    }

    func restoreFromTrash(_ item: MediaItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].trashedAt = nil
        save()
    }

    func deletePermanently(_ item: MediaItem) {
        try? FileManager.default.removeItem(at: item.fileURL)
        items.removeAll { $0.id == item.id }
        for i in playlists.indices {
            playlists[i].itemIDs.removeAll { $0 == item.id }
        }
        save()
    }

    func emptyTrash() {
        for item in trashedItems {
            try? FileManager.default.removeItem(at: item.fileURL)
        }
        let trashedIDs = Set(trashedItems.map(\.id))
        items.removeAll { $0.isTrashed }
        for i in playlists.indices {
            playlists[i].itemIDs.removeAll { trashedIDs.contains($0) }
        }
        save()
    }

    func purgeExpiredTrash() {
        let cutoff = Calendar.current.date(byAdding: .day, value: -40, to: Date()) ?? Date()
        let expired = items.filter { ($0.trashedAt ?? .distantFuture) < cutoff }
        for item in expired {
            deletePermanently(item)
        }
    }

    func rename(_ item: MediaItem, to newTitle: String) {
        let trimmed = LibraryStore.sanitizeFileName(newTitle)
        guard !trimmed.isEmpty, let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        let oldURL = items[idx].fileURL
        let ext = oldURL.pathExtension
        let newFileName = ext.isEmpty ? trimmed : "\(trimmed).\(ext)"
        let newURL = LibraryStore.uniqueDestinationURL(forFileName: newFileName)
        if (try? FileManager.default.moveItem(at: oldURL, to: newURL)) != nil {
            items[idx].fileName = newURL.lastPathComponent
        }
        items[idx].title = trimmed
        save()
    }

    func save() {
        let snap = Snapshot(items: items, folders: folders, playlists: playlists)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: metadataURL),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            return
        }
        items = snap.items
        folders = snap.folders
        playlists = snap.playlists
    }
}
