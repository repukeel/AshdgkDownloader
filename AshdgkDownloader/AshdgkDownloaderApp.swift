import SwiftUI

@main
struct AshdgkDownloaderApp: App {
    @ObservedObject private var lockManager = AppLockManager.shared

    var body: some Scene {
        WindowGroup {
            Group {
                if lockManager.isLocked {
                    VStack(spacing: 16) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 48))
                        Text("Ashdgk Downloader is Locked")
                            .font(.headline)
                        Button("Unlock") {
                            lockManager.authenticate()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .onAppear {
                        lockManager.authenticate()
                    }
                } else {
                    MainTabView()
                }
            }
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
        DownloadManager.shared.startDownload(from: targetURL)
    }
}

struct MainTabView: View {
    var body: some View {
        VStack(spacing: 0) {
            TabView {
                DownloaderView()
                    .tabItem { Label("Download", systemImage: "arrow.down.circle.fill") }

                LibraryView()
                    .tabItem { Label("Library", systemImage: "folder.fill") }

                PlaylistsView()
                    .tabItem { Label("Playlists", systemImage: "music.note.list") }

                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
            }
            PlayerBarView()
        }
    }
}
