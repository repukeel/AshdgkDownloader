import SwiftUI
import AVKit
import AVFoundation
import WebKit

struct PlaylistsView: View {
    @ObservedObject private var store = LibraryStore.shared
    @State private var newName = ""
    @State private var showingCreate = false

    var body: some View {
        NavigationStack {
            List {
                if store.playlists.isEmpty {
                    Text("No playlists yet. Tap + to create one.")
                        .foregroundStyle(.gray)
                } else {
                    ForEach(store.playlists) { playlist in
                        NavigationLink(playlist.name) {
                            List {
                                ForEach(store.items.filter { playlist.itemIDs.contains($0.id) && !$0.isTrashed }) { item in
                                    MediaRowView(item: item) { _ in }
                                }
                            }
                            .scrollContentBackground(.hidden)
                            .background(Color.black.ignoresSafeArea())
                            .navigationTitle(playlist.name)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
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

struct BackgroundSafeVideoView: UIViewRepresentable {
    let player: AVPlayer

    func makeCoordinator() -> Coordinator { Coordinator(player: player) }

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        context.coordinator.playerLayer = view.playerLayer
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        if UIApplication.shared.applicationState != .background {
            uiView.playerLayer.player = player
        }
    }

    final class PlayerContainerUIView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    final class Coordinator: NSObject {
        let player: AVPlayer
        weak var playerLayer: AVPlayerLayer?
        private var bgObserver: Any?
        private var fgObserver: Any?

        init(player: AVPlayer) {
            self.player = player
            super.init()
            bgObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.playerLayer?.player = nil
            }
            fgObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.playerLayer?.player = self.player
            }
        }

        deinit {
            if let bgObserver { NotificationCenter.default.removeObserver(bgObserver) }
            if let fgObserver { NotificationCenter.default.removeObserver(fgObserver) }
        }
    }
}

struct PlayerBarView: View {
    @ObservedObject private var player = BackgroundPlayer.shared
    @State private var showFullPlayer = false

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.cyan.opacity(0.2))
                        .frame(width: 36, height: 36)
                    Image(systemName: player.isPlaying ? "waveform" : "music.note")
                        .foregroundStyle(.cyan)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(player.currentTitle.isEmpty ? "Not Playing" : player.currentTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(player.currentTitle.isEmpty ? "Tap any song or video to play" : (player.isPlaying ? "Playing in Background" : "Paused"))
                        .font(.caption2)
                        .foregroundStyle(player.currentTitle.isEmpty ? .gray : .cyan)
                }
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !player.currentTitle.isEmpty {
                    showFullPlayer = true
                }
            }

            Button {
                player.togglePlayPause()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 32, height: 32)
            }
            .disabled(player.currentTitle.isEmpty)

            Button {
                player.playNext()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.body)
                    .frame(width: 32, height: 32)
            }
            .disabled(player.queue.isEmpty)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(white: 0.12))
        .overlay(Divider().background(Color(white: 0.22)), alignment: .top)
        .sheet(isPresented: $showFullPlayer) {
            FullPlayerView()
        }
    }
}

struct FullPlayerView: View {
    @ObservedObject private var player = BackgroundPlayer.shared
    @Environment(\.dismiss) private var dismiss
    @State private var isDragging = false
    @State private var dragTime: Double = 0

    var body: some View {
        VStack(spacing: 20) {
            Capsule()
                .fill(Color.gray.opacity(0.5))
                .frame(width: 40, height: 5)
                .padding(.top, 8)

            if player.isVideo {
                BackgroundSafeVideoView(player: player.player)
                    .frame(height: 240)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(LinearGradient(colors: [Color(white: 0.16), Color(white: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(height: 240)
                    Image(systemName: "music.note.list")
                        .font(.system(size: 72))
                        .foregroundStyle(.cyan)
                }
            }

            VStack(spacing: 4) {
                Text(player.currentTitle)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(player.currentArtist)
                    .font(.subheadline)
                    .foregroundStyle(.gray)
            }

            VStack(spacing: 6) {
                Slider(
                    value: Binding(
                        get: { isDragging ? dragTime : player.currentTime },
                        set: { newVal in
                            isDragging = true
                            dragTime = newVal
                        }
                    ),
                    in: 0...max(player.duration, 1),
                    onEditingChanged: { editing in
                        if !editing {
                            player.seek(to: dragTime)
                            isDragging = false
                        }
                    }
                )
                .tint(.cyan)

                HStack {
                    Text(formatTime(isDragging ? dragTime : player.currentTime))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.gray)
                    Spacer()
                    Text(formatTime(player.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.gray)
                }
            }

            HStack(spacing: 28) {
                Button { player.playPrevious() } label: {
                    Image(systemName: "backward.end.fill").font(.title2)
                }
                Button { player.skip(by: -15) } label: {
                    Image(systemName: "gobackward.15").font(.title2)
                }
                Button { player.togglePlayPause() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 62))
                        .foregroundStyle(.cyan)
                }
                Button { player.skip(by: 15) } label: {
                    Image(systemName: "goforward.15").font(.title2)
                }
                Button { player.playNext() } label: {
                    Image(systemName: "forward.end.fill").font(.title2)
                }
            }
            .foregroundStyle(.white)

            HStack(spacing: 12) {
                Image(systemName: "speaker.fill").foregroundStyle(.gray)
                Slider(value: $player.volume, in: 0...1).tint(.cyan)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.gray)
            }

            HStack(spacing: 10) {
                ForEach([Float(0.5), 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                    Button("\(rate, specifier: "%.2g")x") {
                        player.setRate(rate)
                    }
                    .buttonStyle(.bordered)
                    .tint(player.playbackRate == rate ? .cyan : .gray)
                }
            }

            Spacer()
        }
        .padding()
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

struct SettingsView: View {
    @ObservedObject private var lockManager = AppLockManager.shared
    @State private var clearedBanner = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Security") {
                    Toggle("Lock App with Face ID / Passcode", isOn: $lockManager.isLockEnabled)
                }

                Section("Browser") {
                    Button("Clear Browser Cache & Cookies", role: .destructive) {
                        WKWebsiteDataStore.default().removeData(
                            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                            modifiedSince: .distantPast
                        ) {
                            clearedBanner = true
                        }
                    }
                }

                Section("About") {
                    LabeledContent("App Name", value: "Ashdgk Downloader")
                    LabeledContent("Edition", value: "Free • Ad-Free")
                    LabeledContent("Audio Export", value: "MP3 256 kbps + ID3 Tags")
                    LabeledContent("Background Audio", value: "Enabled")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("More")
            .alert("Browser Data Cleared", isPresented: $clearedBanner) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Cookies and website cache have been cleared.")
            }
        }
    }
}
