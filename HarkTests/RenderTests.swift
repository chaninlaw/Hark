import AppKit
import SwiftUI
import Testing
@testable import Hark

/// Draws every page off screen and attaches the pictures to the test result.
@MainActor @Suite struct RenderTests {
    private func model(_ status: HarkModel.Status, minutes: Double, selected: TimeInterval, clips: Bool = true) -> HarkModel {
        let defaults = UserDefaults(suiteName: "HarkRender")!
        defaults.removePersistentDomain(forName: "HarkRender")
        let folder = FileManager.default.temporaryDirectory.appending(path: "HarkRender-\(UUID().uuidString)")
        let model = HarkModel(defaults: defaults, library: ClipLibrary(defaults: defaults, folder: folder), bufferDirectory: folder)
        var snapshot = BufferSnapshot()
        snapshot.end = Int64(minutes * 60 * 48_000)
        snapshot.runs = [(0, Date.now.addingTimeInterval(-minutes * 60))]
        snapshot.peaks = (0..<Int(minutes * 120)).map { i in
            let t = Double(i)
            return Float(0.003 + 0.4 * pow(abs(sin(t * 0.37) * sin(t * 0.0113 + 1) * sin(t * 0.0021 + 2)), 3))
        }
        model.loadSample(status: status, snapshot: snapshot, selected: selected, clips: clips ? [
            Clip(url: folder.appending(path: "Pricing call with Mali.m4a"), date: .now, duration: 1112),
            Clip(url: folder.appending(path: "Hark 2026-12-22 10.05.m4a"), date: .now, duration: 300),
        ] : [])
        return model
    }

    private func render(_ view: some View, _ name: String) throws {
        let host = NSHostingView(rootView: view.frame(width: Theme.width).foregroundStyle(Theme.text).tint(Theme.accent)
            .background(Theme.background).environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.2)
        let size = host.bounds.size
        #expect(size.height > 100)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        Attachment.record(try #require(bitmap.representation(using: .png, properties: [:])), named: name + ".png")
    }

    @Test func pages() async throws {
        try render(WelcomePage(model: model(.welcome, minutes: 0, selected: 0)), "1-welcome")
        try render(MainPage(model: model(.listening, minutes: 180, selected: 300), openClips: {}, openSupport: {}) {}, "2-main")
        try render(MainPage(model: model(.listening, minutes: 8, selected: 480, clips: false), openClips: {}, openSupport: {}) {}, "3-early")
        try render(SettingsPage(model: model(.listening, minutes: 180, selected: 300)) {}, "4-settings")
        try render(ClipsPage(model: model(.listening, minutes: 60, selected: 300)) {}, "5-clips")
        let tips = TipStore(backend: FakeTips())
        await tips.load()
        try render(SupportPage(store: tips) {}, "6-support")
        await tips.buy(tips.tips[0])
        try render(SupportPage(store: tips) {}, "7-support-thanks")
        let offline = FakeTips()
        offline.tips = []
        let none = TipStore(backend: offline)
        await none.load()
        try render(SupportPage(store: none) {}, "8-support-unavailable")
    }
}
