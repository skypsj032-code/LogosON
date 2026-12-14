import AVFoundation
import AVKit
import MediaPlayer
import SwiftUI
import UIKit

struct MediaItem: Equatable {
    let url: URL
    let title: String
    var date: String = ""
    var thumbnail: URL? = nil
    var isLive = false
    /// nil for live; VOD keys follow the Android resume policy.
    var resumeKey: String? = nil
}

@MainActor
final class PlaybackClock: ObservableObject {
    @Published var position: Double = 0
    @Published var duration: Double = 0
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// One shared AVPlayer for the whole app: tabs, mini bar, full player, lock screen and PiP.
@MainActor
final class Playback: NSObject, ObservableObject {
    static let speeds: [Float] = [0.75, 1, 1.25, 1.5, 2]

    let player = AVPlayer()
    let clock: PlaybackClock
    let fullVideoView: PlayerLayerView
    @Published private(set) var item: MediaItem?
    @Published var expanded = false
    @Published private(set) var isPlaying = false
    @Published private(set) var buffering = false
    @Published private(set) var speed: Float = 1
    @Published private(set) var pipActive = false
    @Published private(set) var resumeRevision = 0

    var title: String? { item?.title }
    var pipSupported: Bool { pip != nil }

    private var pip: AVPictureInPictureController?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var tokens: [NSObjectProtocol] = []
    private let surfaces = NSHashTable<PlayerLayerView>.weakObjects()
    private var lastSave = Date.distantPast
    private var lastInfo = Date.distantPast
    private var artwork: MPMediaItemArtwork?
    private var intendedPlaying = false
    private var pendingStart: Double?

    override init() {
        clock = PlaybackClock()
        fullVideoView = PlayerLayerView()
        super.init()
        fullVideoView.backgroundColor = .black
        fullVideoView.playerLayer.videoGravity = .resizeAspect
        attach(fullVideoView)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        observePlayer()
        observeSystem()
        setupRemoteCommands()
        setupPictureInPicture()
    }

    // MARK: Video surfaces

    func attach(_ view: PlayerLayerView) {
        view.playerLayer.player = player
        surfaces.add(view)
    }

    // MARK: Transport

    func play(_ url: URL, title: String) {
        play(MediaItem(url: url, title: title))
    }

    func play(_ media: MediaItem, at start: Double? = nil) {
        activateSession()
        let same = item?.url == media.url && player.currentItem != nil
        if !same {
            saveResume(force: true)
            let next = AVPlayerItem(url: media.url)
            next.audioTimePitchAlgorithm = .timeDomain
            pendingStart = (start ?? 0) > 0 ? start : nil
            itemObservation = next.observe(\.status, options: [.new]) { [weak self] observed, _ in
                guard let self, observed.status == .readyToPlay else { return }
                Task { @MainActor in self.applyPendingStart() }
            }
            player.replaceCurrentItem(with: next)
            clock.position = 0
            clock.duration = 0
            artwork = nil
            loadArtwork(media.thumbnail)
        }
        item = media
        if same, let start { seek(to: start) }
        intendedPlaying = true
        let rate: Float = media.isLive ? 1 : speed
        player.defaultRate = rate
        player.playImmediately(atRate: rate)
        updateNowPlaying()
    }

    func pause() {
        intendedPlaying = false
        player.pause()
        saveResume(force: true)
    }

    func resume() {
        guard item != nil else { return }
        activateSession()
        if clock.duration > 0, clock.position >= clock.duration - 1 { seek(to: 0) }
        intendedPlaying = true
        player.play()
    }

    func toggle() {
        isPlaying ? pause() : resume()
    }

    func skip(_ delta: Double) {
        guard item != nil, item?.isLive != true else { return }
        seek(to: clock.position + delta)
    }

