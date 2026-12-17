import AVFoundation
import Observation
import SwiftUI

// MARK: - Sources

enum NoiseColor: String, CaseIterable {
    case brown, pink, white

    var title: String { rawValue.capitalized + " noise" }

    var detail: String {
        switch self {
        case .brown: "Deep, like a waterfall"
        case .pink: "Soft, like steady rain"
        case .white: "Bright, like a fan"
        }
    }
}

struct Station: Hashable {
    let id: String
    let name: String
    let detail: String
    let url: URL
}

enum MusicSource: Hashable, Identifiable {
    case noise(NoiseColor)
    case radio(Station)

    var id: String {
        switch self {
        case .noise(let color): "noise.\(color.rawValue)"
        case .radio(let station): "radio.\(station.id)"
        }
    }

    var name: String {
        switch self {
        case .noise(let color): color.title
        case .radio(let station): station.name
        }
    }

    var detail: String {
        switch self {
        case .noise(let color): color.detail
        case .radio(let station): station.detail
        }
    }

    var kind: String {
        switch self {
        case .noise: "NOISE"
        case .radio: "RADIO"
        }
    }

    static let stations: [Station] = [
        Station(id: "groovesalad", name: "Groove Salad", detail: "SomaFM · ambient & downtempo",
                url: URL(string: "https://ice4.somafm.com/groovesalad-128-mp3")!),
        Station(id: "fluid", name: "Fluid", detail: "SomaFM · instrumental hip hop",
                url: URL(string: "https://ice4.somafm.com/fluid-128-mp3")!),
        Station(id: "dronezone", name: "Drone Zone", detail: "SomaFM · atmospheric ambient",
                url: URL(string: "https://ice4.somafm.com/dronezone-128-mp3")!),
        Station(id: "deepspaceone", name: "Deep Space One", detail: "SomaFM · deep ambient",
                url: URL(string: "https://ice4.somafm.com/deepspaceone-128-mp3")!),
        Station(id: "0r-lofi", name: "0R Lo-Fi", detail: "Lofi & chill beats",
                url: URL(string: "https://0nlineradio.radioho.st/0r-lo-fi")!),
        Station(id: "ilovechillhop", name: "I Love Chillhop", detail: "Chillhop",
                url: URL(string: "https://streams.ilovemusic.de/iloveradio17.mp3")!),
    ]

    static let all: [MusicSource] =
        NoiseColor.allCases.map { .noise($0) } + stations.map { .radio($0) }
}

/// Which player the Music quarter is showing and controlling.
enum MusicPanel: String {
    case sounds, youtube
}

enum VolumeLevel: Int, CaseIterable {
    case low = 1, medium, high

    var gain: Float {
        switch self {
        case .low: 0.3
        case .medium: 0.6
        case .high: 1.0
        }
    }

    var title: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }

    var symbol: String { "speaker.wave.\(rawValue).fill" }

    var next: VolumeLevel { VolumeLevel(rawValue: rawValue % 3 + 1) ?? .medium }
}

// MARK: - Player

@MainActor
@Observable
final class MusicPlayer {
    private(set) var source: MusicSource
    /// True from the moment you press play until you pause (including buffering).
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    /// Track title sent by the radio station, if any.
    private(set) var streamTitle: String?
    private(set) var errorText: String?

    var volume: VolumeLevel {
        didSet {
            UserDefaults.standard.set(volume.rawValue, forKey: "musicVolume")
            applyVolume()
        }
    }

    var panel: MusicPanel {
        didSet { UserDefaults.standard.set(panel.rawValue, forKey: "musicPanel") }
    }

    var pauseDuringBreaks: Bool {
        didSet { UserDefaults.standard.set(pauseDuringBreaks, forKey: "pauseMusicDuringBreaks") }
    }

    /// Called just before the app's own sound starts (used to pause YouTube).
    @ObservationIgnored var onWillPlay: (() -> Void)?

    @ObservationIgnored private let noise = NoiseGenerator()
    @ObservationIgnored private lazy var radio = RadioStream(
        onTitle: { [weak self] title in self?.streamTitle = title },
        onBuffering: { [weak self] buffering in self?.isBuffering = buffering },
        onFailure: { [weak self] message in self?.radioFailed(message) }
    )

    init() {
        let d = UserDefaults.standard
        let savedID = d.string(forKey: "musicSource")
        source = MusicSource.all.first { $0.id == savedID } ?? .noise(.brown)
        volume = VolumeLevel(rawValue: d.integer(forKey: "musicVolume")) ?? .medium
        pauseDuringBreaks = d.object(forKey: "pauseMusicDuringBreaks") as? Bool ?? false
        panel = MusicPanel(rawValue: d.string(forKey: "musicPanel") ?? "") ?? .sounds
    }

    /// What to show under the source name.
    var subtitle: String {
        if let errorText { return errorText }
        if isBuffering { return "Connecting…" }
        if let streamTitle, !streamTitle.isEmpty { return streamTitle }
        return source.detail
    }

    func toggle() {
        isPlaying ? pause() : play()
    }

    func play() {
        onWillPlay?()
        if panel != .sounds { panel = .sounds }
        errorText = nil
        isPlaying = true
        switch source {
        case .noise(let color):
            radio.stop()
            noise.start(color: color, gain: volume.gain)
        case .radio(let station):
            noise.stop()
            streamTitle = nil
            radio.play(url: station.url, gain: volume.gain)
        }
    }

    func pause() {
        isPlaying = false
        isBuffering = false
        noise.stop()
        radio.stop()
    }

