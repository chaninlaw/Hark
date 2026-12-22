import AppKit
import SwiftUI

/// Every saved clip, newest first, under the day it was saved.
struct ClipsPage: View {
    let model: HarkModel
    let close: () -> Void
    @State var search = ""

    /// About as many as fit without scrolling. Fewer need no search.
    private var showsSearch: Bool { model.clipCount > 9 || !search.isEmpty }
    private var found: [Clip] {
        let words = search.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? model.clips : model.clips.filter { $0.name.localizedStandardContains(words) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button("Back", systemImage: "chevron.left", action: close)
                    .labelStyle(.iconOnly).buttonStyle(IconButtonStyle())
                Text("Saved clips").font(.system(size: 17, weight: .medium, design: .serif))
            }
            .padding(.leading, -8).padding(.bottom, 8)
            if model.clips.isEmpty {
                Text("No saved clips.").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    .padding(.vertical, 12)
            } else {
                if showsSearch { SearchField(text: $search).padding(.bottom, 4) }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if found.isEmpty {
                            Text("No clip has “\(search)” in its name.").font(.system(size: 13))
                                .foregroundStyle(Theme.secondary).padding(.vertical, 12)
                        }
                        ForEach(Clip.byDay(found), id: \.day) { day, clips in
                            Text(Spoken.day(day)).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                                .padding(.top, 12).padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(clips) { ClipRow(model: model, clip: $0, isUnderDay: true) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)
                .scrollBounceBehavior(.basedOnSize)
                // A steady height, so the window doesn't jump while typing.
                .frame(height: showsSearch ? 380 : nil)
                .frame(maxHeight: 380)
            }
            UndoTrashRow(model: model)
            if let alert = model.alert { MessageRow(text: alert) { model.alert = nil } }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary).accessibilityHidden(true)
            // AppKit draws its own prompt at full strength, like typed text.
            TextField("Search clips", text: $text, prompt: Text(verbatim: ""))
                .textFieldStyle(.plain).onExitCommand { text = "" }
                .background(alignment: .leading) {
                    if text.isEmpty { Text("Search clips").foregroundStyle(Theme.secondary).accessibilityHidden(true) }
                }
            if !text.isEmpty {
                Button("Clear search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(IconButtonStyle(size: 22))
            }
        }
        .font(.system(size: 13))
        .padding(.leading, 10).padding(.trailing, 4).frame(height: 32)
        .background(Theme.hairline, in: .rect(cornerRadius: 8))
    }
}

/// Says what was just trashed and puts it back.
struct UndoTrashRow: View {
    let model: HarkModel

    var body: some View {
        if let last = model.trashed.last {
            HStack {
                Text("“\(last.name)” is in the Trash").foregroundStyle(Theme.secondary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Undo") { Task { await model.undoTrash() } }.buttonStyle(LinkButtonStyle())
            }
            .font(.system(size: 12)).padding(.top, 8)
        }
    }
}

/// A saved clip: play it, click its name to rename, drag it anywhere, or trash it.
struct ClipRow: View {
    let model: HarkModel
    let clip: Clip
    /// The day is already in a heading above.
    var isUnderDay = false
    @State private var draft: String?
    @State private var isHovered = false
    @FocusState private var isEditing: Bool

    private var isPlaying: Bool { model.player.source == .clip(clip.url) }
    private var savedAt: String {
        isUnderDay ? clip.date.formatted(date: .omitted, time: .shortened) : Spoken.time(clip.date)
    }

    var body: some View {
        VStack(spacing: 2) {
            row
            // Outside the row, whose drag carries the file to another app.
            if isPlaying { ClipControls(model: model, clip: clip).padding(.trailing, 6) }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, -6)
        .background(Theme.accent.opacity(model.justSaved == clip.url ? 0.16 : 0),
                    in: .rect(cornerRadius: 8).inset(by: -4))
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Rename", action: startRenaming)
            Button("Show in Finder", action: showInFinder)
            Divider()
            Button("Move to Trash", action: trash)
        }
        .accessibilityAction(named: "Move to Trash", trash)
    }

    private var row: some View {
        HStack(spacing: 8) {
            Button(isPlaying ? "Stop" : "Play \(clip.name)", systemImage: isPlaying ? "stop.fill" : "play.fill") {
                model.toggle(clip)
            }
            VStack(alignment: .leading, spacing: 1) {
                if draft != nil {
                    TextField("Name", text: Binding { draft ?? "" } set: { draft = $0 })
                        .textFieldStyle(.plain).focused($isEditing)
                        .onSubmit(commit).onExitCommand { draft = nil }
                        .onChange(of: isEditing) { if !isEditing { commit() } }
                } else {
                    Button(clip.name, action: startRenaming)
                        .buttonStyle(.plain).help("Rename").lineLimit(1).truncationMode(.middle)
                }
                Text(isPlaying ? "\(Spoken.clock(model.clipPosition)) / \(Spoken.clock(clip.duration))"
                               : "\(Spoken.clock(clip.duration)), saved \(savedAt)")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.secondary)
            }
            .font(.system(size: 13))
            Spacer(minLength: 0)
            Button("Move to Trash", systemImage: "trash", action: trash)
                .help("Move to Trash").opacity(isHovered ? 1 : 0)
            Button("Show in Finder", systemImage: "folder", action: showInFinder)
                .help("Show in Finder")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(IconButtonStyle())
        .contentShape(.rect)
        .draggable(clip.url)
    }

