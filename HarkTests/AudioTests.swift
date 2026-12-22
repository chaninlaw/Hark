@preconcurrency import AVFoundation
import Testing
@testable import Hark

private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }

/// A sine that continues across chunks, so any lost or repeated sample shows.
private func tone(from start: Int, frames: Int, rate: Double = 48_000) -> AVAudioPCMBuffer {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
    buffer.frameLength = AVAudioFrameCount(frames)
    for i in 0..<frames {
        let value = sample(start + i)
        buffer.floatChannelData![0][i] = value
        buffer.floatChannelData![1][i] = -value
    }
    return buffer
}

private func sample(_ i: Int) -> Float { 0.5 * sin(Float(i % 48_000) * 2 * .pi * 441 / 48_000) }

private func fill(_ buffer: RollingBuffer, seconds: Int, endingAt end: Date, from start: Int = 0) {
    let chunk = 4_800
    for i in 0..<(seconds * 10) {
        buffer.append(tone(from: start + i * chunk, frames: chunk),
                      endedAt: end.addingTimeInterval(Double(i + 1 - seconds * 10) / 10))
    }
}

@Suite struct RollingBufferTests {
    @Test func segmentsJoinWithoutGaps() throws {
        let buffer = RollingBuffer(directory: folder(), window: 60, segmentSeconds: 1)
        defer { buffer.destroy() }
        fill(buffer, seconds: 5, endingAt: .now)
        let from: Int64 = 48_000 + 1_234
        let excerpt = try #require(buffer.excerpt(from: from))
        #expect(excerpt.slices.count == 4)

        var position = Int(from)
        var worst: Float = 0
        for slice in excerpt.slices {
            let file = try AVAudioFile(forReading: slice.url)
            file.framePosition = slice.start
            let read = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: slice.frames)!
            var left = slice.frames
            while left > 0 {
                try file.read(into: read, frameCount: left)
                try #require(read.frameLength > 0)
                for i in 0..<Int(read.frameLength) {
                    worst = max(worst, abs(read.floatChannelData![0][i] - sample(position)))
                    position += 1
                }
                left -= read.frameLength
            }
        }
        #expect(position == 5 * 48_000)
        #expect(worst < 0.0001)
    }

    @Test func oldSoundIsDeletedFromDisk() throws {
        let directory = folder()
        let buffer = RollingBuffer(directory: directory, window: 3, segmentSeconds: 1)
        defer { buffer.destroy() }
        fill(buffer, seconds: 10, endingAt: .now)
        let snapshot = buffer.read().snapshot
        #expect(snapshot.available == 3)
        #expect(snapshot.peaks.count == 6)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path()).count == 3)
    }

    @Test func filesInUseSurviveUntilReleased() throws {
        let buffer = RollingBuffer(directory: folder(), window: 2, segmentSeconds: 1)
        defer { buffer.destroy() }
        fill(buffer, seconds: 2, endingAt: .now)
        var excerpt = buffer.excerpt(from: 0)
        let url = try #require(excerpt?.slices.first?.url)
        fill(buffer, seconds: 5, endingAt: .now)
        _ = buffer.read()
        #expect(FileManager.default.fileExists(atPath: url.path()))
        excerpt = nil
        _ = buffer.read()
        #expect(!FileManager.default.fileExists(atPath: url.path()))
    }

    @Test func clockTimesSkipPauses() throws {
        let buffer = RollingBuffer(directory: folder(), window: 60)
        defer { buffer.destroy() }
        let now = Date.now
        fill(buffer, seconds: 2, endingAt: now.addingTimeInterval(-600))
        buffer.breakRun()
        fill(buffer, seconds: 3, endingAt: now)
        let snapshot = buffer.read().snapshot
        let before = try #require(snapshot.date(at: 48_000))
        let after = try #require(snapshot.date(at: 3 * 48_000))
        #expect(abs(before.timeIntervalSince(now) + 601) < 0.01)
        #expect(abs(after.timeIntervalSince(now) + 2) < 0.01)
    }

    @Test func eraseLeavesNothing() throws {
        let directory = folder()
        let buffer = RollingBuffer(directory: directory, window: 60, segmentSeconds: 1)
        defer { buffer.destroy() }
        fill(buffer, seconds: 3, endingAt: .now)
        buffer.erase()
        #expect(buffer.read().snapshot.available == 0)
        #expect(buffer.excerpt(from: 0) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path()).isEmpty)
        fill(buffer, seconds: 1, endingAt: .now)
        #expect(buffer.read().snapshot.available == 1)
    }

    @Test func exportsOnePlayableFile() async throws {
        let buffer = RollingBuffer(directory: folder(), window: 60, segmentSeconds: 1)
        defer { buffer.destroy() }
        fill(buffer, seconds: 4, endingAt: .now)
        let excerpt = try #require(buffer.excerpt(from: 48_000))
        let url = folder().appendingPathExtension("m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        try await ClipExporter.export(excerpt, to: url) { _ in }
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        #expect(abs(duration - 3) < 0.05)
    }

    @Test func excerptsCanStartLater() throws {
        let buffer = RollingBuffer(directory: folder(), window: 60, segmentSeconds: 1)
        defer { buffer.destroy() }
        fill(buffer, seconds: 4, endingAt: .now)
        let excerpt = try #require(buffer.excerpt(from: 24_000))
        #expect(excerpt.start == 24_000 && excerpt.end == 4 * 48_000)
        #expect(excerpt.slices(from: excerpt.start) == excerpt.slices)
        let later = excerpt.slices(from: 2 * 48_000 + 100)
        #expect(later.reduce(0) { $0 + Int64($1.frames) } == 2 * 48_000 - 100)
        #expect(later.first?.start == 100)
        #expect(excerpt.slices(from: excerpt.end).isEmpty)
    }

    @Test func longClipsStaySmallEnoughForAI() {
        #expect(ClipExporter.bitRate(for: 300) == 160_000)
        #expect(ClipExporter.bitRate(for: 3600) == 160_000)
        #expect(ClipExporter.bitRate(for: 5400) == 128_000)
        #expect(ClipExporter.bitRate(for: 7200) == 96_000)
        #expect(ClipExporter.bitRate(for: 10800) == 64_000)
    }
}

