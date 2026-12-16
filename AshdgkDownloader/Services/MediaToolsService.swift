import Foundation
import AVFoundation

enum MediaToolsError: LocalizedError {
    case exportSessionFailed
    case noAudioTrack

    var errorDescription: String? {
        switch self {
        case .exportSessionFailed: return "Could not create export session."
        case .noAudioTrack: return "This media file contains no audio track."
        }
    }
}

final class MediaToolsService {
    static let shared = MediaToolsService()

    func extractAudioToM4A(from item: MediaItem) async throws -> MediaItem {
        let asset = AVURLAsset(url: item.fileURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else { throw MediaToolsError.noAudioTrack }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("m4a")

        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw MediaToolsError.exportSessionFailed
        }
        export.outputURL = outputURL
        export.outputFileType = .m4a
        await export.export()
        if let error = export.error { throw error }

        return try await LibraryStore.shared.registerDownloadedFile(
            at: outputURL,
            title: "\(item.title) (Audio)",
            folderID: item.folderID
        )
    }

    func trimVideo(_ item: MediaItem, startSeconds: Double, endSeconds: Double) async throws -> MediaItem {
        let asset = AVURLAsset(url: item.fileURL)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")

        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw MediaToolsError.exportSessionFailed
        }
        let start = CMTime(seconds: max(0, startSeconds), preferredTimescale: 600)
        let end = CMTime(seconds: max(startSeconds + 0.5, endSeconds), preferredTimescale: 600)
        export.timeRange = CMTimeRange(start: start, end: end)
        export.outputURL = outputURL
        export.outputFileType = .mp4
        await export.export()
        if let error = export.error { throw error }

        return try await LibraryStore.shared.registerDownloadedFile(
            at: outputURL,
            title: "\(item.title) (Trimmed)",
            folderID: item.folderID
        )
    }
}
