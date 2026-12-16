import SwiftUI
import WebKit

struct BrowserSheetView: View {
    let initialURL: URL
    var onClose: () -> Void
    @StateObject private var model = WebBrowserModel()
    @State private var showingDownloadSheet = false
    @State private var showingExtraQualities = false
    @State private var extractedMedia: ExtractedMedia?
    @State private var isExtracting = false
    @State private var alertMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 12) {
                    Button { onClose() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    Button { model.goBack() } label: {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .disabled(!model.canGoBack)
                    .opacity(model.canGoBack ? 1 : 0.4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(white: 0.14))
                .clipShape(Capsule())

                HStack(spacing: 6) {
                    Text(model.currentURLString)
                        .font(.subheadline)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(.white)
                    Spacer(minLength: 4)
                    Button { model.reload() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(white: 0.14))
                .clipShape(RoundedRectangle(cornerRadius: 18))

                HStack(spacing: 12) {
                    Button { model.goForward() } label: {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .disabled(!model.canGoForward)
                    .opacity(model.canGoForward ? 1 : 0.4)

                    Button {
                        Task { await detectAndShowOptions() }
                    } label: {
                        if isExtracting {
                            ProgressView().tint(.white).scaleEffect(0.8)
                        } else {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(white: 0.14))
                .clipShape(Capsule())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.black)

            if model.isLoading {
                ProgressView(value: model.estimatedProgress)
                    .tint(.blue)
            }

            WebViewContainer(model: model, initialURL: initialURL)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingDownloadSheet) {
            if let media = extractedMedia {
                DownloadOptionsSheet(
                    media: media,
                    pageURL: model.currentURL ?? initialURL,
                    showExtraQualities: $showingExtraQualities,
                    onDownload: { stream in
                        DownloadManager.shared.startDownload(
                            from: stream.url,
                            customTitle: media.title,
                            fileExtension: stream.isAudioOnly ? "mp3" : stream.fileExtension,
                            convertToMP3: stream.isAudioOnly
                        )
                        showingDownloadSheet = false
                        alertMessage = stream.isAudioOnly
                            ? "Downloading & converting to 256 kbps MP3: \(media.title)"
                            : "Started downloading: \(media.title)"
                    },
                    onDownloadDirectURL: { directURL in
                        DownloadManager.shared.startDownload(
                            from: directURL,
                            customTitle: media.title
                        )
                        showingDownloadSheet = false
                        alertMessage = "Started direct download: \(media.title)"
                    },
                    onPlayBackground: { stream in
                        BackgroundPlayer.shared.play(
                            url: stream.url,
                            title: media.title,
                            isVideo: !stream.isAudioOnly
                        )
                        showingDownloadSheet = false
                    }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .alert("Ashdgk Downloader", isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func detectAndShowOptions() async {
        guard let url = model.currentURL else { return }
        isExtracting = true
        await model.scanDOMMedia()
        let media = await MediaExtractor.shared.extract(
            from: url,
            sniffedURLs: model.sniffedMediaURLs,
            pageTitle: model.pageTitle
        )
        isExtracting = false

        if let media, !media.streams.isEmpty {
            extractedMedia = media
        } else {
            let title = model.pageTitle.isEmpty ? url.lastPathComponent : model.pageTitle
            extractedMedia = ExtractedMedia(title: title, streams: [])
        }
        showingExtraQualities = false
        showingDownloadSheet = true
    }
}

struct DownloadOptionsSheet: View {
    let media: ExtractedMedia
    let pageURL: URL
    @Binding var showExtraQualities: Bool
    let onDownload: (ExtractedStream) -> Void
    let onDownloadDirectURL: (URL) -> Void
    let onPlayBackground: (ExtractedStream) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text("DOWNLOAD")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.gray)
                Text(media.title)
                    .font(.subheadline)
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .padding(.vertical, 14)
            .padding(.horizontal)

            Divider().background(Color(white: 0.22))

            ScrollView {
                VStack(spacing: 0) {
                    if media.streams.isEmpty {
                        optionRow(icon: "arrow.down.doc", title: "Download File / Link Directly") {
                            onDownloadDirectURL(pageURL)
                        }
                    } else if showExtraQualities {
                        ForEach(media.streams) { stream in
                            optionRow(
                                icon: stream.isAudioOnly ? "waveform" : "video",
                                title: stream.isAudioOnly ? "\(stream.label) • MP3 256k" : stream.label
                            ) {
                                onDownload(stream)
                            }
                            Divider().background(Color(white: 0.2))
                        }
                    } else {
                        if let video = media.primaryVideo {
                            optionRow(icon: "video", title: video.label) {
                                onDownload(video)
                            }
                            Divider().background(Color(white: 0.2))
                        }

                        if let audio = media.primaryAudio {
                            optionRow(icon: "waveform", title: "Audio Only (MP3 256 kbps)") {
                                onDownload(audio)
                            }
                            Divider().background(Color(white: 0.2))
                        }

                        if let bgStream = media.primaryVideo ?? media.primaryAudio {
                            optionRow(icon: "iphone.and.arrow.forward", title: "Play In Background") {
                                onPlayBackground(bgStream)
                            }
                            Divider().background(Color(white: 0.2))
                        }

                        optionRow(icon: "arrow.down.doc", title: "Download Page / Direct File") {
                            onDownloadDirectURL(pageURL)
                        }
                        Divider().background(Color(white: 0.2))

                        optionRow(icon: "ellipsis.circle", title: "Extra Qualities") {
                            withAnimation { showExtraQualities = true }
                        }
                    }
                }
            }

            Divider().background(Color(white: 0.22))

            Button {
                dismiss()
            } label: {
                Text("Cancel")
                    .font(.headline)
                    .foregroundStyle(.blue)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
        }
        .background(Color(white: 0.11).ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func optionRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title3)
                    .frame(width: 28)
                    .foregroundStyle(.white)
                Text(title)
                    .font(.body)
                    .foregroundStyle(.white)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }
}

@MainActor
final class WebBrowserModel: NSObject, ObservableObject {
    @Published var currentURL: URL?
    @Published var currentURLString: String = ""
    @Published var pageTitle: String = ""
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var estimatedProgress: Double = 0
    @Published var sniffedMediaURLs: [URL] = []

    weak var webView: WKWebView?

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }

    func scanDOMMedia() async {
        guard let webView else { return }
        let js = """
        (function() {
            var urls = [];
            document.querySelectorAll('video, audio, source').forEach(function(el) {
                if (el.currentSrc) urls.push(el.currentSrc);
                if (el.src) urls.push(el.src);
            });
            var og = document.querySelector('meta[property="og:video"], meta[property="og:video:secure_url"]');
            if (og && og.content) urls.push(og.content);
            return urls;
        })();
        """
        if let found = try? await webView.evaluateJavaScript(js) as? [String] {
            for s in found {
                if let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? "") {
                    if !sniffedMediaURLs.contains(u) {
                        sniffedMediaURLs.append(u)
                    }
                }
            }
        }
    }
}

struct WebViewContainer: UIViewRepresentable {
    @ObservedObject var model: WebBrowserModel
    let initialURL: URL

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> WKWebView {
        BackgroundPlayer.shared.activateAudioSession()

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let scriptSource = """
        (function() {
            try {
                Object.defineProperty(document, 'hidden', { get: function() { return false; } });
                Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; } });
                window.addEventListener('visibilitychange', function(e) { e.stopImmediatePropagation(); }, true);
            } catch(e) {}

            function report(u) {
                if (!u || typeof u !== 'string') return;
                if (u.startsWith('http') && (u.includes('.mp4') || u.includes('.m4a') || u.includes('.mp3') || u.includes('.m3u8') || u.includes('videoplayback') || u.includes('mime=video') || u.includes('mime=audio'))) {
                    window.webkit.messageHandlers.mediaSniffer.postMessage(u);
                }
            }
            var origFetch = window.fetch;
            window.fetch = function() {
                try { report(typeof arguments[0] === 'string' ? arguments[0] : arguments[0].url); } catch(e) {}
                return origFetch.apply(this, arguments);
            };
            var origOpen = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(method, url) {
                try { report(url); } catch(e) {}
                return origOpen.apply(this, arguments);
            };
            document.addEventListener('play', function() {
                try { window.webkit.messageHandlers.mediaPlayed.postMessage('play'); } catch(e) {}
            }, true);
        })();
        """
        let userScript = WKUserScript(source: scriptSource, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        config.userContentController.addUserScript(userScript)
        config.userContentController.add(context.coordinator, name: "mediaSniffer")
        config.userContentController.add(context.coordinator, name: "mediaPlayed")

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        wv.load(URLRequest(url: initialURL))
        model.webView = wv
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let model: WebBrowserModel
        init(model: WebBrowserModel) { self.model = model }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "mediaPlayed" {
                Task { @MainActor in
                    BackgroundPlayer.shared.activateAudioSession()
                }
                return
            }
            guard message.name == "mediaSniffer",
                  let s = message.body as? String,
                  let u = URL(string: s) else { return }
            Task { @MainActor in
                if !self.model.sniffedMediaURLs.contains(u) {
                    self.model.sniffedMediaURLs.append(u)
                }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in
                model.isLoading = true
                model.sniffedMediaURLs.removeAll()
                sync(webView)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                model.isLoading = false
                sync(webView)
            }
        }

        @MainActor
        private func sync(_ webView: WKWebView) {
            model.currentURL = webView.url
            model.currentURLString = webView.url?.absoluteString ?? ""
            model.pageTitle = webView.title ?? ""
            model.canGoBack = webView.canGoBack
            model.canGoForward = webView.canGoForward
            model.estimatedProgress = webView.estimatedProgress
        }
    }
}
