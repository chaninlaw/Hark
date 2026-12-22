import SwiftUI

/// The past, drawn as a waveform. Now is on the right. The handle always marks
/// where the clip starts; the thin line is the sound playing and can't be dragged.
struct TimelineStrip: View {
    let model: HarkModel
    @FocusState private var isFocused: Bool

    private static let height: CGFloat = 76
    private static let pitch: CGFloat = 5
    private static let bar: CGFloat = 3

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geometry in
                let width = geometry.size.width
                Canvas { context, size in draw(in: &context, size: size) }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        select(model.scale.secondsAgo(at: 1 - drag.location.x / width))
                    }.onEnded { _ in model.finishSelecting() })
            }
            .frame(height: Self.height)
            marks
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .overlay(alignment: .top) {
            if isFocused {
                RoundedRectangle(cornerRadius: 8).stroke(Theme.accent.opacity(0.35))
                    .frame(height: Self.height + 8).padding(.horizontal, -6).offset(y: -4)
                    .allowsHitTesting(false)
            }
        }
        .onMoveCommand { direction in
            switch direction {
            case .left: step(1)
            case .right: step(-1)
            default: break
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Where the clip starts")
        .accessibilityValue(Spoken.duration(model.selected))
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    private var marks: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            Text("Now").foregroundStyle(Theme.secondary)
                .position(x: width - 11, y: 8)
            ForEach(model.scale.marks, id: \.self) { mark in
                let x = width * (1 - model.scale.position(of: mark))
                Button(Spoken.tick(mark)) { select(mark); model.finishSelecting() }
                    .buttonStyle(.plain)
                    .foregroundStyle(mark <= model.available + 1 ? Theme.text : Theme.secondary.opacity(0.6))
                    .frame(width: 30, height: 18)
                    .contentShape(.rect)
                    .disabled(mark > model.available + 1)
                    .position(x: min(max(x, 9), width - 11), y: 8)
            }
        }
        .font(.system(size: 11).monospacedDigit())
        .frame(height: 16)
    }

    private func select(_ seconds: TimeInterval) {
        model.select(secondsAgo: min(TimeScale.snapped(seconds), model.available))
    }

    private func step(_ direction: Double) {
        let current = model.selected
        let amount: TimeInterval = current < 60 ? 5 : current < 600 ? 30 : 60
        select(max(5, current + direction * amount))
        model.finishSelecting(after: .milliseconds(300))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let scale = model.scale
        let snapshot = model.snapshot
        let handle = size.width * (1 - scale.position(of: model.selected))
        let count = Int((size.width + Self.pitch - Self.bar) / Self.pitch)
        for i in 0..<count {
            let right = size.width - CGFloat(i) * Self.pitch
            let newer = scale.secondsAgo(at: Double(i) / Double(count))
            let older = scale.secondsAgo(at: Double(i + 1) / Double(count))
            let level = snapshot.level(from: newer, to: older)
            let height = level.map { max(3, Self.loudness($0) * size.height) } ?? 2
            let rect = CGRect(x: right - Self.bar, y: (size.height - height) / 2, width: Self.bar, height: height)
            let color = level == nil ? Theme.hairline : rect.midX >= handle ? Theme.accent : Theme.faint
            context.fill(Path(roundedRect: rect, cornerRadius: Self.bar / 2), with: .color(color))
        }
        guard snapshot.available > 0 else { return }
        let x = min(max(handle, 5), size.width - 5)
        context.fill(Path(roundedRect: CGRect(x: x - 1, y: 0, width: 2, height: size.height), cornerRadius: 1),
                     with: .color(Theme.text))
        context.fill(Path(ellipseIn: CGRect(x: x - 5, y: 0, width: 10, height: 10)), with: .color(Theme.text))
        if let playhead = model.playhead {
            let x = size.width * (1 - scale.position(of: playhead))
            context.fill(Path(CGRect(x: x - 0.75, y: 6, width: 1.5, height: size.height - 12)),
                         with: .color(Theme.text))
        }
    }

    /// Decibels, not raw level, so quiet speech is still visible.
    static func loudness(_ peak: Float) -> CGFloat {
        guard peak > 0 else { return 0 }
        return CGFloat(min(max((20 * log10(peak) + 54) / 54, 0), 1))
    }
}
