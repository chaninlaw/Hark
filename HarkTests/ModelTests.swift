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
        #expect(TimeScale(window: 18000).marks.last == 18000)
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
}
