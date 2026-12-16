import Foundation
import UniformTypeIdentifiers

@MainActor
final class DownloadManager: NSObject, ObservableObject {
    @Published var activeDownloads: [DownloadTaskItem] = []

    static let shared = DownloadManager()

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: "com.ashdgk.downloader.bg")
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private var taskMap: [Int: UUID] = [:]
    private var urlTasks: [UUID: URLSessionDownloadTask] = [:]
    private var resumeDataMap: [UUID: Data] = [:]

    func startDownload(
        from url: URL,
        customTitle: String? = nil,
        artist: String? = nil,
        fileExtension: String? = nil,
        convertToMP3: Bool = false
    ) {
        let id = UUID()
        let urlName = url.lastPathComponent
        let cleanTitle: String = {
            if let t = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                return t
            }
            if !urlName.isEmpty && urlName != "/" {
                return (urlName as NSString).deletingPathExtension
            }
            return "Download-\(Int(Date().timeIntervalSince1970))"
        }()

        let item = DownloadTaskItem(
            id: id,
            sourceURL: url,
            title: cleanTitle,
            artist: artist,
            fileExtension: fileExtension,
            convertToMP3: convertToMP3,
            progress: 0,
            bytesReceived: 0,
            totalBytes: 0,
            state: .downloading
        )
        activeDownloads.insert(item, at: 0)

        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        taskMap[task.taskIdentifier] = id
        urlTasks[id] = task
        task.resume()
    }

    func pauseDownload(id: UUID) {
        guard let task = urlTasks[id] else { return }
        task.cancel { [weak self] data in
            Task { @MainActor in
                if let data { self?.resumeDataMap[id] = data }
                if let idx = self?.activeDownloads.firstIndex(where: { $0.id == id }) {
                    self?.activeDownloads[idx].state = .paused
                }
            }
        }
    }

    func resumeDownload(id: UUID) {
        guard let idx = activeDownloads.firstIndex(where: { $0.id == id }) else { return }
        let task: URLSessionDownloadTask
        if let data = resumeDataMap.removeValue(forKey: id) {
            task = session.downloadTask(withResumeData: data)
        } else {
            var req = URLRequest(url: activeDownloads[idx].sourceURL)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
            task = session.downloadTask(with: req)
        }
        taskMap[task.taskIdentifier] = id
        urlTasks[id] = task
        activeDownloads[idx].state = .downloading
        task.resume()
    }

    func cancelDownload(id: UUID) {
        urlTasks[id]?.cancel()
        urlTasks.removeValue(forKey: id)
        resumeDataMap.removeValue(forKey: id)
        activeDownloads.removeAll { $0.id == id }
    }

    nonisolated private static func parseContentDispositionFileName(_ header: String?) -> String? {
        guard let header, !header.isEmpty else { return nil }
        if let range = header.range(of: #"filename\*\s*=\s*(?:UTF-8''|utf-8'')?([^;]+)"#, options: .regularExpression) {
            let raw = String(header[range])
                .replacingOccurrences(of: #"^filename\*\s*=\s*(?:UTF-8''|utf-8'')?"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if let decoded = raw.removingPercentEncoding, !decoded.isEmpty {
                return decoded
            }
        }
        if let range = header.range(of: #"filename\s*=\s*"?([^";]+)"?"#, options: .regularExpression) {
            let raw = String(header[range])
                .replacingOccurrences(of: #"^filename\s*=\s*"?"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if !raw.isEmpty { return raw }
        }
        return nil
    }

    nonisolated private static func resolveFileName(
        response: URLResponse?,
        sourceURL: URL,
        fallbackTitle: String,
        explicitExtension: String?
    ) -> (fileName: String, displayTitle: String) {
        let http = response as? HTTPURLResponse
        let contentDisp = http?.value(forHTTPHeaderField: "Content-Disposition")
        let mimeExt: String? = {
            if let mime = http?.mimeType, let ut = UTType(mimeType: mime) {
                return ut.preferredFilenameExtension
            }
            return nil
        }()

        var rawName: String? = parseContentDispositionFileName(contentDisp)
        if rawName == nil {
            let finalURL = response?.url ?? sourceURL
            let candidate = finalURL.lastPathComponent
            let genericEndpoints = ["videoplayback", "download", "file", "stream", "play", "watch", ""]
            if !genericEndpoints.contains(candidate.lowercased()) && candidate != "/" {
                rawName = candidate.removingPercentEncoding ?? candidate
            }
        }
        if rawName == nil {
            rawName = fallbackTitle
        }

        let sanitized = LibraryStore.sanitizeFileName(rawName ?? fallbackTitle)
        let ns = sanitized as NSString
        var ext = ns.pathExtension
        let base = ns.deletingPathExtension.isEmpty ? LibraryStore.sanitizeFileName(fallbackTitle) : ns.deletingPathExtension

        if ext.isEmpty {
            ext = explicitExtension ?? mimeExt ?? ""
        }
        let finalFileName = ext.isEmpty ? base : "\(base).\(ext)"
        return (finalFileName, base)
    }
}

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let taskID = downloadTask.taskIdentifier
        Task { @MainActor in
            guard let id = self.taskMap[taskID],
                  let idx = self.activeDownloads.firstIndex(where: { $0.id == id }) else { return }
            self.activeDownloads[idx].bytesReceived = totalBytesWritten
            self.activeDownloads[idx].totalBytes = totalBytesExpectedToWrite
            if totalBytesExpectedToWrite > 0 {
                self.activeDownloads[idx].progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let taskID = downloadTask.taskIdentifier
        let response = downloadTask.response
        let origURL = downloadTask.originalRequest?.url

        let stagingURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.moveItem(at: location, to: stagingURL)

        Task { @MainActor in
            guard let id = self.taskMap.removeValue(forKey: taskID),
                  let idx = self.activeDownloads.firstIndex(where: { $0.id == id }) else { return }

            let taskItem = self.activeDownloads[idx]
            let resolved = Self.resolveFileName(
                response: response,
                sourceURL: origURL ?? taskItem.sourceURL,
                fallbackTitle: taskItem.title,
                explicitExtension: taskItem.fileExtension
            )

            let ext = (resolved.fileName as NSString).pathExtension
            let typedTemp = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext.isEmpty ? "bin" : ext)
            try? FileManager.default.moveItem(at: stagingURL, to: typedTemp)

            do {
                if taskItem.convertToMP3 {
                    self.activeDownloads[idx].state = .converting
                    let mp3Temp = try await MediaToolsService.shared.convertFileToMP3(
                        sourceURL: typedTemp,
                        title: taskItem.title,
                        artist: taskItem.artist
                    )
                    try? FileManager.default.removeItem(at: typedTemp)
                    let base = (resolved.fileName as NSString).deletingPathExtension
                    _ = try await LibraryStore.shared.registerDownloadedFile(
                        at: mp3Temp,
                        preferredFileName: "\(base).mp3",
                        title: taskItem.title,
                        artist: taskItem.artist
                    )
                } else {
                    _ = try await LibraryStore.shared.registerDownloadedFile(
                        at: typedTemp,
                        preferredFileName: resolved.fileName,
                        title: taskItem.title.isEmpty ? resolved.displayTitle : taskItem.title,
                        artist: taskItem.artist
                    )
                }
                self.activeDownloads[idx].progress = 1.0
                self.activeDownloads[idx].state = .completed
            } catch {
                self.activeDownloads[idx].state = .failed(error.localizedDescription)
            }
            self.urlTasks.removeValue(forKey: id)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        let taskID = task.taskIdentifier
        Task { @MainActor in
            guard let id = self.taskMap.removeValue(forKey: taskID),
                  let idx = self.activeDownloads.firstIndex(where: { $0.id == id }) else { return }
            self.activeDownloads[idx].state = .failed(error.localizedDescription)
            self.urlTasks.removeValue(forKey: id)
        }
    }
}
