import SwiftUI

enum FileSortOrder: String, CaseIterable {
    case newest = "Newest First"
    case name = "Name (A–Z)"
    case largest = "Largest Size"
}

struct LibraryView: View {
    @ObservedObject private var store = LibraryStore.shared
    @State private var searchText = ""
    @State private var newFolderName = ""
    @State private var showingNewFolder = false
    @State private var sortOrder: FileSortOrder = .newest
    @State private var statusBanner: String?

    var filteredItems: [MediaItem] {
        let base = store.activeItems().filter {
            searchText.isEmpty || $0.title.localizedCaseInsensitiveContains(searchText)
        }
        switch sortOrder {
        case .newest: return base.sorted { $0.createdAt > $1.createdAt }
        case .name: return base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case .largest: return base.sorted { $0.fileSizeBytes > $1.fileSizeBytes }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button {
                            showingNewFolder = true
                        } label: {
                            Label("Create Folder", systemImage: "folder.badge.plus")
                                .font(.subheadline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)

                        Divider().frame(height: 20)

                        Menu {
                            ForEach(FileSortOrder.allCases, id: \.self) { order in
                                Button(order.rawValue) { sortOrder = order }
                            }
                        } label: {
                            Label("Sort", systemImage: "arrow.up.arrow.down")
                                .font(.subheadline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .listRowBackground(Color.clear)
                }

                Section("Folders") {
                    NavigationLink {
                        TrashView()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "trash")
                                .font(.title3)
                                .foregroundStyle(.blue)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Trash").foregroundStyle(.white)
                                Text("\(store.trashedItems.count) files")
                                    .font(.caption)
                                    .foregroundStyle(.gray)
                            }
                        }
                    }

                    ForEach(store.folders) { folder in
                        NavigationLink {
                            FolderDetailView(folder: folder)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "folder.fill")
                                    .font(.title3)
                                    .foregroundStyle(.cyan)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(folder.name).foregroundStyle(.white)
                                    Text("\(store.activeItems(in: folder.id).count) files")
                                        .font(.caption)
                                        .foregroundStyle(.gray)
                                }
                            }
                        }
                    }
                }

                Section("Files") {
                    if filteredItems.isEmpty {
                        Text("No saved files yet. Download a video or song from Sources.")
                            .foregroundStyle(.gray)
                    } else {
                        ForEach(filteredItems) { item in
                            MediaRowView(item: item) { msg in
                                statusBanner = msg
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
            .searchable(text: $searchText, prompt: "Search")
            .navigationTitle("Files")
            .navigationBarTitleDisplayMode(.inline)
            .alert("New Folder", isPresented: $showingNewFolder) {
                TextField("Folder name", text: $newFolderName)
                Button("Create") {
                    store.createFolder(name: newFolderName)
                    newFolderName = ""
                }
                Button("Cancel", role: .cancel) { newFolderName = "" }
            }
            .alert("Ashdgk Downloader", isPresented: Binding(
                get: { statusBanner != nil },
                set: { if !$0 { statusBanner = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(statusBanner ?? "")
            }
        }
    }
}

struct MediaRowView: View {
    let item: MediaItem
    var onStatus: (String) -> Void
    @ObservedObject private var store = LibraryStore.shared
    @ObservedObject private var player = BackgroundPlayer.shared
    @State private var showingRename = false
    @State private var renameText = ""

    private var metadataLine: String {
        let size = ByteCountFormatter.string(fromByteCount: item.fileSizeBytes, countStyle: .file)
        let dur: String = {
            guard let s = item.durationSeconds, s > 0 else { return "" }
            let mins = Int(s) / 60
            let secs = Int(s) % 60
            return String(format: "%d:%02d", mins, secs)
        }()
        let df = DateFormatter()
        df.dateFormat = "dd-MM-yyyy"
        let dateStr = df.string(from: item.createdAt)
        return [size, dur, dateStr].filter { !$0.isEmpty }.joined(separator: "   ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                player.play(item: item)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(0.25))
                            .frame(width: 42, height: 42)
                        Image(systemName: item.kind == .audio ? "music.note" : "play.fill")
                            .foregroundStyle(.cyan)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(metadataLine)
                            .font(.caption2)
                            .foregroundStyle(.gray)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            Menu {
                Button("Play in Background") {
                    player.play(item: item)
                }
                if item.kind == .video {
                    Button("Convert Video to MP3 (256 kbps)") {
                        Task {
                            do {
                                _ = try await MediaToolsService.shared.extractAudioToMP3(from: item)
                                onStatus("256 kbps MP3 extracted and saved to Files.")
                            } catch {
                                onStatus(error.localizedDescription)
                            }
                        }
                    }
                }
                Button("Rename") {
                    renameText = item.title
                    showingRename = true
                }
                if !store.playlists.isEmpty {
                    Menu("Add to Playlist") {
                        ForEach(store.playlists) { playlist in
                            Button(playlist.name) {
                                store.add(item, to: playlist)
                                onStatus("Added to \(playlist.name).")
                            }
                        }
                    }
                }
                ShareLink(item: item.fileURL) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Button("Move to Trash", role: .destructive) {
                    store.moveToTrash(item)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.gray)
                    .padding(8)
            }
        }
        .alert("Rename File", isPresented: $showingRename) {
            TextField("File name", text: $renameText)
            Button("Save") { store.rename(item, to: renameText) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct FolderDetailView: View {
    let folder: MediaFolder
    @ObservedObject private var store = LibraryStore.shared

    var body: some View {
        List {
            ForEach(store.activeItems(in: folder.id)) { item in
                MediaRowView(item: item) { _ in }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(folder.name)
    }
}

struct TrashView: View {
    @ObservedObject private var store = LibraryStore.shared

    var body: some View {
        List {
            if store.trashedItems.isEmpty {
                Text("Trash is empty.")
                    .foregroundStyle(.gray)
            } else {
                ForEach(store.trashedItems) { item in
                    HStack {
                        Text(item.title).lineLimit(1)
                        Spacer()
                        Button("Restore") { store.restoreFromTrash(item) }
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Trash")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Empty Trash", role: .destructive) {
                    store.emptyTrash()
                }
                .disabled(store.trashedItems.isEmpty)
            }
        }
    }
}
