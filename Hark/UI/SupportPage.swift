import SwiftUI

/// One-time tips. App Store rules allow "tip" and "support", never "donate".
struct SupportPage: View {
    let store: TipStore
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button("Back", systemImage: "chevron.left", action: close)
                    .labelStyle(.iconOnly).buttonStyle(IconButtonStyle()).keyboardShortcut(.cancelAction)
                Text("Support Hark").font(.system(size: 17, weight: .medium, design: .serif))
            }
            .padding(.leading, -8).padding(.bottom, 8)
            Text("If Hark saved something you needed, a tip helps keep it going. Tips are one-time and unlock nothing.")
                .foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            tips
            note.padding(.top, 12)
        }
        .font(.system(size: 13))
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
        .task { await store.load() }
        .onDisappear { store.clearNotes() }
    }

    @ViewBuilder private var tips: some View {
        switch store.phase {
        case .idle, .loading:
            rows(["Small tip", "Medium tip", "Large tip"].map { Tip(id: $0, name: $0, displayPrice: "00.00", price: 0) })
                .redacted(reason: .placeholder).disabled(true)
                .accessibilityElement(children: .ignore).accessibilityLabel("Loading tips")
        case .unavailable:
            Text("Tips are unavailable right now. Try again later.").foregroundStyle(Theme.warning)
        case .ready, .buying, .pending:
            rows(store.tips).disabled(store.isBuying)
        }
    }

    private func rows(_ tips: [Tip]) -> some View {
        VStack(spacing: 6) {
            ForEach(tips) { tip in
                Button { Task { await store.buy(tip) } } label: {
                    HStack {
                        Text(tip.name)
                        Spacer()
                        if store.phase == .buying(tip.id) {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(tip.displayPrice).fontWeight(.semibold).monospacedDigit()
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityLabel("\(tip.name), \(tip.displayPrice)")
            }
        }
    }

    @ViewBuilder private var note: some View {
        if store.showsThanks {
            Label("Thank you for supporting Hark.", systemImage: "heart.fill").foregroundStyle(Theme.accent)
        } else if store.didFail {
            Text("The tip didn’t go through. Please try again.").foregroundStyle(Theme.warning)
        } else if store.phase == .pending {
            Label("Waiting for approval…", systemImage: "hourglass").foregroundStyle(Theme.secondary)
        }
    }
}

private struct RowButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 14).frame(minHeight: 40)
            .background(Theme.text.opacity(configuration.isPressed ? 0.2 : isHovered && isEnabled ? 0.14 : 0.08),
                        in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
            .onHover { isHovered = $0 }
    }
}
