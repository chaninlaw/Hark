import SwiftUI

struct PopoverView: View {
    let model: HarkModel
    let tips: TipStore
    private enum Page { case main, clips, settings, support }
    @State private var page = Page.main

    var body: some View {
        Group {
            if model.status == .welcome {
                WelcomePage(model: model)
            } else {
                switch page {
                case .main: MainPage(model: model, openClips: openClips, openSupport: { page = .support },
                                     openSettings: { page = .settings })
                case .clips: ClipsPage(model: model) { page = .main }
                case .settings: SettingsPage(model: model) { page = .main }
                case .support: SupportPage(store: tips) { page = .main }
                }
            }
        }
        .frame(width: Theme.width)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .background(Theme.background, ignoresSafeAreaEdges: .all)
        .environment(\.colorScheme, .dark)
        .task {
            model.popoverOpened()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                model.refresh()
            }
        }
    }

    private func openClips() {
        page = .clips
        Task { await model.loadAllClips() }
    }
}

struct WelcomePage: View {
    let model: HarkModel

    var body: some View {
        VStack(spacing: 0) {
            Image("mark").resizable().scaledToFit().frame(width: 52, height: 52)
                .foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text("Missed it? Go back.")
                .font(.system(size: 26, weight: .medium, design: .serif)).padding(.top, 14)
            Text("Hark listens in the background and keeps the last 3 hours. When something is worth keeping, go back and save it.")
                .foregroundStyle(Theme.secondary).padding(.top, 8)
            VStack(alignment: .leading, spacing: 10) {
                Label("Sound stays on this Mac. Hark never goes online.", systemImage: "lock")
                Label("Older sound is erased as new sound arrives.", systemImage: "clock.arrow.circlepath")
                Label("Tell people before you record them. In many places it’s the law.", systemImage: "person.2")
            }
            .labelStyle(AlignedLabelStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 20)
            Button("Start listening") { model.resume() }
                .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            Text("macOS will ask to use your microphone and system audio.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).padding(.top, 10)
        }
        .font(.system(size: 13))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(EdgeInsets(top: 26, leading: 24, bottom: 18, trailing: 24))
    }
}

private struct AlignedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon.foregroundStyle(Theme.accent).frame(width: 20)
            configuration.title.multilineTextAlignment(.leading)
        }
    }
}

struct MainPage: View {
    let model: HarkModel
    let openClips: () -> Void
    let openSupport: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 38, weight: .medium, design: .serif).monospacedDigit())
                    .contentTransition(.numericText())
                HStack {
                    Text(subtitle).foregroundStyle(Theme.secondary)
                    Spacer()
                    if model.playhead != nil {
                        Button("Start here") { model.startAtPlayhead() }
                            .buttonStyle(LinkButtonStyle())
                            .help("Start the clip at the sound playing now")
                    }
                }
                .font(.system(size: 13).monospacedDigit())
            }
            .padding(.top, 12)
            TimelineStrip(model: model).padding(.top, 14)
            actions.padding(.top, 14)
            if let alert = model.alert { MessageRow(text: alert) { model.alert = nil } }
            if !model.clips.isEmpty || !model.trashed.isEmpty { clips.padding(.top, 16) }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
    }

    private var title: String {
        model.available < 1 ? "Just started" : "Last " + Spoken.duration(model.selected)
    }

    private var subtitle: String {
        if let date = model.playheadDate { return "Playing \(Spoken.time(date))" }
        guard model.available >= 1, let date = model.selectedDate else { return "Sound will appear here as you go." }
        return "From \(Spoken.time(date)) until now"
    }

    private var header: some View {
        HStack(spacing: 6) {
            Circle().fill(statusColor).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(statusText).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondary)
                .lineLimit(2)
            if model.isMicrophoneBlocked {
                Button("Allow…") { SystemSettings.open(.microphone) }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            Spacer()
            let isPaused = model.status == .paused
            Button(isPaused ? "Resume listening" : "Pause listening", systemImage: isPaused ? "record.circle" : "pause") {
                isPaused ? model.resume() : model.pause()
            }
            .help(isPaused ? "Resume listening" : "Pause listening")
            Button("Support Hark", systemImage: "heart", action: openSupport).help("Support Hark")
            Button("Settings", systemImage: "gearshape", action: openSettings)
                .help("Settings").keyboardShortcut(",")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(IconButtonStyle())
        .padding(.trailing, -6)
    }

    private var statusText: String {
        switch model.status {
        case .welcome, .starting: "Starting…"
        case .paused: "Paused"
        case .failed(let reason): reason
        case .listening: model.isMicrophoneBlocked ? "Listening to this Mac only" : "Listening"
        }
    }

    private var statusColor: Color {
        switch model.status {
        case .listening: model.isMicrophoneBlocked ? Theme.warning : Theme.accent
        case .failed: Theme.warning
        default: Theme.faint
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            let isPlaying = model.isPreviewing
            Button(isPlaying ? "Stop" : "Listen from here", systemImage: isPlaying ? "stop.fill" : "play.fill") {
                model.togglePreview()
            }
            .labelStyle(.iconOnly).buttonStyle(IconButtonStyle(size: 40, isFilled: true))
            .help(isPlaying ? "Stop" : "Listen from here")
            .disabled(!model.canSave)
            Button {
                model.alert = nil
                Task { await model.saveSelection() }
            } label: {
                Text(saveTitle).monospacedDigit()
            }
            .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            .disabled(!model.canSave)
        }
    }

    private var saveTitle: String {
        if let progress = model.saveProgress { return "Saving… \(Int(progress * 100))%" }
        return model.justSaved == nil ? "Save" : "Saved"
    }

    private var clips: some View {
        VStack(alignment: .leading, spacing: 2) {
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 6)
            ForEach(model.clips.prefix(HarkModel.recentClips)) { ClipRow(model: model, clip: $0) }
            UndoTrashRow(model: model)
            if model.clipCount > HarkModel.recentClips {
                Button("Show all \(model.clipCount)", action: openClips)
                    .buttonStyle(LinkButtonStyle()).font(.system(size: 13)).padding(.top, 6)
            }
        }
    }
}

struct MessageRow: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly).buttonStyle(IconButtonStyle(size: 22))
        }
        .font(.system(size: 12)).padding(.top, 10)
    }
}
