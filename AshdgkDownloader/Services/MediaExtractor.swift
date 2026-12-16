import Foundation

struct ExtractedStream: Identifiable, Hashable {
    let id = UUID()
    let label: String
    let url: URL
    let isAudioOnly: Bool
    let isMuxed: Bool
    let height: Int
    let bitrate: Int
    let fileExtension: String
}

struct ExtractedMedia {
    let title: String
    let streams: [ExtractedStream]

    var primaryVideo: ExtractedStream? {
        streams.first(where: { !$0.isAudioOnly && $0.isMuxed })
            ?? streams.first(where: { !$0.isAudioOnly })
    }

    var primaryAudio: ExtractedStream? {
        streams.first(where: { $0.isAudioOnly })
    }
}

final class MediaExtractor {
    static let shared = MediaExtractor()

    func extractYouTubeVideoID(from url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        if host.contains("youtu.be") {
            let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return id.isEmpty ? nil : id
        }
        guard host.contains("youtube.com") || host.contains("youtube-nocookie.com") else { return nil }
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let v = comps.queryItems?.first(where: { $0.name == "v" })?.value, !v.isEmpty {
            return v
        }
        let parts = url.pathComponents.filter { $0 != "/" }
        if parts.count >= 2 && ["shorts", "embed", "live", "v"].contains(parts[0]) {
            return parts[1]
        }
        return nil
    }

    func extract(from pageURL: URL, sniffedURLs: [URL] = [], pageTitle: String? = nil) async -> ExtractedMedia? {
        if let videoID = extractYouTubeVideoID(from: pageURL) {
            if let yt = await fetchYouTubeStreams(videoID: videoID, fallbackTitle: pageTitle) {
                return yt
            }
        }

        let ext = pageURL.pathExtension.lowercased()
        if ["mp4", "mov", "m4v", "mp3", "m4a", "aac", "wav", "m3u8"].contains(ext) {
            let isAudio = ["mp3", "m4a", "aac", "wav"].contains(ext)
            let stream = ExtractedStream(
                label: isAudio ? "Audio Only (\(ext.uppercased()))" : "Video (\(ext.uppercased()))",
                url: pageURL,
                isAudioOnly: isAudio,
                isMuxed: true,
                height: 720,
                bitrate: 128_000,
                fileExtension: ext == "m3u8" ? "mp4" : ext
            )
            return ExtractedMedia(title: pageTitle ?? pageURL.lastPathComponent, streams: [stream])
        }

        var unique: [String: ExtractedStream] = [:]
        for mediaURL in sniffedURLs {
            let key = mediaURL.absoluteString
            if unique[key] != nil { continue }
            let pathExt = mediaURL.pathExtension.lowercased()
            let lower = key.lowercased()
            let isAudio = ["mp3", "m4a", "aac", "wav", "ogg"].contains(pathExt)
                || lower.contains("mime=audio")
                || lower.contains("audio")
            let resolvedExt: String = {
                if !pathExt.isEmpty && pathExt.count <= 4 && pathExt != "m3u8" { return pathExt }
                return isAudio ? "m4a" : "mp4"
            }()
            let label = isAudio ? "Audio Only" : "Video (Detected)"
            unique[key] = ExtractedStream(
                label: label,
                url: mediaURL,
                isAudioOnly: isAudio,
                isMuxed: true,
                height: isAudio ? 0 : 720,
                bitrate: 128_000,
                fileExtension: resolvedExt
            )
        }

        if !unique.isEmpty {
            let list = Array(unique.values).sorted { $0.height > $1.height }
            return ExtractedMedia(title: pageTitle ?? pageURL.host ?? "Detected Media", streams: list)
        }

        return nil
    }

    private func fetchYouTubeStreams(videoID: String, fallbackTitle: String?) async -> ExtractedMedia? {
        let clients: [[String: Any]] = [
            [
                "clientName": "IOS",
                "clientVersion": "19.45.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iPhone",
                "osVersion": "18.0.0.22A3354",
                "hl": "en",
                "gl": "US"
            ],
            [
                "clientName": "ANDROID",
                "clientVersion": "19.44.38",
                "androidSdkVersion": 34,
                "hl": "en",
                "gl": "US"
            ]
        ]

        for client in clients {
            if let result = await queryInnerTube(videoID: videoID, client: client, fallbackTitle: fallbackTitle),
               !result.streams.isEmpty {
                return result
            }
        }
        return nil
    }

    private func queryInnerTube(videoID: String, client: [String: Any], fallbackTitle: String?) async -> ExtractedMedia? {
        guard let endpoint = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let name = client["clientName"] as? String, name == "IOS" {
            req.setValue("com.google.ios.youtube/19.45.4 (iPhone16,2; U; CPU iOS 18_0 like Mac OS X;)", forHTTPHeaderField: "User-Agent")
        } else {
            req.setValue("com.google.android.youtube/19.44.38 (Linux; U; Android 14) gzip", forHTTPHeaderField: "User-Agent")
        }

        let body: [String: Any] = [
            "videoId": videoID,
            "context": ["client": client],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let details = json["videoDetails"] as? [String: Any]
        let title = (details?["title"] as? String) ?? fallbackTitle ?? "YouTube Video"
        guard let streaming = json["streamingData"] as? [String: Any] else { return nil }

        var results: [ExtractedStream] = []
        var seenLabels = Set<String>()

        if let formats = streaming["formats"] as? [[String: Any]] {
            for f in formats {
                guard let urlStr = f["url"] as? String, let url = URL(string: urlStr) else { continue }
                let height = (f["height"] as? Int) ?? 360
                let label = "Video (\(height)p)"
                if seenLabels.insert(label).inserted {
                    results.append(ExtractedStream(
                        label: label,
                        url: url,
                        isAudioOnly: false,
                        isMuxed: true,
                        height: height,
                        bitrate: (f["bitrate"] as? Int) ?? 0,
                        fileExtension: "mp4"
                    ))
                }
            }
        }

        if let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] {
            for f in adaptive {
                guard let urlStr = f["url"] as? String,
                      let url = URL(string: urlStr),
                      let mime = (f["mimeType"] as? String)?.lowercased() else { continue }

                if mime.contains("audio/mp4") {
                    let bitrate = (f["bitrate"] as? Int) ?? 64_000
                    let tier = bitrate >= 100_000 ? "MEDIUM" : "LOW"
                    let label = "Audio Only (\(tier))"
                    if seenLabels.insert(label).inserted {
                        results.append(ExtractedStream(
                            label: label,
                            url: url,
                            isAudioOnly: true,
                            isMuxed: true,
                            height: 0,
                            bitrate: bitrate,
                            fileExtension: "m4a"
                        ))
                    }
                } else if mime.contains("video/mp4") {
                    let height = (f["height"] as? Int) ?? 0
                    if height > 0 {
                        let label = "Video (\(height)p)"
                        if seenLabels.insert(label).inserted {
                            results.append(ExtractedStream(
                                label: label,
                                url: url,
                                isAudioOnly: false,
                                isMuxed: false,
                                height: height,
                                bitrate: (f["bitrate"] as? Int) ?? 0,
                                fileExtension: "mp4"
                            ))
                        }
                    }
                }
            }
        }

        let sorted = results.sorted {
            if $0.isAudioOnly != $1.isAudioOnly { return !$0.isAudioOnly }
            if $0.isAudioOnly { return $0.bitrate > $1.bitrate }
            return $0.height > $1.height
        }
        return ExtractedMedia(title: title, streams: sorted)
    }
}
