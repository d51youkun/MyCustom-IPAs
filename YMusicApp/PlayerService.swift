import Foundation
import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class PlayerService: ObservableObject {
    @Published var current: Song? = nil
    @Published var queue: [Song] = []
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var isLoading = false
    @Published var lastError: String? = nil

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    weak var library: LibraryStore?

    init() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { lastError = "オーディオセッション: \(error.localizedDescription)" }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = t.seconds.isFinite ? t.seconds : 0
                if let d = self.player.currentItem?.duration.seconds, d.isFinite { self.duration = d }
                self.isPlaying = self.player.timeControlStatus == .playing
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.playNext() }
        }
        setupRemoteCommands()
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in (self?.isPlaying == true) ? self?.pause() : self?.resume() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.playNext() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.playPrevious() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            if let ev = e as? MPChangePlaybackPositionCommandEvent { Task { @MainActor in self?.seek(to: ev.positionTime) } }
            return .success
        }
    }

    func play(song: Song, queue: [Song]) async {
        self.queue = queue.isEmpty ? [song] : queue
        await playInternal(song)
    }
    func playNext() {
        guard let cur = current, let idx = queue.firstIndex(where: { $0.id == cur.id }), idx + 1 < queue.count else { pause(); return }
        Task { await playInternal(queue[idx + 1]) }
    }
    func playPrevious() {
        guard let cur = current, let idx = queue.firstIndex(where: { $0.id == cur.id }), idx > 0 else { seek(to: 0); return }
        Task { await playInternal(queue[idx - 1]) }
    }
    private func playInternal(_ song: Song) async {
        current = song; isLoading = true; lastError = nil; currentTime = 0; duration = 0
        library?.addHistory(song)
        // Offline copy first
        if let local = library?.localURL(for: song) {
            player.replaceCurrentItem(with: AVPlayerItem(url: local)); player.play(); isPlaying = true; isLoading = false; updateNowPlaying(); return
        }
        do {
            if let url = try await Innertube.streamURL(videoId: song.id) {
                player.replaceCurrentItem(with: AVPlayerItem(url: url)); player.play(); isPlaying = true; updateNowPlaying()
            } else {
                lastError = "この曲の音声ストリームを取得できませんでした（暗号化形式のみ提供されている可能性があります）。検索結果とサムネイルは表示できます。"
            }
        } catch {
            lastError = "再生エラー: \(error.localizedDescription)"
        }
        isLoading = false
    }
    func pause() { player.pause(); isPlaying = false; updateNowPlaying() }
    func resume() { player.play(); isPlaying = true; updateNowPlaying() }
    func seek(to seconds: Double) { player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)); currentTime = seconds; updateNowPlaying() }

    func download(song: Song) async -> String? {
        if library?.localURL(for: song) != nil { return nil }
        do {
            guard let url = try await Innertube.streamURL(videoId: song.id) else { return "音声ストリームを取得できませんでした" }
            let (tmp, _) = try await URLSession.shared.download(from: url)
            let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension
            let name = "\(song.id).\(ext)"
            let dst = LibraryStore.downloadsDir.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.moveItem(at: tmp, to: dst)
            library?.markDownloaded(song, fileName: name)
            return nil
        } catch { return "ダウンロード失敗: \(error.localizedDescription)" }
    }

    private func updateNowPlaying() {
        guard let song = current else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: song.title,
                                   MPMediaItemPropertyArtist: song.artist,
                                   MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
                                   MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        // Artwork loads async then refreshes
        if let u = URL(string: song.bestThumbnail) {
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: u), let img = UIImage(data: data) {
                    var cur = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                    cur[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
                    MPNowPlayingInfoCenter.default().nowPlayingInfo = cur
                }
            }
        }
    }
}
