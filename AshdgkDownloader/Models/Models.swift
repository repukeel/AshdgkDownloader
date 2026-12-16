import Foundation

enum MediaKind: String, Codable, CaseIterable {
    case video
    case audio
    case document
    case other

    static func infer(from url: URL) -> MediaKind {
        let ext = url.pathExtension.lowercased()
        if ["mp4", "mov", "m4v", "mkv", "webm", "m3u8"].contains(ext) {
            return .video
        }
        if ["mp3", "m4a", "aac", "wav", "flac", "ogg"].contains(ext) {
            return .audio
        }
        if ["pdf", "txt", "zip", "rar", "7z", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "json"].contains(ext) {
            return .document
        }
        return .other
    }
}

struct MediaItem: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var artist: String?
    var fileName: String
    var kind: MediaKind
    var folderID: UUID?
    var createdAt: Date
    var durationSeconds: Double?
    var fileSizeBytes: Int64
    var trashedAt: Date?

    var isTrashed: Bool { trashedAt != nil }

    var fileURL: URL {
        LibraryStore.mediaDirectory.appendingPathComponent(fileName)
    }
}

struct MediaFolder: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var createdAt: Date
}

struct Playlist: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var itemIDs: [UUID]
    var createdAt: Date
}

struct DownloadTaskItem: Identifiable {
    let id: UUID
    let sourceURL: URL
    var title: String
    var artist: String?
    var fileExtension: String?
    var convertToMP3: Bool
    var progress: Double
    var bytesReceived: Int64
    var totalBytes: Int64
    var state: State

    enum State: Equatable {
        case downloading
        case converting
        case paused
        case completed
        case failed(String)
    }
}