    func select(_ newSource: MusicSource) {
        source = newSource
        streamTitle = nil
        UserDefaults.standard.set(newSource.id, forKey: "musicSource")
        play()
    }

    func next() { step(by: 1) }
    func previous() { step(by: -1) }

    private func step(by delta: Int) {
        let all = MusicSource.all
        let index = all.firstIndex(of: source) ?? 0
        select(all[(index + delta + all.count) % all.count])
    }

    private func applyVolume() {
        noise.setGain(volume.gain)
        radio.setGain(volume.gain)
    }

    private func radioFailed(_ message: String) {
        errorText = message
        isBuffering = false
        isPlaying = false
        radio.stop()
    }
}

// MARK: - Noise (generated on the fly, no files or network)

@MainActor
private final class NoiseGenerator {
    private var engine: AVAudioEngine?

    func start(color: NoiseColor, gain: Float) {
        stop()
        let engine = AVAudioEngine()
        let format = engine.outputNode.inputFormat(forBus: 0)
        let sampleFormat = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 2)!
        let state = NoiseState(color: color)

        let source = Self.makeSourceNode(format: sampleFormat, state: state)

        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: sampleFormat)
        engine.mainMixerNode.outputVolume = gain
        do {
            try engine.start()
            self.engine = engine
        } catch {
            NSLog("QuadrantFocus: noise engine failed: \(error)")
        }
    }

    /// Built outside the main actor: the render block runs on the real-time audio thread.
    nonisolated private static func makeSourceNode(format: AVAudioFormat, state: NoiseState) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frameCount, bufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            let left = buffers.count > 0 ? buffers[0].mData?.assumingMemoryBound(to: Float.self) : nil
            let right = buffers.count > 1 ? buffers[1].mData?.assumingMemoryBound(to: Float.self) : nil
            for frame in 0..<Int(frameCount) {
                left?[frame] = state.nextSample(channel: 0)
                right?[frame] = state.nextSample(channel: 1)
            }
            return noErr
        }
    }

    func stop() {
        engine?.stop()
        engine = nil
    }

    func setGain(_ gain: Float) {
        engine?.mainMixerNode.outputVolume = gain
    }
}

/// Filter state for both channels. Only touched from the audio render thread,
/// and uses plain stored numbers so it never allocates there.
private final class NoiseState: @unchecked Sendable {
    let color: NoiseColor
    private var left = NoiseChannel(seed: 0x9E37_79B9)
    private var right = NoiseChannel(seed: 0x85EB_CA6B)

    init(color: NoiseColor) { self.color = color }

    func nextSample(channel: Int) -> Float {
        channel == 0 ? left.next(color) : right.next(color)
    }
}

private struct NoiseChannel {
    var rng: UInt32
    var b0: Float = 0, b1: Float = 0, b2: Float = 0, b3: Float = 0, b4: Float = 0, b5: Float = 0, b6: Float = 0
    var brown: Float = 0

    init(seed: UInt32) { rng = seed }

    mutating func next(_ color: NoiseColor) -> Float {
        // xorshift32: cheap and safe on the real-time thread.
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        let white = Float(rng) / Float(UInt32.max) * 2 - 1

        switch color {
        case .white:
            return white * 0.18
        case .pink:
            // Paul Kellet's refined pink-noise filter.
            b0 = 0.99886 * b0 + white * 0.0555179
            b1 = 0.99332 * b1 + white * 0.0750759
            b2 = 0.96900 * b2 + white * 0.1538520
            b3 = 0.86650 * b3 + white * 0.3104856
            b4 = 0.55000 * b4 + white * 0.5329522
            b5 = -0.7616 * b5 - white * 0.0168980
            let out = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
            b6 = white * 0.115926
            return out * 0.06
        case .brown:
            // Leaky integrator of white noise.
            brown = (brown + 0.02 * white) / 1.02
            return brown * 2.2
        }
    }
}

// MARK: - Internet radio

@MainActor
private final class RadioStream: NSObject, AVPlayerItemMetadataOutputPushDelegate {
    private let player = AVPlayer()
    private var statusObservation: NSKeyValueObservation?
    private var waitingObservation: NSKeyValueObservation?
    private let onTitle: (String?) -> Void
    private let onBuffering: (Bool) -> Void
    private let onFailure: (String) -> Void

    init(onTitle: @escaping (String?) -> Void,
         onBuffering: @escaping (Bool) -> Void,
         onFailure: @escaping (String) -> Void) {
        self.onTitle = onTitle
        self.onBuffering = onBuffering
        self.onFailure = onFailure
        super.init()
        player.automaticallyWaitsToMinimizeStalling = true
        waitingObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in self?.onBuffering(waiting) }
        }
    }

    func play(url: URL, gain: Float) {
        let item = AVPlayerItem(url: url)
        let metadata = AVPlayerItemMetadataOutput(identifiers: nil)
        metadata.setDelegate(self, queue: .main)
        item.add(metadata)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in self?.onFailure("Can't reach this station") }
        }
        player.volume = gain
        player.replaceCurrentItem(with: item)
        onBuffering(true)
        player.play()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        statusObservation = nil
    }

    func setGain(_ gain: Float) {
        player.volume = gain
    }

    nonisolated func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        let items = groups.flatMap(\.items)
        let titleItem = items.first { $0.identifier == .icyMetadataStreamTitle }
            ?? items.first { $0.commonKey == .commonKeyTitle }
        guard let titleItem else { return }
        Task { @MainActor in
            let title = try? await titleItem.load(.stringValue)
            self.onTitle(title?.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
