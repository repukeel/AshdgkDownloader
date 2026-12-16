import Foundation
import AVFoundation
import lame

enum MediaToolsError: LocalizedError {
    case exportSessionFailed
    case noAudioTrack
    case mp3EncoderFailed

    var errorDescription: String? {
        switch self {
        case .exportSessionFailed: return "Could not create export session."
        case .noAudioTrack: return "This media file contains no audio track."
        case .mp3EncoderFailed: return "Could not encode MP3 audio."
        }
    }
}

final class MediaToolsService {
    static let shared = MediaToolsService()

    func extractAudioToMP3(from item: MediaItem) async throws -> MediaItem {
        let asset = AVURLAsset(url: item.fileURL)
        let metadata = await readMetadata(from: asset)
        let mp3URL = try await convertFileToMP3(
            sourceURL: item.fileURL,
            title: metadata.title ?? item.title,
            artist: metadata.artist ?? item.artist,
            artwork: metadata.artwork
        )
        let cleanBase = LibraryStore.sanitizeFileName(item.title)
        return try await LibraryStore.shared.registerDownloadedFile(
            at: mp3URL,
            preferredFileName: "\(cleanBase).mp3",
            title: metadata.title ?? item.title,
            artist: metadata.artist ?? item.artist,
            folderID: item.folderID
        )
    }

    func convertFileToMP3(
        sourceURL: URL,
        title: String?,
        artist: String?,
        artwork: Data? = nil
    ) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = audioTracks.first else { throw MediaToolsError.noAudioTrack }

        let extracted = await readMetadata(from: asset)
        let finalTitle = title ?? extracted.title
        let finalArtist = artist ?? extracted.artist
        let finalArtwork = artwork ?? extracted.artwork

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp3")

        return try await Task.detached(priority: .userInitiated) {
            let reader = try AVAssetReader(asset: asset)
            let outputSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]
            let readerOutput = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
            readerOutput.alwaysCopiesSampleData = false
            guard reader.canAdd(readerOutput) else { throw MediaToolsError.mp3EncoderFailed }
            reader.add(readerOutput)
            guard reader.startReading() else { throw MediaToolsError.mp3EncoderFailed }

            guard let lameCtx = lame_init() else { throw MediaToolsError.mp3EncoderFailed }
            defer { lame_close(lameCtx) }

            lame_set_in_samplerate(lameCtx, 44_100)
            lame_set_num_channels(lameCtx, 2)
            lame_set_brate(lameCtx, 256)
            lame_set_quality(lameCtx, 2)
            lame_set_VBR(lameCtx, vbr_off)

            id3tag_init(lameCtx)
            id3tag_v2_only(lameCtx)
            if let finalTitle, !finalTitle.isEmpty {
                finalTitle.withCString { id3tag_set_title(lameCtx, $0) }
            }
            if let finalArtist, !finalArtist.isEmpty {
                finalArtist.withCString { id3tag_set_artist(lameCtx, $0) }
            }
            if let finalArtwork, !finalArtwork.isEmpty {
                finalArtwork.withUnsafeBytes { rawBuf in
                    if let base = rawBuf.bindMemory(to: Int8.self).baseAddress {
                        id3tag_set_albumart(lameCtx, base, finalArtwork.count)
                    }
                }
            }

            guard lame_init_params(lameCtx) >= 0 else { throw MediaToolsError.mp3EncoderFailed }

            FileManager.default.createFile(atPath: outputURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: outputURL)
            defer { try? handle.close() }

            let mp3BufferSize = 16_384
            var mp3Buffer = [UInt8](repeating: 0, count: mp3BufferSize)

            while reader.status == .reading {
                guard let sampleBuffer = readerOutput.copyNextSampleBuffer() else { break }
                guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }

                var lengthAtOffset = 0
                var totalLength = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                let status = CMBlockBufferGetDataPointer(
                    blockBuffer,
                    atOffset: 0,
                    lengthAtOffsetOut: &lengthAtOffset,
                    totalLengthOut: &totalLength,
                    dataPointerOut: &dataPointer
                )
                guard status == kCMBlockBufferNoErr, let dataPointer, totalLength > 0 else { continue }

                let sampleCount = totalLength / (MemoryLayout<Int16>.size * 2)
                if sampleCount == 0 { continue }

                let neededSize = Int(1.25 * Double(sampleCount) + 7200)
                if mp3Buffer.count < neededSize {
                    mp3Buffer = [UInt8](repeating: 0, count: neededSize)
                }

                let written = dataPointer.withMemoryRebound(to: Int16.self, capacity: sampleCount * 2) { pcmPtr in
                    lame_encode_buffer_interleaved(
                        lameCtx,
                        pcmPtr,
                        Int32(sampleCount),
                        &mp3Buffer,
                        Int32(mp3Buffer.count)
                    )
                }
                if written > 0 {
                    handle.write(Data(mp3Buffer[0..<Int(written)]))
                }
            }

            let flushed = lame_encode_flush(lameCtx, &mp3Buffer, Int32(mp3Buffer.count))
            if flushed > 0 {
                handle.write(Data(mp3Buffer[0..<Int(flushed)]))
            }

            if reader.status == .failed {
                throw reader.error ?? MediaToolsError.mp3EncoderFailed
            }
            return outputURL
        }.value
    }

    func readMetadata(from asset: AVAsset) async -> (title: String?, artist: String?, artwork: Data?) {
        var title: String?
        var artist: String?
        var artwork: Data?
        guard let metadata = try? await asset.load(.commonMetadata) else { return (nil, nil, nil) }
        for item in metadata {
            if item.commonKey == .commonKeyTitle {
                title = try? await item.load(.stringValue)
            } else if item.commonKey == .commonKeyArtist {
                artist = try? await item.load(.stringValue)
            } else if item.commonKey == .commonKeyArtwork {
                artwork = try? await item.load(.dataValue)
            }
        }
        return (title, artist, artwork)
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

        let base = LibraryStore.sanitizeFileName(item.title)
        return try await LibraryStore.shared.registerDownloadedFile(
            at: outputURL,
            preferredFileName: "\(base) (Trimmed).mp4",
            title: "\(item.title) (Trimmed)",
            artist: item.artist,
            folderID: item.folderID
        )
    }
}
