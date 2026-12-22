import AVFoundation

/// Facts that help fix a bug, put into a draft the user can edit. Hark sends
/// nothing itself: the draft opens in the mail app or the browser. Device and
/// clip names are left out because they can contain people's names.
struct BugReport {
    var version: String
    var system: String
    var model: String
    var microphone: String
    var macSound: String

    static let email = "chanin.lor@gmail.com"

    var summary: String {
        """
        Hark: \(version)
        macOS: \(system)
        Mac: \(model)
        Microphone: \(microphone)
        Sound from this Mac: \(macSound)
        """
    }

    var emailURL: URL {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = Self.email
        return parts.url([
            "subject": "Hark \(version): bug report",
            "body": """
                What happened:


                Steps to reproduce:


                --- Details (edit or remove anything) ---
                \(summary)
                """,
        ])
    }

    /// Fills the `details` field of `.github/ISSUE_TEMPLATE/bug_report.yml`.
    var issueURL: URL {
        URLComponents(string: "https://github.com/chaninlaw/Hark/issues/new")!
            .url(["template": "bug_report.yml", "details": summary])
    }
}

private extension URLComponents {
    /// Escapes "+" too, which web servers would read as a space.
    func url(_ query: KeyValuePairs<String, String>) -> URL {
        var copy = self
        copy.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        copy.percentEncodedQuery = copy.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return copy.url!
    }
}

extension BugReport {
    init(preferences: Preferences) {
        let info = Bundle.main.infoDictionary
        let os = ProcessInfo.processInfo.operatingSystemVersion
        version = "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
        system = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion) (\(Self.sysctl("kern.osversion")))"
        model = Self.sysctl("hw.model")
        let permission = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: "allowed"
        case .notDetermined: "not asked yet"
        default: "not allowed"
        }
        microphone = "\(preferences.usesMicrophone ? "on" : "off"), \(permission)"
        macSound = preferences.usesSystemAudio ? "on" : "off"
    }

    private static func sysctl(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return "?" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
