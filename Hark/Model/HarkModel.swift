import AppKit
@preconcurrency import AVFoundation
import Observation

/// Everything the menu bar item and popover show and do.
@MainActor @Observable
final class HarkModel {
    enum Status: Equatable { case welcome, starting, listening, paused, failed(String) }

    private(set) var status: Status
    private(set) var snapshot = BufferSnapshot()
    /// The moment to go back to, as an absolute frame, so it stays put while
    /// new sound arrives.
    private(set) var anchor: Int64 = 0
    private(set) var clips: [Clip] = []
    private(set) var clipCount = 0
    /// Clips moved to the Trash since the popover opened, newest last.
    private(set) var trashed: [TrashedClip] = []
    private(set) var saveProgress: Double?
    private(set) var justSaved: URL?
    private(set) var isMicrophoneBlocked = false
    var alert: String?

    var preferences: Preferences {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save(to: defaults)
            if preferences.window != oldValue.window { buffer.setWindow(preferences.window) }
            if preferences.clipSpeed != oldValue.clipSpeed { player.speed = preferences.clipSpeed }
            if preferences.clipVolume != oldValue.clipVolume { player.volume = preferences.clipVolume }
            let sources = { (p: Preferences) in (p.usesMicrophone, p.usesSystemAudio, p.microphoneUID) }
            if sources(preferences) != sources(oldValue), isOn { Task { await listen() } }
        }
    }

    let player = ClipPlayer()
    @ObservationIgnored let library: ClipLibrary
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let buffer: RollingBuffer
    @ObservationIgnored private let capture: AudioCapture
    @ObservationIgnored private var health: Timer?
    @ObservationIgnored private var isOn = false
    @ObservationIgnored private var isAsleep = false
    /// Where the preview started, so its line moves apart from the picked moment.
    private var previewStart: Int64 = 0
    /// The user is moving the picked moment while listening.
    private var isScrubbing = false
    @ObservationIgnored private var scrubbed: TimeInterval?
    @ObservationIgnored private var lastJump = ContinuousClock.now
    @ObservationIgnored private var nextJump: Task<Void, Never>?
    /// Where a drag in a saved clip is headed, until the sound gets there.
    private var clipTarget: TimeInterval?
    /// How long each moment is heard during a drag: enough to tell speech from
    /// silence and one voice from another.
    private static let taste = Duration.milliseconds(150)
    static let recentClips = 3
    @ObservationIgnored private var clipLimit = recentClips
    @ObservationIgnored private var clipLoad = 0

    init(defaults: UserDefaults = .standard, library: ClipLibrary? = nil, bufferDirectory: URL? = nil) {
        let preferences = Preferences(from: defaults)
        self.defaults = defaults
        self.preferences = preferences
        self.library = library ?? ClipLibrary(defaults: defaults)
        buffer = RollingBuffer(directory: bufferDirectory ?? URL.cachesDirectory.appending(path: "Buffer"),
                               window: preferences.window)
        capture = AudioCapture(buffer: buffer)
        player.speed = preferences.clipSpeed
        player.volume = preferences.clipVolume
        status = preferences.hasStarted ? .paused : .welcome
    }

    // MARK: Listening

    /// Resumes at launch once the user has agreed to listen the first time.
    func launch() {
        if preferences.hasStarted { resume() }
    }

    func resume() {
        preferences.hasStarted = true
        isOn = true
        status = .starting
        health?.invalidate()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isOn, !self.isAsleep, self.status != .starting else { return }
                Task { await self.listen() }
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        health = timer
        Task { await listen() }
    }

    func pause() {
        isOn = false
        health?.invalidate()
        capture.stop()
        status = .paused
    }

    func setAsleep(_ asleep: Bool) {
        isAsleep = asleep
        if asleep { capture.stop() }
    }

    func shutDown() {
        stopPlayback()
        capture.stopAndWait()
        buffer.destroy()
    }

    private func listen() async {
        var microphone: String?
        if preferences.usesMicrophone {
            isMicrophoneBlocked = !(await AVCaptureDevice.requestAccess(for: .audio))
            if !isMicrophoneBlocked { microphone = AudioDevices.microphoneUID(chosen: preferences.microphoneUID) }
        } else {
            isMicrophoneBlocked = false
        }
        guard isOn, !isAsleep else { return }
        guard microphone != nil || preferences.usesSystemAudio else {
            capture.stop()
            status = .failed(isMicrophoneBlocked ? "Microphone access is off" : "No microphone found")
            return
        }
        do {
            try await capture.ensureRunning(.init(microphoneUID: microphone,
                                                  includesSystemAudio: preferences.usesSystemAudio))
            // The user may have paused while a permission prompt was open.
            guard isOn, !isAsleep else { return capture.stop() }
            let failure = buffer.read().failure
            status = failure.map { .failed($0) } ?? .listening
        } catch {
            if isOn { status = .failed(error.localizedDescription) }
        }
    }

    // MARK: Picking a moment

    var available: TimeInterval { snapshot.available }
    var selected: TimeInterval { min(snapshot.secondsAgo(anchor), available) }
    var canSave: Bool { selected >= 1 && saveProgress == nil }
    var scale: TimeScale { TimeScale(window: preferences.window) }
    var selectedDate: Date? { snapshot.date(at: anchor) }

    func popoverOpened() {
        refresh()
        anchor = snapshot.frame(secondsAgo: preferences.lastDuration)
        clipLimit = Self.recentClips
        Task { await reloadClips() }
    }

    func popoverClosed() {
        stopPlayback()
        alert = nil
        trashed = []
    }

    /// Called several times a second while the popover is open.
    func refresh() {
        snapshot = buffer.read().snapshot
        anchor = max(anchor, snapshot.oldest)
        player.refresh()
    }

    /// Moves the start of the clip. While listening, the sound follows: a taste
    /// of each moment during a drag, and normal playback wherever it rests.
    func select(secondsAgo: TimeInterval) {
        if isPreviewing {
            // A hand held still jitters. That must not restart the sound.
            guard scrubbed != secondsAgo else { return }
            scrubbed = secondsAgo
            isScrubbing = true
        }
        anchor = snapshot.frame(secondsAgo: secondsAgo)
        preferences.lastDuration = max(5, secondsAgo)
        if isScrubbing { follow { $0.startPreview() } }
    }

    func finishSelecting() {
        isScrubbing = false
        scrubbed = nil
    }

    /// Jumps now, or as soon as the last moment has been heard long enough.
    private func follow(_ jump: @escaping (HarkModel) -> Void) {
        guard nextJump == nil else { return }
        let wait = Self.taste - (ContinuousClock.now - lastJump)
        guard wait > .zero else { return jump(self) }
        nextJump = Task {
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            nextJump = nil
            jump(self)
        }
    }

    // MARK: Moving within a saved clip

    var clipPosition: TimeInterval { clipTarget ?? player.clipPosition }

    /// The sound follows, as it does on the timeline.
    func scrub(_ clip: Clip, to seconds: TimeInterval) {
        guard player.source == .clip(clip.url), scrubbed != seconds else { return }
        scrubbed = seconds
        clipTarget = min(max(seconds, 0), clip.duration)
        player.staysAtEnd = true
        follow { $0.jumpToTarget() }
    }

    func skip(_ clip: Clip, by seconds: TimeInterval) {
        scrub(clip, to: clipPosition + seconds)
        finishScrubbing()
    }

    func finishScrubbing() {
        scrubbed = nil
        if clipTarget == nil { player.leaveEnd() } else { player.staysAtEnd = false }
    }

    private func jumpToTarget() {
        guard let target = clipTarget else { return }
        lastJump = .now
        clipTarget = nil
        player.jump(toSeconds: target)
    }

    var isPreviewing: Bool { player.source == .timeline || isScrubbing }

    private var playheadFrame: Int64? {
        guard player.source == .timeline else { return nil }
        return min(previewStart + Int64(player.elapsed * BufferSnapshot.sampleRate), snapshot.end)
    }

    /// Where preview playback is, as seconds ago.
    var playhead: TimeInterval? { playheadFrame.map(snapshot.secondsAgo) }
    var playheadDate: Date? { playheadFrame.flatMap(snapshot.date) }

    /// Starts the clip at the sound playing right now, without interrupting it.
    func startAtPlayhead() {
        guard let frame = playheadFrame else { return }
        anchor = max(frame, snapshot.oldest)
        preferences.lastDuration = max(5, selected)
    }

    // MARK: Actions

    func togglePreview() {
        isPreviewing ? stopPlayback() : startPreview()
    }

    private func startPreview() {
        lastJump = .now
        previewStart = anchor
        if player.jump(to: anchor) { return }
        // From the oldest sound, so a drag back needs no new excerpt.
        guard let excerpt = buffer.excerpt(from: snapshot.oldest) else { return }
        attempt { try player.play(excerpt, from: anchor) }
    }

    private func stopPlayback() {
        nextJump?.cancel()
        nextJump = nil
        clipTarget = nil
        finishSelecting()
        player.stop()
    }

    func toggle(_ clip: Clip) {
        let wasPlaying = player.source == .clip(clip.url)
        stopPlayback()
        if !wasPlaying { attempt { try player.play(clip: clip.url) } }
    }

    func saveSelection() async { await save(from: anchor) }

    /// Saves the usual length without opening the popover.
    func quickSave() async {
        let snapshot = buffer.read().snapshot
        await save(from: snapshot.frame(secondsAgo: preferences.lastDuration))
    }

    private func save(from frame: Int64) async {
        guard saveProgress == nil else { return }
        guard let excerpt = buffer.excerpt(from: frame) else {
            alert = "There is no sound to save yet."
            return
        }
        stopPlayback()
        saveProgress = 0
        defer { saveProgress = nil }
        do {
            let url = try library.destination(for: excerpt.startDate)
            try await ClipExporter.export(excerpt, to: url) { value in
                Task { @MainActor in if self.saveProgress != nil { self.saveProgress = value } }
            }
            await reloadClips()
            justSaved = url
            Task {
                try? await Task.sleep(for: .seconds(3))
                if justSaved == url { justSaved = nil }
            }
        } catch {
            alert = "Could not save the clip. \(error.localizedDescription)"
        }
    }

    func rename(_ clip: Clip, to name: String) async {
        if player.source == .clip(clip.url) { stopPlayback() }
        attempt { _ = try library.rename(clip, to: name) }
        await reloadClips()
    }

    func trash(_ clip: Clip) async {
        if player.source == .clip(clip.url) { stopPlayback() }
        attempt { trashed.append(try library.trash(clip)) }
        await reloadClips()
    }

    func undoTrash() async {
        guard let last = trashed.popLast() else { return }
        attempt { try library.restore(last) }
        await reloadClips()
    }

    func chooseFolder(_ url: URL) async {
        attempt { try library.choose(url) }
        await reloadClips()
    }

    func eraseBuffer() {
        stopPlayback()
        buffer.erase()
        refresh()
        anchor = snapshot.end
    }

    func loadAllClips() async {
        clipLimit = .max
        await reloadClips()
    }

    func reloadClips() async {
        clipLoad += 1
        let load = clipLoad
        let (found, total) = await library.newest(clipLimit)
        // A slower, older load must not replace a newer one.
        guard load == clipLoad else { return }
        (clips, clipCount) = (found, total)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { alert = error.localizedDescription }
    }

    #if DEBUG
    /// Fills the model for UI renders in tests.
    func loadSample(status: Status, snapshot: BufferSnapshot, selected: TimeInterval, clips: [Clip]) {
        self.status = status
        self.snapshot = snapshot
        self.clips = clips
        clipCount = clips.count
        anchor = snapshot.frame(secondsAgo: selected)
    }
    #endif
}
