import CoreAudio
import Foundation
import IOKit

struct Microphone: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
}

/// Thin reads over the CoreAudio device list.
enum AudioDevices {
    static func microphones() -> [Microphone] {
        inputs().map { Microphone(id: $0.uid, name: $0.name) }
    }

    /// The chosen microphone, or the best automatic pick. Opening a Bluetooth
    /// headset's microphone drops its playback to call quality, so an app that
    /// listens all day uses the Mac's own microphone when there is one.
    static func microphoneUID(chosen: String?) -> String? {
        let inputs = inputs()
        if let chosen, inputs.contains(where: { $0.uid == chosen }) { return chosen }
        let preferred = inputs.first { $0.id == defaultInput() }
        if let preferred, !preferred.isBluetooth { return preferred.uid }
        if !isLidClosed(), let builtIn = inputs.first(where: \.isBuiltIn) { return builtIn.uid }
        return preferred?.uid ?? inputs.first?.uid
    }

    static func sampleRate(of device: AudioObjectID) -> Double? {
        read(device, kAudioDevicePropertyNominalSampleRate, Float64(0))
    }

    // MARK: Private

    private struct Input {
        let id: AudioObjectID
        let uid: String
        let name: String
        let transport: UInt32
        var isBluetooth: Bool {
            transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        }
        var isBuiltIn: Bool { transport == kAudioDeviceTransportTypeBuiltIn }
    }

    private static func inputs() -> [Input] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = Self.address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0,
                  let transport = read(id, kAudioDevicePropertyTransportType, UInt32(0)),
                  transport != kAudioDeviceTransportTypeAggregate,
                  let uid = string(id, kAudioDevicePropertyDeviceUID),
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            return Input(id: id, uid: uid, name: name, transport: transport)
        }
    }

    private static func defaultInput() -> AudioObjectID? {
        read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0))
    }

    /// The built-in microphone is cut off in hardware while the lid is shut.
    private static func isLidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let state = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)
        return state?.takeRetainedValue() as? Bool ?? false
    }

    static func address(_ selector: AudioObjectPropertySelector,
                        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T: BitwiseCopyable>(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        var address = address(selector)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func string(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}
