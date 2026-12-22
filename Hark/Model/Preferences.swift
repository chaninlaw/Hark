import Foundation

/// User choices, stored in UserDefaults.
struct Preferences: Equatable {
    var hasStarted = false
    var usesMicrophone = true
    var usesSystemAudio = true
    var microphoneUID: String?
    var window: TimeInterval = 10800
    var lastDuration: TimeInterval = 300
    var clipSpeed = 1.0
    var clipVolume = 1.0

    /// Stops at 3 hours, the most sound the Gemini app takes at once.
    static let windows: [TimeInterval] = [900, 1800, 3600, 7200, 10800]

    static let speeds = [0.5, 0.75, 1, 1.25, 1.5, 2]

    init() {}

    init(from defaults: UserDefaults) {
        hasStarted = defaults.bool(forKey: "hasStarted")
        usesMicrophone = defaults.object(forKey: "usesMicrophone") as? Bool ?? true
        usesSystemAudio = defaults.object(forKey: "usesSystemAudio") as? Bool ?? true
        microphoneUID = defaults.string(forKey: "microphoneUID")
        window = min(defaults.object(forKey: "window") as? TimeInterval ?? window, Self.windows.last!)
        lastDuration = defaults.object(forKey: "lastDuration") as? TimeInterval ?? 300
        clipSpeed = Self.speeds.first { $0 == defaults.double(forKey: "clipSpeed") } ?? 1
        clipVolume = min(max(defaults.object(forKey: "clipVolume") as? Double ?? 1, 0), 1)
    }

    func save(to defaults: UserDefaults) {
        defaults.set(hasStarted, forKey: "hasStarted")
        defaults.set(usesMicrophone, forKey: "usesMicrophone")
        defaults.set(usesSystemAudio, forKey: "usesSystemAudio")
        defaults.set(microphoneUID, forKey: "microphoneUID")
        defaults.set(window, forKey: "window")
        defaults.set(lastDuration, forKey: "lastDuration")
        defaults.set(clipSpeed, forKey: "clipSpeed")
        defaults.set(clipVolume, forKey: "clipVolume")
    }
}
