import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class BackgroundPlayer: ObservableObject {
    @Published var currentTitle: String = ""
    @Published var currentArtist: String = "Ashdgk Downloader"
    @Published var isPlaying: Bool = false
    @Published var playbackRate: Float = 1.0
    @Published var volume: Float = 1.0 {
        didSet { player.volume = volume }
    }
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isVideo: Bool = false
    @Published var queue: [MediaItem] = []
    @Published var currentIndex: Int?

    let player: AVPlayer = {
        let p = AVPlayer()
        p.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        p.preventsDisplaySleepDuringVideoPlayback = true
        return p
    }()

    static let shared = BackgroundPlayer()
    private var timeObserver: Any?
    private var endObserver: Any?
    private var interruptionObserver: Any?
    private var routeChangeObserver: Any?
    private var wasPlayingBeforeInterruption = false

    private init() {
        activateAudioSession()
        configureRemoteCommands()
        observeTime()
        observeAudioSessionEvents()
    }

    func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    func play(item: MediaItem, inQueue items: [MediaItem]? = nil) {
        let resolvedQueue = items ?? LibraryStore.shared.allPlayableItems
        if let idx = resolvedQueue.firstIndex(where: { $0.id == item.id }) {
            queue = resolvedQueue
            currentIndex = idx
        } else {
            queue = [item]
            currentIndex = 0
        }
        play(
            url: item.fileURL,
            title: item.title,
            artist: item.artist ?? "Ashdgk Downloader",
            isVideo: item.kind == .video
        )
    }

    func play(url: URL, title: String, artist: String = "Ashdgk Downloader", isVideo: Bool = false) {
        activateAudioSession()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        let playerItem = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: playerItem)
        currentTitle = title
        currentArtist = artist
        self.isVideo = isVideo
        player.volume = volume
        player.play()
        player.rate = playbackRate
        isPlaying = true

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.playNext()
            }
        }
        updateNowPlayingInfo()
    }

    func togglePlayPause() {
        activateAudioSession()
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            player.play()
            player.rate = playbackRate
            isPlaying = true
        }
        updateNowPlayingInfo()
    }

    func playNext() {
        guard !queue.isEmpty else {
            isPlaying = false
            updateNowPlayingInfo()
            return
        }
        let nextIdx = ((currentIndex ?? -1) + 1) % queue.count
        currentIndex = nextIdx
        let item = queue[nextIdx]
        play(url: item.fileURL, title: item.title, artist: item.artist ?? "Ashdgk Downloader", isVideo: item.kind == .video)
    }

    func playPrevious() {
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        let prevIdx = ((currentIndex ?? 0) - 1 + queue.count) % queue.count
        currentIndex = prevIdx
        let item = queue[prevIdx]
        play(url: item.fileURL, title: item.title, artist: item.artist ?? "Ashdgk Downloader", isVideo: item.kind == .video)
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player.rate = rate
        }
        updateNowPlayingInfo()
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, duration > 0 ? duration : seconds))
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.currentTime = clamped
                self?.updateNowPlayingInfo()
            }
        }
    }

    func skip(by seconds: Double) {
        seek(to: max(0, currentTime + seconds))
    }

    private func observeTime() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = CMTimeGetSeconds(time)
                if let item = self.player.currentItem {
                    let dur = CMTimeGetSeconds(item.duration)
                    self.duration = dur.isFinite ? dur : 0
                }
                self.updateNowPlayingInfo()
            }
        }
    }

    private func observeAudioSessionEvents() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
            let optionsVal = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsVal)

            Task { @MainActor in
                guard let self else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.isPlaying
                    self.player.pause()
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                case .ended:
                    if options.contains(.shouldResume) && self.wasPlayingBeforeInterruption {
                        self.activateAudioSession()
                        self.player.play()
                        self.player.rate = self.playbackRate
                        self.isPlaying = true
                        self.updateNowPlayingInfo()
                    }
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let reasonVal = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonVal),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                self?.player.pause()
                self?.isPlaying = false
                self?.updateNowPlayingInfo()
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == false { self?.togglePlayPause() }
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == true { self?.togglePlayPause() }
            }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playNext() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.playPrevious() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: 15) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: -15) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: currentTitle,
            MPMediaItemPropertyArtist: currentArtist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0
        ]
    }
}
