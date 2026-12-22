import AVFoundation
import Foundation

struct Clip: Identifiable, Equatable, Sendable {
    let url: URL
    let date: Date
    let duration: TimeInterval
    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }

    /// Splits clips, already newest first, into days.
    static func byDay(_ clips: [Clip]) -> [(day: Date, clips: [Clip])] {
        clips.reduce(into: []) { days, clip in
            let day = Calendar.current.startOfDay(for: clip.date)
            if days.last?.day == day { days[days.count - 1].clips.append(clip) } else { days.append((day, [clip])) }
        }
    }
}

struct TrashedClip: Equatable, Sendable {
    let original: URL
    let trashed: URL
    var name: String { original.deletingPathExtension().lastPathComponent }
}

/// The folder clips are saved to. Clips are plain files the user owns, so the
/// folder itself is the only record of them.
@MainActor
final class ClipLibrary {
    private let defaults: UserDefaults
    private static let bookmarkKey = "folderBookmark"
    private(set) var folder: URL
    /// Reading a duration opens the file, so each one is read once.
    private var durations: [URL: (modified: Date, seconds: TimeInterval)] = [:]

    init(defaults: UserDefaults = .standard, folder: URL? = nil) {
        self.defaults = defaults
        self.folder = folder ?? Self.savedFolder(defaults) ?? Self.defaultFolder
    }

    /// ~/Music/Hark. The sandbox reaches it through a link in the app's container.
    static var defaultFolder: URL {
        URL.musicDirectory.resolvingSymlinksInPath().appending(path: "Hark", directoryHint: .isDirectory)
    }

    func choose(_ url: URL) throws {
        let bookmark = try url.bookmarkData(options: .withSecurityScope)
        folder.stopAccessingSecurityScopedResource()
        defaults.set(bookmark, forKey: Self.bookmarkKey)
        folder = url
    }

    private static func savedFolder(_ defaults: UserDefaults) -> URL? {
        guard let data = defaults.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                 bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil }
        if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope) {
            defaults.set(fresh, forKey: bookmarkKey)
        }
        return url
    }

    /// A free file URL named after when the sound happened.
    func destination(for start: Date) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = start.formatted(.verbatim(
            "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        return free("Hark \(stamp)")
    }

    func rename(_ clip: Clip, to name: String) throws -> URL {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        guard !clean.isEmpty, !clean.hasPrefix("."), clean != clip.name else { return clip.url }
        let target = free(clean)
        try FileManager.default.moveItem(at: clip.url, to: target)
        return target
    }

    /// The Mac's own Trash, so the clip can also be put back from Finder.
    func trash(_ clip: Clip) throws -> TrashedClip {
        var result: NSURL?
        try FileManager.default.trashItem(at: clip.url, resultingItemURL: &result)
        guard let trashed = result as URL? else { throw CocoaError(.fileNoSuchFile) }
        return TrashedClip(original: clip.url, trashed: trashed)
    }

    func restore(_ clip: TrashedClip) throws {
        let taken = FileManager.default.fileExists(atPath: clip.original.path(percentEncoded: false))
        try FileManager.default.moveItem(at: clip.trashed, to: taken ? free(clip.name) : clip.original)
    }

    /// The newest clips, and how many there are in all.
    func newest(_ limit: Int) async -> (clips: [Clip], total: Int) {
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        let all = files.filter { $0.pathExtension.lowercased() == "m4a" }
            .map { url in
                let values = try? url.resourceValues(forKeys: keys)
                return (url: url, created: values?.creationDate ?? .distantPast,
                        modified: values?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.created > $1.created }
        var clips: [Clip] = []
        for file in all.prefix(limit) {
            var seconds = durations[file.url].flatMap { $0.modified == file.modified ? $0.seconds : nil }
            if seconds == nil { seconds = try? await AVURLAsset(url: file.url).load(.duration).seconds }
            guard let seconds else { continue }
            durations[file.url] = (file.modified, seconds)
            clips.append(Clip(url: file.url, date: file.created, duration: seconds))
        }
        return (clips, all.count)
    }

    private func free(_ name: String) -> URL {
        var url = folder.appending(path: name + ".m4a")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            url = folder.appending(path: "\(name) \(n).m4a")
            n += 1
        }
        return url
    }
}
