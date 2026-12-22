@preconcurrency import AVFoundation
import Accelerate
import os

/// A stretch of one audio file.
struct Slice: Sendable, Equatable {
    let url: URL
    let start: AVAudioFramePosition
    let frames: AVAudioFrameCount
}

/// Sound picked out of the buffer. Its files stay on disk while this value lives.
struct Excerpt: Sendable {
    let slices: [Slice]
    let start: Int64
    let startDate: Date
    let endDate: Date
    fileprivate let lease: Lease

    var end: Int64 { slices.reduce(start) { $0 + Int64($1.frames) } }

    /// The part from an absolute frame on.
    func slices(from frame: Int64) -> [Slice] { slices.dropping(frame - start) }
}

extension [Slice] {
    /// What is left after the first `frames`.
    func dropping(_ frames: Int64) -> [Slice] {
        var at: Int64 = 0
        return compactMap { slice in
            defer { at += Int64(slice.frames) }
            let skip = Swift.max(0, frames - at)
            guard skip < Int64(slice.frames) else { return nil }
            return Slice(url: slice.url, start: slice.start + skip, frames: slice.frames - AVAudioFrameCount(skip))
        }
    }
}

fileprivate final class Lease: Sendable {
    private let onEnd: @Sendable () -> Void
    init(onEnd: @escaping @Sendable () -> Void) { self.onEnd = onEnd }
    deinit { onEnd() }
}

/// What the UI needs to draw the timeline. Positions are absolute frame counts
/// since launch, so a picked moment stays put while new sound arrives.
struct BufferSnapshot: Sendable {
    var end: Int64 = 0
    var oldest: Int64 = 0
    var peaks: [Float] = []
    var firstBucket: Int64 = 0
    /// Where each uninterrupted run of listening starts.
    var runs: [(frame: Int64, date: Date)] = []

    static let sampleRate = 48_000.0
    static let bucketFrames: Int64 = 24_000

    var available: TimeInterval { Double(end - oldest) / Self.sampleRate }

    func secondsAgo(_ frame: Int64) -> TimeInterval { Double(end - frame) / Self.sampleRate }

    func frame(secondsAgo: TimeInterval) -> Int64 {
        max(oldest, end - Int64(secondsAgo * Self.sampleRate))
    }

    func date(at frame: Int64) -> Date? {
        guard let run = runs.last(where: { $0.frame <= frame }) ?? runs.first else { return nil }
        return run.date.addingTimeInterval(Double(frame - run.frame) / Self.sampleRate)
    }

    /// Typical level between two ages, or nil where nothing was recorded. An
    /// average, because the loudest moment of any long stretch looks the same.
    func level(from newer: TimeInterval, to older: TimeInterval) -> Float? {
        guard newer < available, !peaks.isEmpty else { return nil }
        let hi = Int((end - Int64(newer * Self.sampleRate)) / Self.bucketFrames - firstBucket)
        let lo = Int(frame(secondsAgo: older) / Self.bucketFrames - firstBucket)
        let last = min(max(hi, 0), peaks.count - 1)
        let range = peaks[min(max(lo, 0), last)...last]
        return range.reduce(0, +) / Float(range.count)
    }
}

/// Keeps the last `window` seconds of sound on disk as short lossless files and
/// deletes older ones. Lossless, so files join without gaps and a saved clip is
/// only compressed once. All state is confined to `queue`.
final class RollingBuffer: @unchecked Sendable {
    static let format = AVAudioFormat(standardFormatWithSampleRate: BufferSnapshot.sampleRate, channels: 2)!

    private struct Segment {
        let url: URL
        let start: Int64
        let startDate: Date
        var frames: Int64 = 0
        var end: Int64 { start + frames }
    }

    private let queue = DispatchQueue(label: "com.chaninlaw.Hark.buffer", qos: .userInitiated)
    private let log = Logger(subsystem: "com.chaninlaw.Hark", category: "Buffer")
    private let directory: URL
    private let segmentFrames: Int64

    private var window: Int64
    private var segments: [Segment] = []
    private var writer: AVAudioFile?
    private var snapshot = BufferSnapshot()
    private var continuesRun = false
    private var leases = 0
    private var retired: [URL] = []
    private var failure: String?

