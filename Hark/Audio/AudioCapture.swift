@preconcurrency import AVFoundation
import CoreAudio
import os

/// Records the microphone and the Mac's own sound as one stream.
///
/// Both live in a private aggregate device, so CoreAudio keeps them on one clock
/// and they cannot drift apart over a long meeting. A process tap hears the Mac,
/// which needs no Screen Recording permission.
final class AudioCapture: @unchecked Sendable {
    struct Configuration: Equatable, Sendable {
        var microphoneUID: String?
        var includesSystemAudio: Bool
    }

    struct Failure: LocalizedError {
        let step: String
        let status: OSStatus
        var errorDescription: String? { "\(step) (\(status))" }
    }

    /// Setup calls can block on a permission prompt, so they stay off the main
    /// thread and off the audio queue.
    private let control = DispatchQueue(label: "com.chaninlaw.Hark.capture-control")
    private let io = DispatchQueue(label: "com.chaninlaw.Hark.capture-io", qos: .userInteractive)
    private let log = Logger(subsystem: "com.chaninlaw.Hark", category: "Capture")
    private let buffer: RollingBuffer
    private let lastHeard = OSAllocatedUnfairLock(initialState: Date.distantPast)

    // Confined to `control`.
    private var running: (configuration: Configuration, rate: Double)?
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?

    init(buffer: RollingBuffer) { self.buffer = buffer }

    /// Makes sure capture runs with `configuration`, restarting it if the devices
    /// changed or sound stopped arriving. Cheap when all is well, so it is
    /// called on a timer.
    func ensureRunning(_ configuration: Configuration) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            control.async { [self] in
                done.resume(with: Result {
                    if let running, running.configuration == configuration,
                       AudioDevices.sampleRate(of: device) == running.rate,
                       lastHeard.withLock({ -$0.timeIntervalSinceNow }) < 6 { return }
                    tearDown()
                    do { try setUp(configuration) } catch { tearDown(); throw error }
                })
            }
        }
    }

    func stop() { control.async { [self] in tearDown() } }
    func stopAndWait() { control.sync { tearDown() } }

    // MARK: Control queue

    private func setUp(_ configuration: Configuration) throws {
        allowSystemSleep()
        var description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Hark",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
        ]
        if let uid = configuration.microphoneUID {
            description[kAudioAggregateDeviceMainSubDeviceKey] = uid
            description[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: uid]]
        }
        if configuration.includesSystemAudio {
            // Everything except Hark itself, or a preview would be recorded again.
            let everything = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            everything.bundleIDs = [Bundle.main.bundleIdentifier ?? ""]
            everything.isProcessRestoreEnabled = true
            everything.isPrivate = true
            try check("Could not listen to this Mac", AudioHardwareCreateProcessTap(everything, &tap))
            description[kAudioAggregateDeviceTapListKey] = [[
                kAudioSubTapUIDKey: everything.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]]
        }
        try check("Could not open the audio devices",
                  AudioHardwareCreateAggregateDevice(description as CFDictionary, &device))

        // Large buffers: nobody monitors this live, and fewer wake-ups save battery.
        var address = AudioDevices.address(kAudioDevicePropertyBufferFrameSize)
        var frames = UInt32(4096)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)

        guard let rate = AudioDevices.sampleRate(of: device), rate > 0, let mixer = Mixer(
            sampleRate: rate, hasMicrophone: configuration.microphoneUID != nil,
            hasSystemAudio: configuration.includesSystemAudio) else {
            throw Failure(step: "The audio device has no usable format", status: 0)
        }
        try check("Could not read audio", AudioDeviceCreateIOProcIDWithBlock(&procedure, device, io) {
            [buffer, lastHeard] _, input, _, _, _ in
            lastHeard.withLock { $0 = .now }
            if let mixed = mixer.mix(input) { buffer.append(mixed) }
        })
        try check("Could not start listening", AudioDeviceStart(device, procedure))
        lastHeard.withLock { $0 = .now }
        running = (configuration, rate)
        log.info("Listening at \(rate) Hz")
    }

    private func tearDown() {
        if let procedure {
            AudioDeviceStop(device, procedure)
            AudioDeviceDestroyIOProcID(device, procedure)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        procedure = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        if running != nil { buffer.breakRun() }
        running = nil
    }

    private func check(_ step: String, _ status: OSStatus) throws {
        guard status != noErr else { return }
        log.error("\(step, privacy: .public): \(status)")
        throw Failure(step: step, status: status)
    }

    /// Running audio normally keeps a Mac awake. Listening all day must not.
    private func allowSystemSleep() {
        var address = AudioDevices.address(kAudioHardwarePropertySleepingIsAllowed)
        var allowed = UInt32(1)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                   UInt32(MemoryLayout<UInt32>.size), &allowed)
    }
}

