import Foundation

enum TimeFormat {
    /// "0:05", "12:34", "1:02:03"
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    /// "30 min", "1 hr 30 min", "45 sec", "8 hr"
    static func long(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        var parts: [String] = []
        if hours > 0 { parts.append("\(hours) hr") }
        if minutes > 0 { parts.append("\(minutes) min") }
        if secs > 0 || parts.isEmpty { parts.append("\(secs) sec") }
        return parts.joined(separator: " ")
    }

    /// Short form that fits inside a field: "30 min", "1h 30m", "8 hr", "45 sec"
    static func compact(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 && minutes > 0 { return "\(hours)h \(minutes)m" }
        if hours > 0 && secs > 0 && seconds < 60 { return "\(hours)h \(secs)s" }
        if hours > 0 { return "\(hours) hr" }
        if minutes > 0 && secs > 0 { return "\(minutes)m \(secs)s" }
        if minutes > 0 { return "\(minutes) min" }
        return "\(secs) sec"
    }

    /// "about 40 sec", "about 2 min"
    static func roughEstimate(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(seconds.rounded()))
        if total < 60 { return "about \(total) sec" }
        let minutes = Int((Double(total) / 60).rounded())
        return "about \(minutes) min"
    }
}