    private func startRenaming() {
        draft = clip.name
        isEditing = true
    }

    private func showInFinder() { NSWorkspace.shared.activateFileViewerSelecting([clip.url]) }
    private func trash() { Task { await model.trash(clip) } }

    private func commit() {
        guard let name = draft else { return }
        draft = nil
        Task { await model.rename(clip, to: name) }
    }
}

/// One line, like a video player. The volume and speed buttons swap the line for
/// their own control, so the row never grows.
struct ClipControls: View {
    enum Line { case player, volume, speeds }

    let model: HarkModel
    let clip: Clip
    @State var line = Line.player

    var body: some View {
        HStack(spacing: 4) {
            switch line {
            case .player: player
            case .volume: volume
            case .speeds: speeds
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(IconButtonStyle())
        .frame(height: 28)
    }

    @ViewBuilder private var player: some View {
        Button("Back 15 seconds", systemImage: "gobackward.15") { model.skip(clip, by: -15) }
            .buttonStyle(IconButtonStyle(symbolScale: 0.6)).help("Back 15 seconds")
        Button("Forward 15 seconds", systemImage: "goforward.15") { model.skip(clip, by: 15) }
            .buttonStyle(IconButtonStyle(symbolScale: 0.6)).help("Forward 15 seconds")
        LineSlider(value: model.clipPosition / max(clip.duration, 0.1), label: "Position in \(clip.name)",
                   spokenValue: Spoken.duration(model.clipPosition)) {
            model.scrub(clip, to: $0 * clip.duration)
        } onEnd: {
            model.finishScrubbing()
        } onStep: {
            model.skip(clip, by: $0 * max(5, clip.duration / 60))
        }
        .padding(.horizontal, 6)
        Button("Volume", systemImage: volumeSymbol) { line = .volume }.help("Volume")
        Button(Self.label(model.preferences.clipSpeed)) { line = .speeds }
            .buttonStyle(SpeedButtonStyle(isChosen: true)).frame(width: 48)
            .help("Playback speed")
            .accessibilityLabel("Playback speed, \(Self.label(model.preferences.clipSpeed))")
    }

    @ViewBuilder private var volume: some View {
        let level = model.preferences.clipVolume
        Image(systemName: volumeSymbol).font(.system(size: 13)).foregroundStyle(Theme.accent)
            .frame(width: 28).accessibilityHidden(true)
        LineSlider(value: level, label: "Volume", spokenValue: level.formatted(.percent.precision(.fractionLength(0)))) {
            setVolume($0)
        } onEnd: {} onStep: {
            setVolume(level + $0 * 0.1)
        }
        Text(level.formatted(.percent.precision(.fractionLength(0))))
            .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondary)
            .frame(width: 42, alignment: .trailing).accessibilityHidden(true)
        Button("Done", systemImage: "checkmark") { line = .player }.help("Done")
    }

    private var speeds: some View {
        HStack(spacing: 2) {
            ForEach(Preferences.speeds, id: \.self) { speed in
                let isChosen = model.preferences.clipSpeed == speed
                Button(Self.label(speed)) {
                    model.preferences.clipSpeed = speed
                    line = .player
                }
                .buttonStyle(SpeedButtonStyle(isChosen: isChosen))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Playback speed")
    }

    private static func label(_ speed: Double) -> String { speed.formatted() + "×" }

    private var volumeSymbol: String {
        switch model.preferences.clipVolume {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    private func setVolume(_ level: Double) {
        model.preferences.clipVolume = (min(max(level, 0), 1) * 100).rounded() / 100
    }
}

/// A thin line to drag along. Values run from 0 to 1.
private struct LineSlider: View {
    let value: Double
    let label: String
    let spokenValue: String
    let onDrag: (Double) -> Void
    let onEnd: () -> Void
    /// 1 or -1, from the arrow keys and VoiceOver.
    let onStep: (Double) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let x = width * min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.faint).frame(height: 4)
                Capsule().fill(Theme.accent).frame(width: x, height: 4)
                Circle().fill(Theme.text).frame(width: 12, height: 12)
                    .overlay { if isFocused { Circle().stroke(Theme.accent, lineWidth: 2).padding(-3) } }
                    .offset(x: min(max(x - 6, 0), width - 12))
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                // Whole points, so a hand held still stays on one value.
                onDrag(min(max(drag.location.x.rounded() / width, 0), 1))
            }.onEnded { _ in onEnd() })
        }
        .focusable().focused($isFocused).focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .left: onStep(-1)
            case .right: onStep(1)
            default: break
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue)
        .accessibilityAdjustableAction { onStep($0 == .increment ? 1 : -1) }
    }
}

private struct SpeedButtonStyle: ButtonStyle {
    let isChosen: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: isChosen ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(isChosen ? Theme.accent : Theme.secondary)
            .frame(maxWidth: .infinity, minHeight: 24)
            .background(Theme.text.opacity(configuration.isPressed ? 0.2 : isChosen ? 0.12 : isHovered ? 0.08 : 0),
                        in: .capsule)
            .contentShape(.capsule)
            .onHover { isHovered = $0 }
    }
}
