@preconcurrency import AVFoundation

enum ClipExporter {
    /// The best quality that keeps a clip under 100 MB, the most the Gemini app
    /// takes per file. The encoder can overshoot its bit rate by about 7%, so
    /// this aims for 90 MB.
    static func bitRate(for duration: TimeInterval) -> Int {
        [160_000, 128_000, 96_000].first { Double($0) * duration / 8 <= 90_000_000 } ?? 64_000
    }

    /// Joins an excerpt into one AAC file. Writes beside the buffer first, so a
    /// failed save never leaves half a clip in the user's folder.
    @concurrent
    static func export(_ excerpt: Excerpt, to destination: URL,
                       progress: @escaping @Sendable (Double) -> Void) async throws {
        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let total = excerpt.slices.reduce(0.0) { $0 + Double($1.frames) }
        let output = try AVAudioFile(forWriting: temporary, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: BufferSnapshot.sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: bitRate(for: total / BufferSnapshot.sampleRate),
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        let chunk = AVAudioPCMBuffer(pcmFormat: RollingBuffer.format, frameCapacity: 65_536)!

        var done = 0.0
        for slice in excerpt.slices {
            let input = try AVAudioFile(forReading: slice.url)
            input.framePosition = slice.start
            var left = slice.frames
            while left > 0 {
                try input.read(into: chunk, frameCount: min(left, chunk.frameCapacity))
                guard chunk.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
                try output.write(from: chunk)
                left -= min(left, chunk.frameLength)
                done += Double(chunk.frameLength)
            }
            progress(done / total)
        }
        output.close()
        try FileManager.default.moveItem(at: temporary, to: destination)
    }
}
