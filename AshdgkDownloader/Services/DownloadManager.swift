import Foundation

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

    func startDownload(from url: URL, customTitle: String? = nil, fileExtension: String? = nil) {
        let id = UUID()
        let fallbackName = url.lastPathComponent.isEmpty ? "Download-\(Int(Date().timeIntervalSince1970))" : url.lastPathComponent
        let title = (customTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customTitle!
            : fallbackName
        let resolvedExt = (fileExtension?.isEmpty == false)
            ? fileExtension!
            : (url.pathExtension.isEmpty ? "mp4" : url.pathExtension)

        let item = DownloadTaskItem(
            id: id,
            sourceURL: url,
            title: title,
            fileExtension: resolvedExt,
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
            task = session.downloadTask(with: activeDownloads[idx].sourceURL)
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
        let tempCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("tmp")
        try? FileManager.default.moveItem(at: location, to: tempCopy)

        Task { @MainActor in
            guard let id = self.taskMap.removeValue(forKey: taskID),
                  let idx = self.activeDownloads.firstIndex(where: { $0.id == id }) else { return }
            let title = self.activeDownloads[idx].title
            let ext = self.activeDownloads[idx].fileExtension
            let typedTemp = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            try? FileManager.default.moveItem(at: tempCopy, to: typedTemp)
            do {
                _ = try await LibraryStore.shared.registerDownloadedFile(at: typedTemp, title: title)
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
