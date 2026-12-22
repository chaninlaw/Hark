import AppKit
import KeyboardShortcuts
import SwiftUI

@main
struct HarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    /// The popover is the whole interface; SwiftUI only needs a scene to exist.
    var body: some Scene { Settings { EmptyView() } }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: HarkModel?
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Unit tests run inside the app and must not touch real audio.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        let model = HarkModel()
        let tips = TipStore(backend: StoreKitTips())
        tips.listen()
        let menuBar = MenuBarController(model: model, tips: tips)
        self.model = model
        self.menuBar = menuBar

        KeyboardShortcuts.onKeyUp(for: .quickSave) { Task { await model.quickSave() } }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)

        model.launch()
        if model.status == .welcome { menuBar.show() }
    }

    func applicationWillTerminate(_ notification: Notification) { model?.shutDown() }

    /// Opening Hark again from Finder or Spotlight shows the popover.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        menuBar?.show()
        return false
    }

    @objc private func willSleep() { model?.setAsleep(true) }
    @objc private func didWake() { model?.setAsleep(false) }
}
