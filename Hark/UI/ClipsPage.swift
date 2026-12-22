import AppKit
import SwiftUI

/// Every saved clip, newest first.
struct ClipsPage: View {
    let model: HarkModel
    let close: () -> Void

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
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(model.clips) { ClipRow(model: model, clip: $0) }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 380)
            }
            UndoTrashRow(model: model)
            if let alert = model.alert { MessageRow(text: alert) { model.alert = nil } }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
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
    @State private var draft: String?
    @State private var isHovered = false
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 8) {
            let isPlaying = model.player.source == .clip(clip.url)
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
                Text(isPlaying ? "\(Spoken.clock(model.player.elapsed)) / \(Spoken.clock(clip.duration))"
                               : "\(Spoken.clock(clip.duration)), saved \(Spoken.time(clip.date))")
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
        .padding(.vertical, 4)
        .padding(.horizontal, -6)
        .background(Theme.accent.opacity(model.justSaved == clip.url ? 0.16 : 0),
                    in: .rect(cornerRadius: 8).inset(by: -4))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .draggable(clip.url)
        .contextMenu {
            Button("Rename", action: startRenaming)
            Button("Show in Finder", action: showInFinder)
            Divider()
            Button("Move to Trash", action: trash)
        }
        .accessibilityAction(named: "Move to Trash", trash)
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
