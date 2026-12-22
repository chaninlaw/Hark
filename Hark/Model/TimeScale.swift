import Foundation

/// Maps "how long ago" onto the timeline. The scale is a power curve, so recent
/// minutes, which people reach for most, get more room than old ones.
struct TimeScale: Equatable, Sendable {
    let window: TimeInterval
    private static let exponent = 2.5

    /// `position` runs from 0 (now) to 1 (the oldest sound Hark keeps).
    func secondsAgo(at position: Double) -> TimeInterval {
        window * pow(min(max(position, 0), 1), Self.exponent)
    }

    func position(of secondsAgo: TimeInterval) -> Double {
        pow(min(max(secondsAgo / window, 0), 1), 1 / Self.exponent)
    }

    /// Round marks that fit in the window, newest first.
    var marks: [TimeInterval] {
        [1, 5, 15, 30, 60, 120, 180].map { $0 * 60 }.filter { $0 <= window }
    }

    /// Rounds a dragged value to a step a person would say out loud.
    static func snapped(_ seconds: TimeInterval) -> TimeInterval {
        let step: TimeInterval = switch seconds {
        case ..<60: 5
        case ..<600: 15
        case ..<3600: 60
        default: 300
        }
        return max(5, (seconds / step).rounded() * step)
    }
}

enum Spoken {
    /// "45 sec", "5 min", "1 hr 5 min". Seconds only matter under ten minutes.
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.down))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        if h > 0 { return m > 0 ? "\(h) hr \(m) min" : "\(h) hr" }
        if m >= 10 || (m > 0 && s == 0) { return "\(m) min" }
        return m > 0 ? "\(m) min \(s) sec" : "\(s) sec"
    }

    /// "5:07" or "1:02:09".
    static func clock(_ seconds: TimeInterval) -> String {
        let t = Int(seconds.rounded(.down))
        return t >= 3600
            ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
            : String(format: "%d:%02d", t / 60, t % 60)
    }

    /// Short tick label: "5m", "1h".
    static func tick(_ seconds: TimeInterval) -> String {
        seconds >= 3600 ? "\(Int(seconds / 3600))h" : "\(Int(seconds / 60))m"
    }

    static func time(_ date: Date, now: Date = .now) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        guard !Calendar.current.isDate(date, inSameDayAs: now) else { return time }
        // A weekday alone only names one day within the last week.
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date), to: now).day ?? 0
        return (days < 7 ? date.formatted(.dateTime.weekday(.abbreviated)) : day(date, now: now)) + " " + time
    }

    /// "Today", "Yesterday", "Tue 15 Dec", with the year once it differs.
    static func day(_ date: Date, now: Date = .now) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "Yesterday" }
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? style : style.year())
    }
}
