import AppKit
import KeyboardShortcuts
import Observation
import SwiftUI

/// The menu bar icon: left-click opens the popover, right-click a short menu.
@MainActor
final class MenuBarController: NSObject {
    private let model: HarkModel
    private let tips: TipStore
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()

    init(model: HarkModel, tips: TipStore) {
        self.model = model
        self.tips = tips
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        popover.behavior = .transient
        popover.animates = false
        popover.hasFullSizeContent = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        tips.window = { [weak self] in self?.popover.contentViewController?.view.window }
        // The payment sheet takes focus, which would close a transient popover.
        tips.keepOpen = { [weak self] in self?.popover.behavior = $0 ? .applicationDefined : .transient }
        observe()
    }

    func show() {
        guard let button = item.button, !popover.isShown else { return }
        // A fresh view each time, so it opens on the main page and stops
        // refreshing when closed.
        let host = NSHostingController(rootView: PopoverView(model: model, tips: tips))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            showMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            show()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if model.status != .welcome {
            let save = add("Save Last \(Spoken.duration(model.preferences.lastDuration))", #selector(save), to: menu)
            save.setShortcut(for: .quickSave)
            save.isEnabled = model.saveProgress == nil
            add(model.status == .paused ? "Resume Listening" : "Pause Listening", #selector(togglePause), to: menu)
            menu.addItem(.separator())
        }
        add("Quit Hark", #selector(quit), to: menu)
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    @discardableResult
    private func add(_ title: String, _ action: Selector, to menu: NSMenu) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    @objc private func save() { Task { await model.quickSave() } }
    @objc private func togglePause() { model.status == .paused ? model.resume() : model.pause() }
    @objc private func quit() { NSApp.terminate(nil) }

    /// Observation fires once per registration, so it registers again each time.
    private func observe() {
        withObservationTracking {
            let (image, label) = icon()
            item.button?.image = NSImage(named: image)
            item.button?.setAccessibilityLabel(label)
            item.button?.toolTip = label
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
        // A quick save that failed has nowhere else to show its reason.
        if model.alert != nil { show() }
    }

    private func icon() -> (NSImage.Name, String) {
        _ = model.alert
        if model.justSaved != nil { return ("mark-saved", "Hark, clip saved") }
        return switch model.status {
        case .listening, .starting: ("mark", "Hark, listening")
        case .welcome: ("mark-paused", "Hark, not listening yet")
        case .paused: ("mark-paused", "Hark, paused")
        case .failed(let reason): ("mark-paused", "Hark, \(reason)")
        }
    }
}

extension MenuBarController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
        model.popoverClosed()
    }
}