    func seek(to seconds: Double) {
        var target = max(0, seconds)
        if clock.duration > 1 { target = min(target, clock.duration - 1) }
        clock.position = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600)) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.updateNowPlaying() }
        }
    }

    func setSpeed(_ value: Float) {
        guard item?.isLive != true else { return }
        speed = value
        player.defaultRate = value
        if player.rate > 0 { player.rate = value }
        updateNowPlaying()
    }

    func stop() {
        saveResume(force: true)
        intendedPlaying = false
        if pip?.isPictureInPictureActive == true { pip?.stopPictureInPicture() }
        player.pause()
        player.replaceCurrentItem(with: nil)
        itemObservation = nil
        item = nil
        expanded = false
        clock.position = 0
        clock.duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func togglePictureInPicture() {
        guard let pip else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else {
            pip.startPictureInPicture()
        }
    }

    func savedPosition(for key: String) -> Double? {
        ResumeStore.position(for: key)
    }

    // MARK: Internals

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    private func applyPendingStart() {
        guard let start = pendingStart else { return }
        pendingStart = nil
        seek(to: start)
    }

    private func observePlayer() {
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 2), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        statusObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            guard let self else { return }
            Task { @MainActor in self.syncStatus() }
        }
    }

    private func tick(_ time: CMTime) {
        let seconds = time.seconds
        if seconds.isFinite, pendingStart == nil { clock.position = seconds }
        if item?.isLive != true, let total = player.currentItem?.duration.seconds, total.isFinite, total > 0,
           clock.duration != total {
            clock.duration = total
        }
        saveResume(force: false)
        if Date().timeIntervalSince(lastInfo) > 10 { updateNowPlaying() }
    }

    private func syncStatus() {
        let status = player.timeControlStatus
        isPlaying = status == .playing
        buffering = status == .waitingToPlayAtSpecifiedRate
        if status == .paused { saveResume(force: true) }
        updateNowPlaying()
    }

    private func observeSystem() {
        let center = NotificationCenter.default
        tokens.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            MainActor.assumeIsolated { self?.interruption(type: type, options: options) }
        })
        tokens.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.pause() }
            }
        })
        tokens.append(center.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let ended = (note.object as? AVPlayerItem).map { ObjectIdentifier($0) }
            MainActor.assumeIsolated { self?.finished(ended) }
        })
        tokens.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.enteredBackground() }
        })
        tokens.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.enteringForeground() }
        })
    }

    private func interruption(type: UInt?, options: UInt?) {
        guard let type, let kind = AVAudioSession.InterruptionType(rawValue: type) else { return }
        switch kind {
        case .began:
            saveResume(force: true)
            updateNowPlaying()
        case .ended:
            let flags = AVAudioSession.InterruptionOptions(rawValue: options ?? 0)
            if flags.contains(.shouldResume), intendedPlaying, item != nil {
                activateSession()
                player.play()
            }
        @unknown default:
            break
        }
    }

    private func finished(_ ended: ObjectIdentifier?) {
        guard let ended, let current = player.currentItem, ObjectIdentifier(current) == ended else { return }
        intendedPlaying = false
        if let key = item?.resumeKey {
            ResumeStore.clear(key)
            resumeRevision += 1
        }
        updateNowPlaying()
    }

    /// Video layers would pause playback in the background, so detach them unless PiP is showing.
    private func enteredBackground() {
        if pipActive || pip?.isPictureInPictureActive == true { return }
        for view in surfaces.allObjects { view.playerLayer.player = nil }
    }

    private func enteringForeground() {
        for view in surfaces.allObjects where view.playerLayer.player == nil {
            view.playerLayer.player = player
        }
    }

    private func saveResume(force: Bool) {
        guard let item, !item.isLive, let key = item.resumeKey, player.currentItem != nil, pendingStart == nil else { return }
        if !force, Date().timeIntervalSince(lastSave) < 5 { return }
        lastSave = Date()
        let before = ResumeStore.position(for: key)
        ResumeStore.record(key, position: clock.position, duration: clock.duration)
        let after = ResumeStore.position(for: key)
        if before != after, force || before == nil || after == nil { resumeRevision += 1 }
    }

    // MARK: Lock screen

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.toggle() }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: 15)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.skip(15) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: 15)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            guard let self else { return .commandFailed }
            Task { @MainActor in self.skip(-15) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let change = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = change.positionTime
            Task { @MainActor in self.seek(to: target) }
            return .success
        }
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
    }

    private func updateNowPlaying() {
        lastInfo = Date()
        let center = MPRemoteCommandCenter.shared()
        let vod = item != nil && item?.isLive == false
        center.changePlaybackPositionCommand.isEnabled = vod
        center.skipForwardCommand.isEnabled = vod
        center.skipBackwardCommand.isEnabled = vod
        guard let item else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: "로고스박스",
            MPNowPlayingInfoPropertyIsLiveStream: item.isLive,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: clock.position,
            MPNowPlayingInfoPropertyPlaybackRate: player.rate > 0 ? Double(player.rate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(item.isLive ? 1 : speed),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if clock.duration > 0, !item.isLive { info[MPMediaItemPropertyPlaybackDuration] = clock.duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(_ url: URL?) {
        guard let url else { return }
        Task { [weak self] in
            guard let result = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: result.0) else { return }
            let art = Playback.makeArtwork(image)
            guard let self, self.item?.thumbnail == url else { return }
            self.artwork = art
            self.updateNowPlaying()
        }
    }

    nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func setupPictureInPicture() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let made: AVPictureInPictureController? = AVPictureInPictureController(playerLayer: fullVideoView.playerLayer)
        made?.canStartPictureInPictureAutomaticallyFromInline = true
        made?.delegate = self
        pip = made
    }
}

extension Playback: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { self.pipActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { self.pipActive = false }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        MainActor.assumeIsolated { self.pipActive = false }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated { self.expanded = true }
        completionHandler(true)
    }
}