@Suite struct MixerTests {
    /// Builds what CoreAudio delivers: a mono microphone, then a stereo tap.
    private func mix(rate: Double, mic: Float?, system: (Float, Float)?, frames: Int = 480) -> AVAudioPCMBuffer? {
        let list = AudioBufferList.allocate(maximumBuffers: (mic == nil ? 0 : 1) + (system == nil ? 0 : 1))
        var storage: [UnsafeMutablePointer<Float>] = []
        defer { storage.forEach { $0.deallocate() }; free(list.unsafeMutablePointer) }
        func add(_ values: [Float]) {
            let data = UnsafeMutablePointer<Float>.allocate(capacity: frames * values.count)
            for i in 0..<(frames * values.count) { data[i] = values[i % values.count] }
            list[storage.count] = AudioBuffer(mNumberChannels: UInt32(values.count),
                                              mDataByteSize: UInt32(frames * values.count * 4), mData: data)
            storage.append(data)
        }
        if let mic { add([mic]) }
        if let system { add([system.0, system.1]) }
        return Mixer(sampleRate: rate, hasMicrophone: mic != nil, hasSystemAudio: system != nil)?.mix(list.unsafePointer)
    }

    @Test func voiceIsCentredOverStereo() throws {
        let out = try #require(mix(rate: 48_000, mic: 0.25, system: (0.25, -0.125)))
        #expect(out.floatChannelData![0][100] == 0.5)
        #expect(out.floatChannelData![1][100] == 0.125)
    }

    @Test func eachSourceWorksAlone() throws {
        let mic = try #require(mix(rate: 48_000, mic: 0.25, system: nil))
        #expect(mic.floatChannelData![1][0] == 0.25)
        let system = try #require(mix(rate: 48_000, mic: nil, system: (0.25, 0.5)))
        #expect(system.floatChannelData![1][0] == 0.5)
    }

    @Test func loudSourcesNeverClip() {
        #expect(Mixer.limit(0.5) == 0.5)
        #expect(Mixer.limit(2) <= 1)
        #expect(Mixer.limit(-2) >= -1)
        #expect(Mixer.limit(0.9) < Mixer.limit(1.1))
    }

    @Test func otherSampleRatesKeepTheirLength() throws {
        let mixer = try #require(Mixer(sampleRate: 44_100, hasMicrophone: false, hasSystemAudio: true))
        let frames = 4_096 // The buffer size Hark asks CoreAudio for.
        let list = AudioBufferList.allocate(maximumBuffers: 1)
        let data = UnsafeMutablePointer<Float>.allocate(capacity: frames * 2)
        data.initialize(repeating: 0.25, count: frames * 2)
        defer { data.deallocate(); free(list.unsafeMutablePointer) }
        list[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(frames * 8), mData: data)
        // The resampler holds back a fixed few samples; the shortfall must not grow.
        var total = 0
        for chunk in 1...2_000 {
            total += Int(mixer.mix(list.unsafePointer)?.frameLength ?? 0)
            let expected = Double(chunk * frames) * 48_000 / 44_100
            if chunk % 100 == 0 { #expect(abs(Double(total) - expected) < 20) }
        }
    }
}
