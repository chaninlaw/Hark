import Foundation

/// User choices, stored in UserDefaults.
struct Preferences: Equatable {
    var hasStarted = false
    var usesMicrophone = true
    var usesSystemAudio = true
    var microphoneUID: String?
    var window: TimeInterval = 10800
    var lastDuration: TimeInterval = 300

    /// Stops at 3 hours, the most sound the Gemini app takes at once.
    static let windows: [TimeInterval] = [900, 1800, 3600, 7200, 10800]

    init() {}

    init(from defaults: UserDefaults) {
        hasStarted = defaults.bool(forKey: "hasStarted")
        usesMicrophone = defaults.object(forKey: "usesMicrophone") as? Bool ?? true
        usesSystemAudio = defaults.object(forKey: "usesSystemAudio") as? Bool ?? true
        microphoneUID = defaults.string(forKey: "microphoneUID")
        window = min(defaults.object(forKey: "window") as? TimeInterval ?? window, Self.windows.last!)
        lastDuration = defaults.object(forKey: "lastDuration") as? TimeInterval ?? 300
    }

    func save(to defaults: UserDefaults) {
        defaults.set(hasStarted, forKey: "hasStarted")
        defaults.set(usesMicrophone, forKey: "usesMicrophone")
        defaults.set(usesSystemAudio, forKey: "usesSystemAudio")
        defaults.set(microphoneUID, forKey: "microphoneUID")
        defaults.set(window, forKey: "window")
        defaults.set(lastDuration, forKey: "lastDuration")
    }
}
