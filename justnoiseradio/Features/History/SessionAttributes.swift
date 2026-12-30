// SessionAttributes.swift

import ActivityKit
import Foundation

struct SessionAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var startDate: Date
        // Activities created by older builds have only a start date.
        var endedAt: Date? = nil

        func ending(at date: Date) -> Self {
            Self(startDate: startDate, endedAt: endedAt ?? max(startDate, date))
        }

        var finalDuration: String? {
            guard let endedAt else { return nil }
            let seconds = max(0, endedAt.timeIntervalSince(startDate)).rounded(.down)
            let duration = Duration.seconds(seconds)
            return duration.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
        }
    }

    var modeName: String
    // Older activities only contain the name. Capture the light once, without
    // giving the extension access to the user's modes or blocked apps.
    var modeLight: SIMD3<Float>? = nil
}
