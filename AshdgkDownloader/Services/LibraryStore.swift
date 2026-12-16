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

    var trashedItems: [MediaItem] {
        items.filter { $0.isTrashed }
            .sorted { ($0.trashedAt ?? .distantPast) > ($1.trashedAt ?? .distantPast) }
    }

    func registerDownloadedFile(at tempOrTargetURL: URL, title: String, folderID: UUID? = nil) async throws -> MediaItem {
        let ext = tempOrTargetURL.pathExtension.isEmpty ? "mp4" : tempOrTargetURL.pathExtension
        let safeName = "\(UUID().uuidString).\(ext)"
        let destination = Self.mediaDirectory.appendingPathComponent(safeName)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: tempOrTargetURL, to: destination)

        let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        let asset = AVURLAsset(url: destination)
        let duration = try? await asset.load(.duration)
        let seconds = duration.map { CMTimeGetSeconds($0) }.flatMap { $0.isFinite ? $0 : nil }

        let item = MediaItem(
            id: UUID(),
            title: title,
            fileName: safeName,
            kind: MediaKind.infer(from: destination),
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
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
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
