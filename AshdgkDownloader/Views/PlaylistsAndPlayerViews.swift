import SwiftUI
import AVKit

struct PlaylistsView: View {
    @ObservedObject private var store = LibraryStore.shared
    @State private var newName = ""
    @State private var showingCreate = false

    var body: some View {
        NavigationStack {
            List {
                if store.playlists.isEmpty {
                    Text("No playlists yet. Tap + to create one.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.playlists) { playlist in
                        NavigationLink(playlist.name) {
                            List {
                                ForEach(store.items.filter { playlist.itemIDs.contains($0.id) && !$0.isTrashed }) { item in
                                    MediaRowView(item: item) { _ in }
                                }
                            }
                            .navigationTitle(playlist.name)
                        }
                    }
                }
            }
            .navigationTitle("Playlists")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingCreate = true } label: { Image(systemName: "plus") }
                }
            }
            .alert("New Playlist", isPresented: $showingCreate) {
                TextField("Playlist name", text: $newName)
                Button("Create") {
                    store.createPlaylist(name: newName)
                    newName = ""
                }
                Button("Cancel", role: .cancel) { newName = "" }
            }
        }
    }
}

struct PlayerBarView: View {
    @ObservedObject private var player = BackgroundPlayer.shared
    @State private var showFullPlayer = false

    var body: some View {
        if !player.currentTitle.isEmpty {
            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text(player.currentTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("Background Play Active")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { player.skip(by: -15) } label: { Image(systemName: "gobackward.15") }
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                }
                Button { player.skip(by: 15) } label: { Image(systemName: "goforward.15") }
                Button { showFullPlayer = true } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
            .sheet(isPresented: $showFullPlayer) {
                VStack(spacing: 16) {
                    VideoPlayer(player: player.player)
                        .frame(maxHeight: 340)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                    Text(player.currentTitle)
                        .font(.headline)

                    HStack(spacing: 20) {
                        ForEach([Float(0.5), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                            Button("\(rate, specifier: "%.2g")x") {
                                player.setRate(rate)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding()
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var lockManager = AppLockManager.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("Security") {
                    Toggle("Lock App with Face ID / Passcode", isOn: $lockManager.isLockEnabled)
                }

                Section("About") {
                    LabeledContent("App Name", value: "Ashdgk Downloader")
                    LabeledContent("Edition", value: "Free • Ad-Free")
                    LabeledContent("Background Audio", value: "Enabled")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
