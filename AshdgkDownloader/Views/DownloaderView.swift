import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct PlatformSource: Identifiable {
    let id = UUID()
    let name: String
    let icon: String
    let color: Color
    let url: URL
}

struct SourcesView: View {
    @ObservedObject private var downloadManager = DownloadManager.shared
    @ObservedObject private var nav = AppNavigationState.shared
    @State private var queryText: String = ""
    @State private var showHelp = false
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var showDeviceMediaMenu = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var statusMessage: String?

    private let platforms: [PlatformSource] = [
        PlatformSource(name: "Google", icon: "magnifyingglass.circle.fill", color: .blue, url: URL(string: "https://www.google.com")!),
        PlatformSource(name: "Instagram", icon: "camera.circle.fill", color: .pink, url: URL(string: "https://www.instagram.com")!),
        PlatformSource(name: "X", icon: "xmark.circle.fill", color: .gray, url: URL(string: "https://x.com")!),
        PlatformSource(name: "Facebook", icon: "f.circle.fill", color: .blue, url: URL(string: "https://m.facebook.com")!),
        PlatformSource(name: "Tiktok", icon: "music.note.tv.fill", color: .cyan, url: URL(string: "https://www.tiktok.com")!),
        PlatformSource(name: "SoundCloud", icon: "cloud.fill", color: .orange, url: URL(string: "https://m.soundcloud.com")!),
        PlatformSource(name: "DailyMotion", icon: "play.circle.fill", color: .indigo, url: URL(string: "https://www.dailymotion.com")!)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Button {
                            showHelp = true
                        } label: {
                            Label("Help", systemImage: "info.circle")
                                .font(.subheadline.weight(.medium))
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            Image(systemName: "waveform")
                                .foregroundStyle(.cyan)
                            Text("Ashdgk Downloader")
                                .font(.headline.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        ShareLink(item: URL(string: "https://github.com/repukeel/AshdgkDownloader")!) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)

                    HStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.gray)
                            TextField("Search Google or type a URL", text: $queryText)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.go)
                                .onSubmit { openQuery() }

