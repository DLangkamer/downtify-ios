import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class PlayerManager: ObservableObject {
    @Published private(set) var queue: [Track] = []
    @Published private(set) var index = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var errorMessage: String?

    var current: Track? { queue.indices.contains(index) ? queue[index] : nil }

    /// Devolve a URL (e cabeçalhos) para tocar uma faixa: arquivo offline ou stream do servidor.
    var sourceProvider: ((Track) -> (URL, [String: String])?)?
    var onHalfPlayed: ((Track, String) -> Void)?
    var onTrackStarted: ((Track) -> Void)?
    /// Ganho em dB (normalização). O AVPlayer só reduz volume, então ganhos positivos são ignorados.
    var loudnessProvider: ((Track) async -> Double?)?
    var artworkProvider: ((Track) async -> UIImage?)?

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var rateObservation: NSKeyValueObservation?
    private var playId = UUID().uuidString
    private var reported = false
    private var artwork: MPMediaItemArtwork?

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        configureAudioSession()

        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            let secs = time.seconds
            Task { @MainActor in self?.tick(secs) }
        }

        rateObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] p, _ in
            let playing = p.timeControlStatus != .paused
            Task { @MainActor in
                self?.isPlaying = playing
                self?.updateNowPlaying()
            }
        }

        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.next(auto: true) }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor in
                guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
                if type == .ended, let optValue, AVAudioSession.InterruptionOptions(rawValue: optValue).contains(.shouldResume) {
                    self?.resume()
                }
            }
        }
        setupRemoteCommands()
    }

    // MARK: Controles

    func play(_ tracks: [Track], startAt: Int = 0) {
        guard !tracks.isEmpty, tracks.indices.contains(startAt) else { return }
        queue = tracks
        index = startAt
        loadCurrent()
    }

    func playShuffled(_ tracks: [Track]) {
        play(tracks.shuffled(), startAt: 0)
    }

    func enqueueNext(_ track: Track) {
        if queue.isEmpty { play([track]); return }
        queue.insert(track, at: min(index + 1, queue.count))
    }

    func jump(to i: Int) {
        guard queue.indices.contains(i) else { return }
        index = i
        loadCurrent()
    }

    func removeFromQueue(at i: Int) {
        guard queue.indices.contains(i), i != index else { return }
        queue.remove(at: i)
        if i < index { index -= 1 }
    }

    func togglePlay() { isPlaying ? pause() : resume() }

    func resume() {
        try? AVAudioSession.sharedInstance().setActive(true)
        player.play()
    }

    func pause() { player.pause() }

    func next(auto: Bool = false) {
        if index + 1 < queue.count {
            index += 1
            loadCurrent()
        } else if auto {
            pause()
            seek(to: 0)
        }
    }

    func previous() {
        if position > 3 || index == 0 { seek(to: 0); return }
        index -= 1
        loadCurrent()
    }

    func seek(to seconds: Double) {
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
        position = max(0, seconds)
        updateNowPlaying()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        queue = []
        index = 0
        position = 0
        duration = 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: Interno

    private func configureAudioSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .default, options: [])
        try? s.setActive(true)
    }

    private func loadCurrent() {
        guard let track = current else { return }
        errorMessage = nil
        guard let (url, headers) = sourceProvider?(track) else {
            errorMessage = "Sem conexão com o servidor."
            return
        }
        let asset: AVURLAsset
        if headers.isEmpty {
            asset = AVURLAsset(url: url)
        } else {
            asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        }
        let item = AVPlayerItem(asset: asset)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            if item.status == .failed {
                let msg = item.error?.localizedDescription ?? "erro desconhecido"
                Task { @MainActor in self?.handleFailure(msg) }
            } else if item.status == .readyToPlay {
                let d = item.duration.seconds
                Task { @MainActor in
                    if d.isFinite, d > 0 { self?.duration = d }
                    self?.updateNowPlaying()
                }
            }
        }
        player.replaceCurrentItem(with: item)
        position = 0
        duration = track.duration
        reported = false
        playId = UUID().uuidString
        artwork = nil
        player.volume = 1
        applyLoudness(for: track)
        resume()
        onTrackStarted?(track)
        updateNowPlaying()
        loadArtwork(for: track)
    }

    private func applyLoudness(for track: Track) {
        guard let provider = loudnessProvider else { return }
        Task {
            guard let gain = await provider(track), self.current?.id == track.id else { return }
            self.player.volume = Float(min(1.0, pow(10.0, gain / 20.0)))
        }
    }

    private func handleFailure(_ message: String) {
        errorMessage = "Não consegui tocar “\(current?.title ?? "faixa")”: \(message)"
    }

    private func tick(_ secs: Double) {
        guard secs.isFinite else { return }
        position = secs
        if !reported, let t = current, duration > 0, secs >= min(duration / 2, 240) {
            reported = true
            onHalfPlayed?(t, playId)
        }
    }

    private func loadArtwork(for track: Track) {
        guard let provider = artworkProvider else { return }
        Task {
            guard let img = await provider(track), self.current?.id == track.id else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
            self.updateNowPlaying()
        }
    }

    private func updateNowPlaying() {
        guard let t = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: t.title,
            MPMediaItemPropertyArtist: t.artist,
            MPMediaItemPropertyAlbumTitle: t.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func setupRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlay() }
            return .success
        }
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let p = e.positionTime
            Task { @MainActor in self?.seek(to: p) }
            return .success
        }
    }
}
