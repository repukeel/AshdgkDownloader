import SwiftUI

struct DownloaderView: View {
    @ObservedObject private var downloadManager = DownloadManager.shared
    @ObservedObject private var player = BackgroundPlayer.shared
    @State private var urlInput: String = ""
    @State private var customTitle: String = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Stream or Media URL") {
                    TextField("Paste direct video or audio URL (https://...)", text: $urlInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    TextField("Optional title", text: $customTitle)

                    HStack {
                        Button("Download") {
                            startDownload()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Stream Now") {
                            streamNow()
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if !downloadManager.activeDownloads.isEmpty {
                    Section("Downloads") {
                        ForEach(downloadManager.activeDownloads) { task in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(task.title)
                                        .font(.headline)
                                        .lineLimit(1)
                                    Spacer()
                                    statusLabel(for: task.state)
                                }

                                ProgressView(value: task.progress)

                                HStack {
                                    Text(ByteCountFormatter.string(fromByteCount: task.bytesReceived, countStyle: .file))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if task.totalBytes > 0 {
                                        Text("/ \(ByteCountFormatter.string(fromByteCount: task.totalBytes, countStyle: .file))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if task.state == .downloading {
                                        Button("Pause") { downloadManager.pauseDownload(id: task.id) }
                                            .font(.caption)
                                    } else if task.state == .paused {
                                        Button("Resume") { downloadManager.resumeDownload(id: task.id) }
                                            .font(.caption)
                                    }
                                    Button("Cancel", role: .destructive) {
                                        downloadManager.cancelDownload(id: task.id)
                                    }
                                    .font(.caption)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("Ashdgk Downloader")
            .alert("Invalid URL", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func parsedURL() -> URL? {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            errorMessage = "Please enter a valid http:// or https:// media URL."
            return nil
        }
        return url
    }

    private func startDownload() {
        guard let url = parsedURL() else { return }
        downloadManager.startDownload(from: url, customTitle: customTitle)
        urlInput = ""
        customTitle = ""
    }

    private func streamNow() {
        guard let url = parsedURL() else { return }
        let title = customTitle.isEmpty ? (url.lastPathComponent.isEmpty ? "Live Stream" : url.lastPathComponent) : customTitle
        player.play(url: url, title: title)
    }

    @ViewBuilder
    private func statusLabel(for state: DownloadTaskItem.State) -> some View {
        switch state {
        case .downloading:
            Text("Downloading").font(.caption).foregroundStyle(.blue)
        case .paused:
            Text("Paused").font(.caption).foregroundStyle(.orange)
        case .completed:
            Text("Saved").font(.caption).foregroundStyle(.green)
        case .failed(let msg):
            Text(msg).font(.caption).foregroundStyle(.red).lineLimit(1)
        }
    }
}