    init(directory: URL, window: TimeInterval, segmentSeconds: TimeInterval = 30) {
        self.directory = directory
        self.window = Int64(window * BufferSnapshot.sampleRate)
        segmentFrames = Int64(segmentSeconds * BufferSnapshot.sampleRate)
        // Sound left by a crash was never meant to outlive the app.
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: Writing

    /// `buffer` must be in `RollingBuffer.format` and must not be reused by the caller.
    func append(_ buffer: AVAudioPCMBuffer, endedAt date: Date = .now) {
        nonisolated(unsafe) let buffer = buffer
        queue.async { [self] in
            guard buffer.frameLength > 0 else { return }
            do {
                try write(buffer, endedAt: date)
                failure = nil
            } catch {
                log.error("Write failed: \(error.localizedDescription, privacy: .public)")
                failure = error.localizedDescription
                closeSegment()
                continuesRun = false
            }
        }
    }

    /// Marks a gap (pause, sleep, device change) so clock times stay right.
    func breakRun() {
        queue.async { [self] in
            closeSegment()
            continuesRun = false
        }
    }

    func setWindow(_ seconds: TimeInterval) {
        queue.async { [self] in
            window = Int64(seconds * BufferSnapshot.sampleRate)
            trim()
        }
    }

    func erase() {
        queue.sync {
            closeSegment()
            continuesRun = false
            segments.forEach { try? FileManager.default.removeItem(at: $0.url) }
            segments = []
            trim()
        }
    }

    /// Removes everything from disk. The buffer must not be used afterwards.
    func destroy() {
        queue.sync {
            writer?.close()
            writer = nil
            try? FileManager.default.removeItem(at: directory)
        }
    }

    // MARK: Reading

    func read() -> (snapshot: BufferSnapshot, failure: String?) {
        queue.sync { (snapshot, failure) }
    }

    /// Everything from `frame` until now.
    func excerpt(from frame: Int64) -> Excerpt? {
        queue.sync {
            let from = max(frame, snapshot.oldest)
            closeSegment()
            let slices = segments.filter { $0.end > from }.map { segment in
                let skip = max(0, from - segment.start)
                return Slice(url: segment.url, start: skip, frames: AVAudioFrameCount(segment.frames - skip))
            }
            guard !slices.isEmpty, let start = snapshot.date(at: from),
                  let end = snapshot.date(at: snapshot.end) else { return nil }
            leases += 1
            return Excerpt(slices: slices, start: from, startDate: start, endDate: end, lease: Lease { [self] in
                queue.async { self.endLease() }
            })
        }
    }

    // MARK: Queue-confined

    private func write(_ buffer: AVAudioPCMBuffer, endedAt date: Date) throws {
        let frames = Int64(buffer.frameLength)
        if writer == nil {
            let start = date.addingTimeInterval(-Double(frames) / BufferSnapshot.sampleRate)
            let url = directory.appending(path: UUID().uuidString + ".caf")
            writer = try AVAudioFile(forWriting: url, settings: [
                AVFormatIDKey: kAudioFormatAppleLossless,
                AVSampleRateKey: BufferSnapshot.sampleRate,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitDepthHintKey: 16,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            segments.append(Segment(url: url, start: snapshot.end, startDate: start))
            if !continuesRun {
                snapshot.runs.append((snapshot.end, start))
                continuesRun = true
            }
        }
        try writer?.write(from: buffer)
        segments[segments.count - 1].frames += frames
        addPeaks(of: buffer)
        snapshot.end += frames
        if segments[segments.count - 1].frames >= segmentFrames { closeSegment() }
        trim()
    }

    private func closeSegment() {
        writer?.close()
        writer = nil
        if let last = segments.last, last.frames == 0 {
            try? FileManager.default.removeItem(at: last.url)
            segments.removeLast()
        }
    }

    private func addPeaks(of buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        if snapshot.peaks.isEmpty { snapshot.firstBucket = snapshot.end / BufferSnapshot.bucketFrames }
        var offset = 0
        while offset < Int(buffer.frameLength) {
            let at = snapshot.end + Int64(offset)
            let bucket = at / BufferSnapshot.bucketFrames
            let room = Int((bucket + 1) * BufferSnapshot.bucketFrames - at)
            let count = min(room, Int(buffer.frameLength) - offset)
            var peak: Float = 0
            for channel in 0..<Int(buffer.format.channelCount) {
                var value: Float = 0
                vDSP_maxmgv(channels[channel] + offset, 1, &value, vDSP_Length(count))
                peak = max(peak, value)
            }
            let index = Int(bucket - snapshot.firstBucket)
            if index < snapshot.peaks.count {
                snapshot.peaks[index] = max(snapshot.peaks[index], peak)
            } else {
                snapshot.peaks.append(peak)
            }
            offset += count
        }
    }

    private func trim() {
        let limit = snapshot.end - window
        while let first = segments.first, first.end <= limit, segments.count > 1 || writer == nil {
            segments.removeFirst()
            retired.append(first.url)
        }
        deleteRetired()
        snapshot.oldest = max(limit, segments.first?.start ?? snapshot.end)
        let stale = Int(snapshot.oldest / BufferSnapshot.bucketFrames - snapshot.firstBucket)
        if segments.isEmpty {
            snapshot.peaks = []
            snapshot.runs = []
        } else if stale > 0 {
            snapshot.peaks.removeFirst(min(stale, snapshot.peaks.count))
            snapshot.firstBucket += Int64(stale)
        }
        while snapshot.runs.count > 1, snapshot.runs[1].frame <= snapshot.oldest {
            snapshot.runs.removeFirst()
        }
    }

    private func endLease() {
        leases -= 1
        deleteRetired()
    }

    private func deleteRetired() {
        guard leases == 0, !retired.isEmpty else { return }
        retired.forEach { try? FileManager.default.removeItem(at: $0) }
        retired = []
    }
}
