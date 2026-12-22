import Foundation
import Testing
@testable import Hark

@Suite struct TimeScaleTests {
    @Test func positionsRoundTrip() {
        let scale = TimeScale(window: 3600)
        for seconds in [0.0, 60, 300, 900, 3600] {
            #expect(abs(scale.secondsAgo(at: scale.position(of: seconds)) - seconds) < 0.001)
        }
    }

    @Test func recentMinutesGetTheRoom() {
        #expect(TimeScale(window: 3600).position(of: 300) > 0.35)
    }

    @Test func marksFitTheWindow() {
        #expect(TimeScale(window: 900).marks == [60, 300, 900])
        #expect(TimeScale(window: 10800).marks.last == 10800)
    }

    @Test func durationsReadNaturally() {
        #expect(Spoken.duration(45) == "45 sec")
        #expect(Spoken.duration(300) == "5 min")
        #expect(Spoken.duration(312) == "5 min 12 sec")
        #expect(Spoken.duration(912) == "15 min")
        #expect(Spoken.duration(3600) == "1 hr")
        #expect(Spoken.duration(3900) == "1 hr 5 min")
        #expect(TimeScale.snapped(308) == 315)
        #expect(TimeScale.snapped(1) == 5)
    }

    @Test func daysAreNeverAmbiguous() throws {
        let calendar = Calendar.current
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 1)))
        func ago(_ days: Int) throws -> Date { try #require(calendar.date(byAdding: .day, value: -days, to: now)) }
        #expect(Spoken.day(now, now: now) == "Today")
        #expect(try Spoken.day(ago(1), now: now) == "Yesterday")
        #expect(try Spoken.day(ago(7), now: now) != Spoken.day(ago(14), now: now))
        #expect(try Spoken.time(ago(7), now: now) != Spoken.time(ago(14), now: now))
        #expect(try Spoken.day(ago(365), now: now).contains("2025"))
        let clips = try [0, 0, 1, 8].map { Clip(url: URL(filePath: "/\($0)"), date: try ago($0), duration: 1) }
        #expect(Clip.byDay(clips).map(\.clips.count) == [2, 1, 1])
    }
}

@Suite struct PreferencesTests {
    @Test func keepsThreeHoursUntilTheUserChooses() throws {
        let name = "HarkPreferences-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(Preferences(from: defaults).window == 10800)
        #expect(Preferences.windows.contains(Preferences().window))
        defaults.set(3600.0, forKey: "window")
        #expect(Preferences(from: defaults).window == 3600)
        // Hark used to offer 5 hours.
        defaults.set(18000.0, forKey: "window")
        defaults.set(7.0, forKey: "clipSpeed")
        #expect(Preferences(from: defaults).clipSpeed == 1)
        #expect(Preferences(from: defaults).clipVolume == 1)
        defaults.set(-3.0, forKey: "clipVolume")
        #expect(Preferences(from: defaults).clipVolume == 0)
        #expect(Preferences(from: defaults).window == 10800)
    }
}

@MainActor @Suite struct ClipLibraryTests {
    @Test func neverOverwritesAndCleansNames() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = ClipLibrary(folder: folder)
        let first = try library.destination(for: Date(timeIntervalSince1970: 0))
        try Data().write(to: first)
        let second = try library.destination(for: Date(timeIntervalSince1970: 0))
        #expect(first != second)
        let clip = Clip(url: first, date: .now, duration: 1)
        #expect(try library.rename(clip, to: "  ").lastPathComponent == first.lastPathComponent)
        #expect(try library.rename(clip, to: "Client/call 3:15").lastPathComponent == "Client-call 3.15.m4a")
    }

    @Test func trashedClipsComeBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = ClipLibrary(folder: folder)
        let url = try library.destination(for: Date(timeIntervalSince1970: 0))
        try Data([1]).write(to: url)
        let clip = Clip(url: url, date: .now, duration: 1)
        let first = try library.trash(clip)
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        // A new clip took the name while the old one was in the Trash.
        try Data([2]).write(to: url)
        try library.restore(first)
        #expect(try Data(contentsOf: url) == Data([2]))
        #expect(await library.newest(1).total == 2)
    }
}
