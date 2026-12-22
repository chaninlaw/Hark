import AVFoundation
import AppKit
import SwiftUI
import Testing
@testable import Hark

/// App Store pictures, drawn from the real pages. Run `scripts/screenshots.sh`.
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["HARK_SCREENSHOTS"] != nil))
struct ScreenshotTests {
    private static let names = [
        "Pricing call with Mali", "Weekly standup", "Interview notes", "Client feedback", "Design review",
        "Biology lecture", "Podcast idea", "Budget questions", "Onboarding call", "Voice note", "Team retro", "Demo feedback",
    ]

    private func model(_ status: HarkModel.Status = .listening) throws -> (HarkModel, Clip) {
        let defaults = UserDefaults(suiteName: "HarkScreenshots")!
        defaults.removePersistentDomain(forName: "HarkScreenshots")
        let folder = FileManager.default.temporaryDirectory.appending(path: "HarkScreenshots-\(UUID().uuidString)/Hark")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let model = HarkModel(defaults: defaults, library: ClipLibrary(defaults: defaults, folder: folder), bufferDirectory: folder)
        var snapshot = BufferSnapshot()
        snapshot.end = 10_800 * 48_000
        snapshot.runs = [(0, Date.now.addingTimeInterval(-10_800))]
        snapshot.peaks = (0..<21_600).map { i in
            let t = Double(i)
            return Float(0.003 + 0.4 * pow(abs(sin(t * 0.37) * sin(t * 0.0113 + 1) * sin(t * 0.0021 + 2)), 3))
        }
        let clips = Self.names.enumerated().map { i, name in
            Clip(url: folder.appending(path: name + ".m4a"), date: .now.addingTimeInterval(-Double(i) * 16_000),
                 duration: Double(300 + i * 397 % 2400))
        }
        model.loadSample(status: status, snapshot: snapshot, selected: 900, clips: clips)
        return (model, clips[0])
    }

    /// A silent file, so the first clip can really play.
    private func writeSilence(_ clip: Clip) throws {
        let file = try AVAudioFile(forWriting: clip.url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000.0, AVNumberOfChannelsKey: 2])
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 480_000))
        buffer.frameLength = 480_000
        for _ in 0..<Int(clip.duration / 10) { try file.write(from: buffer) }
        file.close()
    }

    @Test func pictures() async throws {
        let (main, clip) = try model()
        try save("1-go-back", "Missed it?\nGo back.", "Hark keeps the last 3 hours of sound. Drag back to the moment and save it.") {
            MainPage(model: main, openClips: {}) {}
        }
        try writeSilence(clip)
        main.toggle(clip)
        main.scrub(clip, to: 130)
        main.finishScrubbing()
        try await Task.sleep(for: .milliseconds(300))
        main.refresh()
        try save("2-clips", "Find the part\nthat matters.", "Skim by ear, skip 15 seconds, or speed up. Then drag the file into any app.") {
            ClipsPage(model: main) {}
        }
        main.toggle(clip)
        try save("3-private", "Your sound stays\non your Mac.", "No account and no network access. Older sound is erased as new sound arrives.",
                 icon: "mark-paused") {
            WelcomePage(model: try! model(.welcome).0)
        }
        try save("4-settings", "You decide\nwhat it hears.", "Choose the sources, how long to keep sound, and a shortcut that saves from anywhere.") {
            SettingsPage(model: main, openSupport: {}) {}
        }
        // For the in-app purchase review only: store pictures must not show prices.
        let tips = TipStore(backend: FakeTips())
        await tips.load()
        try save("iap-review", "Every feature\nis free.", "Optional one-time tips unlock nothing.") {
            SupportPage(store: tips) {}
        }
    }

    private func save(_ name: String, _ headline: String, _ detail: String, icon: String = "mark",
                      @ViewBuilder page: () -> some View) throws {
        let size = CGSize(width: 960, height: 600), scale = 3
        let host = NSHostingView(rootView: Artboard(headline: headline, detail: detail, icon: icon, page: page())
            .frame(width: size.width, height: size.height))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame.size = size
        // Switches are grey in a window that isn't active.
        let window = KeyWindow(contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
                               styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.5)
        let width = Int(size.width) * scale, height = Int(size.height) * scale
        let drawn = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        drawn.size = size
        host.cacheDisplay(in: host.bounds, to: drawn)
        // The App Store refuses pictures with an alpha channel.
        let flat = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        flat.draw(try #require(drawn.cgImage), in: CGRect(x: 0, y: 0, width: width, height: height))
        let png = NSBitmapImageRep(cgImage: try #require(flat.makeImage())).representation(using: .png, properties: [:])
        Attachment.record(try #require(png), named: name + ".png")
    }
}

private final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// Words on graphite, and the open popover on a lime desktop.
private struct Artboard<Page: View>: View {
    let headline: String
    let detail: String
    let icon: String
    let page: Page

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                Text(headline).font(.system(size: 50, weight: .medium, design: .serif)).tracking(-0.8)
                Text(detail).font(.system(size: 19)).lineSpacing(4).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: 360, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 64)
            .frame(maxWidth: .infinity, alignment: .leading)
            desktop.frame(width: 460)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.ink)
        .environment(\.colorScheme, .dark)
        .environment(\.controlActiveState, .key)
    }

    private var desktop: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                Spacer()
                Image(icon).resizable().frame(width: 18, height: 18)
                    .frame(width: 32, height: 24).background(.white.opacity(0.4), in: .rect(cornerRadius: 6))
                Image(systemName: "wifi")
                Image(systemName: "magnifyingglass")
                Image(systemName: "switch.2")
            }
            .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
            .padding(.trailing, 24).frame(height: 32).background(.white.opacity(0.35))
            page
                .frame(width: Theme.width).tint(Theme.accent).background(Theme.background)
                .clipShape(.rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.16)) }
                .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
                .scaleEffect(1.12, anchor: .top)
                .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
        .background(Theme.accent)
    }
}