                            Button {
                                if let pasted = UIPasteboard.general.string {
                                    queryText = pasted
                                }
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .foregroundStyle(.white)
                                    .padding(8)
                                    .background(Color.cyan.opacity(0.35))
                                    .clipShape(Circle())
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(white: 0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                        Button {
                            openQuery()
                        } label: {
                            Image(systemName: "arrow.right")
                                .font(.headline)
                                .foregroundStyle(.cyan)
                                .frame(width: 44, height: 44)
                                .background(Color(white: 0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    .padding(.horizontal)

                    HStack(spacing: 12) {
                        Button {
                            nav.activeBrowserURL = URL(string: "https://m.youtube.com")
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "play.rectangle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.red)
                                Text("YouTube")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color(white: 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }

                        Button {
                            nav.activeBrowserURL = URL(string: "https://m.youtube.com/feed/trending")
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "flame.fill")
                                    .font(.title2)
                                    .foregroundStyle(.orange)
                                Text("Trending")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color(white: 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    .padding(.horizontal)

                    if !downloadManager.activeDownloads.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Active Downloads")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.gray)
                            ForEach(downloadManager.activeDownloads) { task in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(task.title).font(.subheadline).lineLimit(1)
                                        Spacer()
                                        downloadStatusBadge(task.state)
                                    }
                                    ProgressView(value: task.progress).tint(.cyan)
                                    HStack {
                                        Text(ByteCountFormatter.string(fromByteCount: task.bytesReceived, countStyle: .file))
                                            .font(.caption2).foregroundStyle(.gray)
                                        if task.totalBytes > 0 {
                                            Text("/ \(ByteCountFormatter.string(fromByteCount: task.totalBytes, countStyle: .file))")
                                                .font(.caption2).foregroundStyle(.gray)
                                        }
                                        Spacer()
                                        if task.state == .downloading {
                                            Button("Pause") { downloadManager.pauseDownload(id: task.id) }.font(.caption)
                                        } else if task.state == .paused {
                                            Button("Resume") { downloadManager.resumeDownload(id: task.id) }.font(.caption)
                                        }
                                        Button("Remove", role: .destructive) {
                                            downloadManager.cancelDownload(id: task.id)
                                        }.font(.caption)
                                    }
                                }
                                .padding(10)
                                .background(Color(white: 0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        .padding()
                        .background(Color(white: 0.10))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .padding(.horizontal)
                    }

                    VStack(spacing: 0) {
                        ForEach(platforms) { platform in
                            Button {
                                nav.activeBrowserURL = platform.url
                            } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: platform.icon)
                                        .font(.title2)
                                        .foregroundStyle(platform.color)
                                        .frame(width: 32)
                                    Text(platform.name)
                                        .font(.body)
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.blue)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                            }
                            Divider().background(Color(white: 0.2)).padding(.leading, 62)
                        }

                        Button {
                            showDeviceMediaMenu = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .font(.title2)
                                    .foregroundStyle(.teal)
                                    .frame(width: 32)
                                Text("Device Media")
                                    .font(.body)
                                    .foregroundStyle(.white)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.blue)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                        }
                    }
                    .background(Color(white: 0.11))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.horizontal)
                }
                .padding(.bottom, 20)
            }
            .background(Color.black.ignoresSafeArea())
            .confirmationDialog("Import Device Media", isPresented: $showDeviceMediaMenu) {
                Button("Import from Photos") { showPhotoPicker = true }
                Button("Import from Files") { showFileImporter = true }
                Button("Cancel", role: .cancel) {}
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .videos)
            .onChange(of: selectedPhotoItem) { newItem in
                guard let newItem else { return }
                Task { await importPhoto(newItem) }
            }
            .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { result in
                if case .success(let url) = result {
                    Task { await importLocalFile(url) }
                }
            }
            .alert("How to Download", isPresented: $showHelp) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("1. Tap YouTube or any platform, or paste a URL above.\n2. Open the video, song, or file you want.\n3. Tap the Download icon (↓) in the top-right corner.\n4. Choose Video quality, Audio Only (256 kbps MP3), Direct File, or Play in Background.")
            }
            .alert("Ashdgk Downloader", isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }

    private func openQuery() {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
            nav.activeBrowserURL = url
        } else if trimmed.contains(".") && !trimmed.contains(" "), let url = URL(string: "https://\(trimmed)") {
            nav.activeBrowserURL = url
        } else if let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let searchURL = URL(string: "https://www.google.com/search?q=\(encoded)") {
            nav.activeBrowserURL = searchURL
        }
    }

    private func importPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        try? data.write(to: temp)
        _ = try? await LibraryStore.shared.registerDownloadedFile(at: temp, preferredFileName: "Imported Video.mp4", title: "Imported Video")
        statusMessage = "Video imported to Files."
    }

    private func importLocalFile(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension.isEmpty ? "bin" : url.pathExtension)
        try? FileManager.default.copyItem(at: url, to: temp)
        _ = try? await LibraryStore.shared.registerDownloadedFile(
            at: temp,
            preferredFileName: url.lastPathComponent,
            title: url.deletingPathExtension().lastPathComponent
        )
        statusMessage = "Imported to Files."
    }

    @ViewBuilder
    private func downloadStatusBadge(_ state: DownloadTaskItem.State) -> some View {
        switch state {
        case .downloading: Text("Downloading").font(.caption2).foregroundStyle(.cyan)
        case .converting: Text("Converting MP3...").font(.caption2).foregroundStyle(.yellow)
        case .paused: Text("Paused").font(.caption2).foregroundStyle(.orange)
        case .completed: Text("Saved").font(.caption2).foregroundStyle(.green)
        case .failed(let msg): Text(msg).font(.caption2).foregroundStyle(.red).lineLimit(1)
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
