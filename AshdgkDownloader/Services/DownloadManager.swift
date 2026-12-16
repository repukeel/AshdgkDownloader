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

    func startDownload(from url: URL, customTitle: String? = nil) {
        let id = UUID()
        let fallbackName = url.lastPathComponent.isEmpty ? "Download-\(Int(Date().timeIntervalSince1970))" : url.lastPathComponent
        let title = (customTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customTitle!
            : fallbackName

        let item = DownloadTaskItem(
            id: id,
            sourceURL: url,
            title: title,
            progress: 0,
            bytesReceived: 0,
            totalBytes: 0,
            state: .downloading
        )
        activeDownloads.insert(item, at: 0)

        let task = session.downloadTask(with: url)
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
            .appendingPathExtension(downloadTask.originalRequest?.url?.pathExtension ?? "mp4")
        try? FileManager.default.moveItem(at: location, to: tempCopy)

        Task { @MainActor in
            guard let id = self.taskMap.removeValue(forKey: taskID),
                  let idx = self.activeDownloads.firstIndex(where: { $0.id == id }) else { return }
            let title = self.activeDownloads[idx].title
            do {
                _ = try await LibraryStore.shared.registerDownloadedFile(at: tempCopy, title: title)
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
