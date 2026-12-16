import AVFoundation
import MediaPlayer
import SwiftUI

struct AudioTrack: Identifiable {
    let title: String
    let publisher: String
    let url: URL
    var durationSeconds: Int? = nil
    var id: URL { url }
}

@MainActor
final class AudioPlayer: ObservableObject {
    private let engine = AVQueuePlayer()
    private var observation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private let narrator = AVSpeechSynthesizer()
    @Published private(set) var track: AudioTrack?
    @Published private(set) var isPlaying = false
    private var queue: [AudioTrack] = []
    private var index = 0

    init() {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.engine.play() }; return .success }
        commands.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.engine.pause() }; return .success }
        commands.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        commands.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(1) }; return .success }
        commands.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-1) }; return .success }
        observation = engine.observe(\.timeControlStatus) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = self.engine.timeControlStatus == .playing
                self.publish()
            }
        }
        itemObservation = engine.observe(\.currentItem) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, let asset = self.engine.currentItem?.asset as? AVURLAsset,
                      let index = self.queue.firstIndex(where: { $0.url == asset.url }) else { return }
                self.index = index
                self.track = self.queue[index]
                self.publish()
            }
        }
    }

    func start(_ tracks: [AudioTrack], at position: Int = 0) {
        guard tracks.indices.contains(position) else { return }
        narrator.stopSpeaking(at: .immediate)
        queue = tracks
        index = position
        reload()
    }

    private func reload() {
        guard queue.indices.contains(index) else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(true)
        engine.removeAllItems()
        for track in queue[index...] { engine.insert(AVPlayerItem(url: track.url), after: nil) }
        track = queue[index]
        publish()
        engine.play()
    }

    func toggle() {
        if isPlaying || engine.timeControlStatus == .waitingToPlayAtSpecifiedRate { engine.pause() }
        else if track != nil { engine.play() }
    }

    func skip(_ delta: Int) {
        let target = index + delta
        if queue.indices.contains(target) { index = target; reload() }
    }

    func read(_ story: NewsStory) {
        engine.pause()
        if narrator.isSpeaking { narrator.stopSpeaking(at: .immediate) }
        else { narrator.speak(AVSpeechUtterance(string: [story.title, story.summary].joined(separator: ". "))) }
    }

    private func publish() {
        guard let track else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: track.title, MPMediaItemPropertyArtist: track.publisher,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1 : 0
        ]
    }
}
