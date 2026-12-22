import SwiftUI

/// One-time tips, picked by dragging along a waveform as on the main page.
/// App Store rules allow "tip" and "support", never "donate".
struct SupportPage: View {
    let store: TipStore
    let close: () -> Void
    @State private var picked: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Button("Back", systemImage: "chevron.left", action: close)
                    .labelStyle(.iconOnly).buttonStyle(IconButtonStyle()).keyboardShortcut(.cancelAction)
                Text("Support Hark").font(.system(size: 17, weight: .medium, design: .serif))
            }
            .padding(.leading, -8).padding(.bottom, 12)
            Text(title)
                .font(store.showsThanks ? .system(size: 34, weight: .medium, design: .serif)
                                        : .system(size: 34, weight: .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(height: 42)
                .redacted(reason: isLoading ? .placeholder : [])
            Text(subtitle).foregroundStyle(Theme.secondary)
            TipStrip(tips: store.tips, index: index, isFull: store.showsThanks, select: select)
                .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: index)
                .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: store.showsThanks)
                .disabled(store.tips.isEmpty || store.isBuying)
                .padding(.top, 14)
            Text("Every feature is free. A tip helps keep Hark going.")
                .foregroundStyle(Theme.secondary).padding(.top, 12)
            button.padding(.top, 14)
            note.font(.system(size: 11)).foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity, minHeight: 16).padding(.top, 8)
        }
        .font(.system(size: 13))
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
        .task { await store.load() }
        .onDisappear { store.clearNotes() }
    }

    /// The middle tip until the user picks one.
    private var index: Int { min(picked ?? store.tips.count / 2, max(store.tips.count - 1, 0)) }
    private var tip: Tip? { store.tips.isEmpty ? nil : store.tips[index] }
    private var isLoading: Bool { store.phase == .idle || store.phase == .loading }

    private var title: String {
        if store.showsThanks { return "Thank you!" }
        return tip?.displayPrice ?? (isLoading ? "00.00" : "No tips right now")
    }

    private var subtitle: String {
        if store.showsThanks { return "You’re helping keep Hark going." }
        return tip?.name ?? (isLoading ? "Loading tips…" : "The App Store didn’t answer. Try again later.")
    }

    private func select(_ index: Int) {
        guard index != self.index || store.showsThanks || store.didFail else { return }
        store.clearNotes()
        picked = index
    }

    private var button: some View {
        Button {
            Task {
                if let tip { await store.buy(tip) } else { await store.load() }
            }
        } label: {
            if store.isBuying || isLoading {
                ProgressView().controlSize(.small).accessibilityLabel(isLoading ? "Loading tips" : "Buying")
            } else {
                Text(tip == nil ? "Try again" : store.showsThanks ? "Tip again" : "Leave a tip")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(store.isBuying || isLoading)
        .accessibilityHint(tip.map { "\($0.name), \($0.displayPrice)" } ?? "")
    }

    @ViewBuilder private var note: some View {
        if store.didFail {
            Text("The tip didn’t go through. Please try again.").foregroundStyle(Theme.warning)
        } else if store.phase == .pending {
            Label("Waiting for approval…", systemImage: "hourglass")
        } else {
            Text("One-time. Tips unlock nothing.")
        }
    }
}

/// The handle stops only at real prices, so it never suggests a custom amount.
private struct TipStrip: View {
    let tips: [Tip]
    let index: Int
    let isFull: Bool
    let select: (Int) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geometry in
                TipWave(fill: isFull ? 1 : tips.isEmpty ? 0 : Self.stop(index, of: tips.count),
                        handle: isFull || tips.isEmpty ? 0 : 1)
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        select(Self.nearest(to: drag.location.x / geometry.size.width, of: tips.count))
                    })
            }
            .frame(height: 76)
            GeometryReader { geometry in
                ForEach(Array(tips.enumerated()), id: \.element.id) { i, tip in
                    Button(tip.displayPrice) { select(i) }
                        .buttonStyle(.plain)
                        .fontWeight(i == index && !isFull ? .semibold : .regular)
                        .foregroundStyle(i == index && !isFull ? Theme.text : Theme.secondary)
                        .fixedSize()
                        .frame(minWidth: 44, minHeight: 20).contentShape(.rect)
                        .position(x: min(geometry.size.width * Self.stop(i, of: tips.count), geometry.size.width - 16), y: 8)
                }
            }
            .font(.system(size: 11).monospacedDigit())
            .frame(height: 16)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .overlay(alignment: .top) {
            if isFocused {
                RoundedRectangle(cornerRadius: 8).stroke(Theme.accent.opacity(0.35))
                    .frame(height: 84).padding(.horizontal, -6).offset(y: -4).allowsHitTesting(false)
            }
        }
        .onMoveCommand { direction in
            switch direction {
            case .left: step(-1)
            case .right: step(1)
            default: break
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tip size")
        .accessibilityValue(tips.isEmpty ? "" : "\(tips[index].name), \(tips[index].displayPrice)")
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    private func step(_ by: Int) {
        guard tips.indices.contains(index + by) else { return }
        select(index + by)
    }

    static func stop(_ index: Int, of count: Int) -> Double {
        count > 1 ? 0.18 + 0.76 * Double(index) / Double(count - 1) : 0.56
    }

    static func nearest(to x: Double, of count: Int) -> Int {
        (0..<count).min { abs(stop($0, of: count) - x) < abs(stop($1, of: count) - x) } ?? 0
    }
}

private struct TipWave: View, @MainActor Animatable {
    var fill: Double
    var handle: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(fill, handle) }
        set { (fill, handle) = (newValue.first, newValue.second) }
    }

    var body: some View {
        Canvas { context, size in
            let edge = size.width * fill
            for (i, x) in stride(from: 0, through: size.width - 3, by: 5).enumerated() {
                let t = Double(i)
                let height = max(3, size.height * (0.1 + 0.86 * pow(abs(sin(t * 0.61 + 0.4) * sin(t * 0.17 + 1)), 0.75)))
                let bar = CGRect(x: x, y: (size.height - height) / 2, width: 3, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(bar.midX <= edge ? Theme.accent : Theme.faint))
            }
            guard handle > 0 else { return }
            let x = min(max(edge, 5), size.width - 5)
            context.opacity = handle
            context.fill(Path(roundedRect: CGRect(x: x - 1, y: 0, width: 2, height: size.height), cornerRadius: 1),
                         with: .color(Theme.text))
            context.fill(Path(ellipseIn: CGRect(x: x - 5, y: 0, width: 10, height: 10)), with: .color(Theme.text))
        }
    }
}