/// Folds the aggregate device's streams into the buffer's stereo format.
/// Used only from the audio queue.
final class Mixer: @unchecked Sendable {
    private let format: AVAudioFormat
    private let converter: AVAudioConverter?
    private let hasMicrophone: Bool
    private let hasSystemAudio: Bool

    init?(sampleRate: Double, hasMicrophone: Bool, hasSystemAudio: Bool) {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return nil }
        self.format = format
        self.hasMicrophone = hasMicrophone
        self.hasSystemAudio = hasSystemAudio
        converter = format == RollingBuffer.format ? nil : AVAudioConverter(from: format, to: RollingBuffer.format)
        if format != RollingBuffer.format, converter == nil { return nil }
    }

    /// Streams arrive microphone first, tap last, as interleaved floats.
    func mix(_ input: UnsafePointer<AudioBufferList>) -> AVAudioPCMBuffer? {
        let streams = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = streams.first, first.mNumberChannels > 0 else { return nil }
        let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / Int(first.mNumberChannels)
        guard frames > 0, let mixed = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let output = mixed.floatChannelData else { return nil }
        mixed.frameLength = AVAudioFrameCount(frames)
        for channel in 0..<2 { output[channel].update(repeating: 0, count: frames) }

        if hasSystemAudio, let system = streams.last {
            add(system, to: output, frames: frames, centred: false)
        }
        if hasMicrophone, streams.count > (hasSystemAudio ? 1 : 0) {
            add(first, to: output, frames: frames, centred: true)
        }
        for channel in 0..<2 {
            for i in 0..<frames { output[channel][i] = Self.limit(output[channel][i]) }
        }
        return convert(mixed)
    }

    private func add(_ stream: AudioBuffer, to output: UnsafePointer<UnsafeMutablePointer<Float>>,
                     frames: Int, centred: Bool) {
        guard let data = stream.mData?.assumingMemoryBound(to: Float.self) else { return }
        let channels = Int(stream.mNumberChannels)
        guard channels > 0, Int(stream.mDataByteSize) >= frames * channels * MemoryLayout<Float>.size else { return }
        let right = min(1, channels - 1)
        for i in 0..<frames {
            var l = data[i * channels], r = data[i * channels + right]
            if centred { l = (l + r) / 2; r = l }
            output[0][i] += l
            output[1][i] += r
        }
    }

    /// Leaves normal levels alone and rounds off peaks, so two loud sources
    /// together do not crackle.
    static func limit(_ x: Float) -> Float {
        let knee: Float = 0.8
        guard abs(x) > knee else { return x }
        let over = (abs(x) - knee) / (1 - knee)
        return (x < 0 ? -1 : 1) * (knee + (1 - knee) * tanh(over))
    }

    private func convert(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else { return source }
        // Spare room, so the converter never stops at a full buffer holding sound back.
        let capacity = Double(source.frameLength) * RollingBuffer.format.sampleRate / format.sampleRate + 1024
        guard let result = AVAudioPCMBuffer(pcmFormat: RollingBuffer.format,
                                            frameCapacity: AVAudioFrameCount(capacity)) else { return nil }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = source
        var error: NSError?
        converter.convert(to: result, error: &error) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        return error == nil && result.frameLength > 0 ? result : nil
    }
}
