@preconcurrency import AVFoundation
import Observation

/// Plays a moment from the buffer or a saved clip, one at a time.
@MainActor @Observable
final class ClipPlayer {
    enum Source: Equatable { case timeline, clip(URL) }

    private(set) var source: Source?
    /// Sound played since the start or the last jump, whatever the speed.
    private(set) var elapsed: TimeInterval = 0
    /// Where in a saved clip the last jump went.
    private var jumpedTo: TimeInterval = 0
    var clipPosition: TimeInterval { jumpedTo + elapsed }

    /// For saved clips only. Voices keep their pitch.
    var speed = 1.0 { didSet { pitch.rate = Float(speed) } }
    /// For saved clips only, on top of the Mac's own volume.
    var volume = 1.0 { didSet { setVolume() } }

    /// Keeps a clip open at its end while the user is still dragging.
    @ObservationIgnored var staysAtEnd = false
    @ObservationIgnored private var hasEnded = false

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let node = AVAudioPlayerNode()
    /// `node.volume` only works on a direct line to a mixer, so one sits here.
    @ObservationIgnored private let fader = AVAudioMixerNode()
    @ObservationIgnored private let pitch = AVAudioUnitTimePitch()
    @ObservationIgnored private var clip: (slices: [Slice], rate: Double)?
    @ObservationIgnored private var queue: ArraySlice<Slice> = []
    @ObservationIgnored private var pending = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var excerpt: Excerpt?
    @ObservationIgnored private var isJumping = false

    init() { [node, fader, pitch].forEach(engine.attach) }

    func play(_ excerpt: Excerpt, from frame: Int64) throws {
        try start(excerpt.slices(from: frame), as: .timeline)
        self.excerpt = excerpt
    }

    /// Moves timeline playback without stopping the engine, so it can follow a
    /// drag. False when this playback doesn't reach `frame`.
    func jump(to frame: Int64) -> Bool {
        guard source == .timeline, engine.isRunning, let excerpt,
              frame >= excerpt.start, frame < excerpt.end else { return false }
        jump(to: excerpt.slices(from: frame))
        return true
    }

    private func jump(to slices: [Slice]) {
        generation += 1
        hasEnded = false
        let jump = generation
        isJumping = true
        elapsed = 0
        // Cutting a wave short clicks. The mixer glides to a new volume, so a
        // moment of silence hides the cut.
        node.volume = 0
        Task {
            try? await Task.sleep(for: .milliseconds(20))
            guard jump == generation else { return }
            node.stop()
            queue = slices[...]
            pending = 0
            do {
                try scheduleNext()
                try scheduleNext()
            } catch { return stop() }
            node.volume = 1
            node.play()
            isJumping = false
        }
    }

    func play(clip url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let slices = [Slice(url: url, start: 0, frames: AVAudioFrameCount(file.length))]
        try start(slices, as: .clip(url))
        clip = (slices, file.processingFormat.sampleRate)
    }

    /// Moves within the clip that is playing.
    func jump(toSeconds seconds: TimeInterval) {
        guard let clip, engine.isRunning else { return }
        let length = clip.slices.reduce(0) { $0 + Int64($1.frames) }
        let frame = min(max(0, Int64(seconds * clip.rate)), length - 1)
        jumpedTo = Double(frame) / clip.rate
        jump(to: clip.slices.dropping(frame))
    }

    /// The drag is over: a clip that reached its end can close.
    func leaveEnd() {
        staysAtEnd = false
        if hasEnded { stop() }
    }

    func stop() {
        generation += 1
        isJumping = false
        node.stop()
        node.volume = 1
        engine.stop()
        queue = []
        pending = 0
        excerpt = nil
        clip = nil
        source = nil
        elapsed = 0
        jumpedTo = 0
        staysAtEnd = false
        hasEnded = false
    }

    /// Call from the UI's refresh tick.
    func refresh() {
        guard source != nil, !isJumping, !hasEnded, let render = node.lastRenderTime,
              let time = node.playerTime(forNodeTime: render) else { return }
        // A device change stops the engine without telling the node.
        guard engine.isRunning else { return stop() }
        elapsed = max(0, Double(time.sampleTime) / time.sampleRate)
    }

    private func start(_ slices: [Slice], as source: Source) throws {
        stop()
        guard let first = slices.first else { return }
        let format = try AVAudioFile(forReading: first.url).processingFormat
        engine.connect(node, to: fader, format: format)
        engine.connect(fader, to: pitch, format: format)
        engine.connect(pitch, to: engine.mainMixerNode, format: format)
        pitch.bypass = source == .timeline
        queue = slices[...]
        // Two files queued ahead keeps joins seamless without opening them all.
        try scheduleNext()
        try scheduleNext()
        try engine.start()
        node.play()
        self.source = source
        setVolume()
    }

    private func setVolume() {
        fader.outputVolume = if case .clip = source { Float(volume) } else { 1 }
    }

    private func scheduleNext() throws {
        guard let slice = queue.popFirst() else { return }
        let file = try AVAudioFile(forReading: slice.url)
        pending += 1
        let generation = generation
        node.scheduleSegment(file, startingFrame: slice.start, frameCount: slice.frames, at: nil,
                             completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finishedSlice(generation) }
        }
    }

    private func finishedSlice(_ generation: Int) {
        guard generation == self.generation else { return }
        pending -= 1
        do { try scheduleNext() } catch { return stop() }
        guard pending == 0 else { return }
        if staysAtEnd { hasEnded = true } else { stop() }
    }
}
