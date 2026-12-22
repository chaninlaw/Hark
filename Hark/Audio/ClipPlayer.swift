@preconcurrency import AVFoundation
import Observation

/// Plays a moment from the buffer or a saved clip, one at a time.
@MainActor @Observable
final class ClipPlayer {
    enum Source: Equatable { case timeline, clip(URL) }

    private(set) var source: Source?
    private(set) var elapsed: TimeInterval = 0

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let node = AVAudioPlayerNode()
    @ObservationIgnored private var queue: ArraySlice<Slice> = []
    @ObservationIgnored private var pending = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var excerpt: Excerpt?
    @ObservationIgnored private var isJumping = false

    init() { engine.attach(node) }

    func play(_ excerpt: Excerpt, from frame: Int64) throws {
        try start(excerpt.slices(from: frame), as: .timeline)
        self.excerpt = excerpt
    }

    /// Moves timeline playback without stopping the engine, so it can follow a
    /// drag. False when this playback doesn't reach `frame`.
    func jump(to frame: Int64) -> Bool {
        guard source == .timeline, engine.isRunning, let excerpt,
              frame >= excerpt.start, frame < excerpt.end else { return false }
        generation += 1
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
            queue = excerpt.slices(from: frame)[...]
            pending = 0
            do {
                try scheduleNext()
                try scheduleNext()
            } catch { return stop() }
            node.volume = 1
            node.play()
            isJumping = false
        }
        return true
    }

    func play(clip url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        try start([Slice(url: url, start: 0, frames: AVAudioFrameCount(file.length))], as: .clip(url))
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
        source = nil
        elapsed = 0
    }

    /// Call from the UI's refresh tick.
    func refresh() {
        guard source != nil, !isJumping, let render = node.lastRenderTime,
              let time = node.playerTime(forNodeTime: render) else { return }
        // A device change stops the engine without telling the node.
        guard engine.isRunning else { return stop() }
        elapsed = max(0, Double(time.sampleTime) / time.sampleRate)
    }

    private func start(_ slices: [Slice], as source: Source) throws {
        stop()
        guard let first = slices.first else { return }
        let format = try AVAudioFile(forReading: first.url).processingFormat
        engine.connect(node, to: engine.mainMixerNode, format: format)
        queue = slices[...]
        // Two files queued ahead keeps joins seamless without opening them all.
        try scheduleNext()
        try scheduleNext()
        try engine.start()
        node.play()
        self.source = source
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
        if pending == 0 { stop() }
    }
}
