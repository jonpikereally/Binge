//
//  TimeFormat.swift
//  Binge
//

import Foundation

enum TimeFormat {
    /// Formats milliseconds as a clock: 0 → "0:00", 65_000 → "1:05",
    /// 3_723_000 → "1:02:03". Negative values show as "0:00".
    static func clock(ms: Int) -> String {
        let totalSeconds = max(0, ms) / 1000
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
