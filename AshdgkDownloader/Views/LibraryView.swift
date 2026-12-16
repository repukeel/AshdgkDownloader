import SwiftUI

struct LibraryView: View {
    @ObservedObject private var store = LibraryStore.shared
    @ObservedObject private var player = BackgroundPlayer.shared
    @State private var searchText = ""
    @State private var newFolderName = ""
    @State private var showingNewFolder = false
    @State private var statusBanner: String?

    var filteredItems: [MediaItem] {
        let active = store.activeItems()
        guard !searchText.isEmpty else { return active }
        return active.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !store.folders.isEmpty {
                    Section("Folders") {
                        ForEach(store.folders) { folder in
                            NavigationLink {
                                FolderDetailView(folder: folder)
                            } label: {
                                Label(folder.name, systemImage: "folder")
                            }
                        }
                    }
                }

                Section("Saved Media") {
                    if filteredItems.isEmpty {
                        Text("No saved files yet. Download a stream or import via Share Sheet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredItems) { item in
                            MediaRowView(item: item) { msg in
                                statusBanner = msg
                            }
                        }
                    }
                }

                if !store.trashedItems.isEmpty {
                    Section("Trash (40-Day Retention)") {
                        NavigationLink("Trash (\(store.trashedItems.count))") {
                            TrashView()
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search files")
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingNewFolder = true
                    } label: {
                        Image(systemName: "folder.badge.plus")
                    }
                }
            }
            .alert("New Folder", isPresented: $showingNewFolder) {
                TextField("Folder name", text: $newFolderName)
                Button("Create") {
                    store.createFolder(name: newFolderName)
                    newFolderName = ""
                }
                Button("Cancel", role: .cancel) { newFolderName = "" }
            }
            .alert("Notice", isPresented: Binding(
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

    var body: some View {
        Button {
            player.play(item: item)
        } label: {
            HStack {
                Image(systemName: item.kind == .audio ? "music.note" : "play.rectangle.fill")
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(ByteCountFormatter.string(fromByteCount: item.fileSizeBytes, countStyle: .file))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .contextMenu {
            if item.kind == .video {
                Button("Convert Video to Audio (.m4a)") {
                    Task {
                        do {
                            _ = try await MediaToolsService.shared.extractAudioToM4A(from: item)
                            onStatus("Audio extracted and saved to Library.")
                        } catch {
                            onStatus(error.localizedDescription)
                        }
                    }
                }
            }
            Button("Move to Trash", role: .destructive) {
                store.moveToTrash(item)
            }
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
        .navigationTitle(folder.name)
    }
}

struct TrashView: View {
    @ObservedObject private var store = LibraryStore.shared

    var body: some View {
        List {
            ForEach(store.trashedItems) { item in
                HStack {
                    Text(item.title)
                    Spacer()
                    Button("Restore") { store.restoreFromTrash(item) }
                        .buttonStyle(.bordered)
                }
            }
        }
        .navigationTitle("Trash")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Empty Trash", role: .destructive) {
                    store.emptyTrash()
                }
            }
        }
    }
}
