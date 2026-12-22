import AppKit
import KeyboardShortcuts
import ServiceManagement
import SwiftUI

extension KeyboardShortcuts.Name {
    static let quickSave = Self("quickSave", default: .init(.s, modifiers: [.control, .option]))
}

enum SystemSettings {
    enum Pane: String { case microphone = "Privacy_Microphone", systemAudio = "Privacy_AudioCapture" }

    static func open(_ pane: Pane) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane.rawValue)")!)
    }
}

/// Pages in `site/`. The App Store requires the privacy policy to be reachable
/// from inside the app. They open in the browser, so Hark itself stays offline.
enum WebPage: String {
    case help = "", privacy = "privacy.html"

    var url: URL { URL(string: "https://hark.nin-070.workers.dev/" + rawValue)! }
    func open() { NSWorkspace.shared.open(url) }
}

struct SettingsPage: View {
    @Bindable var model: HarkModel
    let close: () -> Void
    @State private var microphones: [Microphone] = []
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var confirmsErase = false
    @State private var folder = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button("Back", systemImage: "chevron.left", action: close)
                    .labelStyle(.iconOnly).buttonStyle(IconButtonStyle()).keyboardShortcut(.cancelAction)
                Text("Settings").font(.system(size: 17, weight: .medium, design: .serif))
            }
            .padding(.leading, -8).padding(.bottom, 8)

            row("Microphone") {
                Toggle("Microphone", isOn: $model.preferences.usesMicrophone)
                    .disabled(!model.preferences.usesSystemAudio)
            }
            if model.preferences.usesMicrophone {
                row("Input") {
                    Picker("Input", selection: $model.preferences.microphoneUID) {
                        Text("Automatic").tag(String?.none)
                        ForEach(microphones) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .frame(maxWidth: 170, alignment: .trailing)
                }
            }
            row("Sound from this Mac") {
                Toggle("Sound from this Mac", isOn: $model.preferences.usesSystemAudio)
                    .disabled(!model.preferences.usesMicrophone)
            }
            if model.preferences.usesSystemAudio {
                HStack(spacing: 4) {
                    Text("Calls sound silent?").foregroundStyle(Theme.secondary)
                    Button("Check permission") { SystemSettings.open(.systemAudio) }
                        .buttonStyle(.plain).foregroundStyle(Theme.accent)
                }
                .font(.system(size: 11)).padding(.bottom, 8)
            }
            divider
            row("Keep the last") {
                Picker("Keep the last", selection: $model.preferences.window) {
                    ForEach(Preferences.windows, id: \.self) { Text(Spoken.duration($0)).tag($0) }
                }
                .fixedSize()
            }
            row("Save clips to") {
                Button(folder, action: chooseFolder).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
            row("Save from anywhere") { KeyboardShortcuts.Recorder(for: .quickSave) }
            row("Open at login") { Toggle("Open at login", isOn: $opensAtLogin) }
            HStack(spacing: 14) {
                Text("Report a bug").accessibilityHidden(true)
                Spacer()
                Button("Email") { NSWorkspace.shared.open(BugReport(preferences: model.preferences).emailURL) }
                    .help("Open a draft in your mail app. Nothing is sent until you send it.")
                    .accessibilityLabel("Report a bug by email")
                Button("GitHub") { NSWorkspace.shared.open(BugReport(preferences: model.preferences).issueURL) }
                    .help("Open a public issue form in your browser. Nothing is sent until you submit it.")
                    .accessibilityLabel("Report a bug on GitHub, public")
            }
            .buttonStyle(LinkButtonStyle())
            .frame(minHeight: 34)
            HStack(spacing: 14) {
                Text("About Hark").accessibilityHidden(true)
                Spacer()
                Button("Help") { WebPage.help.open() }.help("Open Hark’s help page in your browser")
                Button("Privacy policy") { WebPage.privacy.open() }.help("Open the privacy policy in your browser")
            }
            .buttonStyle(LinkButtonStyle())
            .frame(minHeight: 34)
            divider
            HStack {
                if confirmsErase {
                    Text("Erase unsaved sound?")
                    Spacer()
                    Button("Cancel") { confirmsErase = false }
                    Button("Erase", role: .destructive) { model.eraseBuffer(); confirmsErase = false }
                } else {
                    Button("Erase unsaved sound…") { confirmsErase = true }.disabled(model.saveProgress != nil)
                    Spacer()
                    Button("Quit Hark") { NSApp.terminate(nil) }
                }
            }
            .padding(.top, 10)
        }
        .font(.system(size: 13))
        .controlSize(.small)
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
        .onAppear {
            microphones = AudioDevices.microphones()
            folder = model.library.folder.lastPathComponent
        }
        .onChange(of: opensAtLogin) { _, enabled in
            do {
                try enabled ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            } catch {
                model.alert = error.localizedDescription
                opensAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 4)
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title).accessibilityHidden(true)
            Spacer()
            control().labelsHidden().toggleStyle(.switch)
        }
        .frame(minHeight: 34)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save clips here"
        panel.directoryURL = model.library.folder
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            await model.chooseFolder(url)
            folder = model.library.folder.lastPathComponent
        }
    }
}
