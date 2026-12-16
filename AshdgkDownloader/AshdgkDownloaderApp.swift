import SwiftUI

@MainActor
final class AppNavigationState: ObservableObject {
    static let shared = AppNavigationState()
    @Published var activeBrowserURL: URL?
}

@main
struct AshdgkDownloaderApp: App {
    @ObservedObject private var lockManager = AppLockManager.shared

    init() {
        BackgroundPlayer.shared.activateAudioSession()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if lockManager.isLocked {
                    VStack(spacing: 16) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 48))
                            .foregroundStyle(.cyan)
                        Text("Ashdgk Downloader is Locked")
                            .font(.headline)
                        Button("Unlock") {
                            lockManager.authenticate()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.ignoresSafeArea())
                    .onAppear {
                        lockManager.authenticate()
                    }
                } else {
                    MainTabView()
                }
            }
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                handleIncomingURL(url)
            }
        }
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme == "ashdgk",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let raw = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let targetURL = URL(string: raw) else { return }
        Task {
            if let media = await MediaExtractor.shared.extract(from: targetURL),
               let best = media.primaryVideo ?? media.primaryAudio {
                DownloadManager.shared.startDownload(
                    from: best.url,
                    customTitle: media.title,
                    fileExtension: best.isAudioOnly ? "mp3" : best.fileExtension,
                    convertToMP3: best.isAudioOnly
                )
            } else {
                DownloadManager.shared.startDownload(from: targetURL)
            }
        }
    }
}

struct MainTabView: View {
    @ObservedObject private var nav = AppNavigationState.shared

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                TabView {
                    SourcesView()
                        .tabItem { Label("Sources", systemImage: "icloud.and.arrow.down") }

                    LibraryView()
                        .tabItem { Label("Files", systemImage: "music.note.list") }

                    PlaylistsView()
                        .tabItem { Label("Playlists", systemImage: "play.square.stack") }

                    SettingsView()
                        .tabItem { Label("More", systemImage: "ellipsis.circle") }
                }

                if let url = nav.activeBrowserURL {
                    BrowserSheetView(initialURL: url) {
                        nav.activeBrowserURL = nil
                    }
                    .transition(.move(edge: .bottom))
                    .zIndex(10)
                }
            }

            PlayerBarView()
        }
        .tint(.cyan)
        .background(Color.black.ignoresSafeArea())
    }
}
