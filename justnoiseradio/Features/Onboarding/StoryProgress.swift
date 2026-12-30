import Foundation

enum JNStoryPage: String, CaseIterable {
    case hook, hours, life, reclaim, ideas, meet

    // Both headlines belong to the same grid, including when navigating back.
    var scene: Self { self == .reclaim ? .life : self }
}

struct JNStoryProgress: Equatable {
    var page: JNStoryPage = .hook
    var hours = 0
    var idea = 0
    private(set) var returning = false
    private var skippedIntro = false

    init(page: JNStoryPage = .hook, hours: Int = 0) {
        self.page = page
        self.hours = hours
    }

    var example: JNStoryMath? { JNStoryMath(hours: hours) }

    var previous: JNStoryPage? {
        switch page {
        case .hook: nil
        case .hours: .hook
        case .life: .hours
        case .reclaim: .life
        case .ideas: example == nil ? .hours : .reclaim
        case .meet: skippedIntro ? .hook : .ideas
        }
    }

    mutating func back() {
        guard let previous else { return }
        returning = true
        page = previous
        skippedIntro = false
    }

    mutating func advance() {
        returning = false
        switch page {
        case .hook: page = .hours
        case .hours: if example != nil { page = .life }
        case .life: page = .reclaim
        case .reclaim: page = .ideas
        case .ideas: page = .meet
        case .meet: break
        }
    }

    mutating func skip() {
        returning = false
        if page == .hook {
            skippedIntro = true
            page = .meet
        } else if page == .hours {
            hours = 0
            page = .ideas
        }
    }
}

/// One dot is one calendar month. A daily hour is one row of 35 months.
/// The smaller daily estimate illustrates a possibility, not measured usage.
struct JNStoryMath: Equatable {
    static let years = 70
    static let months = years * 12
    static let columns = months / 24
    static let wakingHours = 16
    static let sleepingDots = (24 - wakingHours) * columns

    let hours: Int

    init?(hours: Int) {
        guard (1...Self.wakingHours).contains(hours) else { return nil }
        self.hours = hours
    }

    var targetMinutes: Int { hours == 1 ? 30 : ((hours + 1) / 2) * 60 }
    var extraMinutes: Int { hours * 60 - targetMinutes }
    var phoneDots: Int { hours * Self.columns }
    var recoveredDots: Int { (extraMinutes * Self.columns + 30) / 60 }
    var targetLabel: String { targetMinutes == 30 ? "30m" : "\(targetMinutes / 60)h" }
    var dailyLabel: String { hours == 1 ? "1 hour" : "\(hours) hours" }

    var extraLabel: String {
        switch extraMinutes {
        case 30: "30 extra minutes"
        case 60: "an extra hour"
        default: "\(extraMinutes / 60) extra hours"
        }
    }

    static func estimate(months: Int) -> String {
        if months < 24 { return "about \(months) months" }
        let prefix: String
        switch months % 12 {
        case 0: prefix = ""
        case 9...11: prefix = "nearly "
        default: prefix = "about "
        }
        return "\(prefix)\((months + 6) / 12) years"
    }
}

/// Time in seconds since entering this part of the story. The reveal ends on
/// the exact frame from which the green dots start, without redrawing the grid.
struct JNTimeGrid: Equatable {
    // Let the reader see what the dots mean before changing their color.
    // The full sleep caption and completed dimming stay together for three seconds.
    enum Timing {
        static let sleepCaption = 1.10
        static let dimStart = 1.55
        static let dimDuration = 0.80
        static let sleepFade = dimStart + dimDuration + 3.0
        static let crossfade = 0.40
        static let phoneStart = sleepFade + crossfade
        static let phoneDuration = 0.84
        static let estimate = phoneStart + 0.50
        static let action = phoneStart + 1.05
    }

    let settling: Double
    let sleep: Double
    let phone: Int
    let recovered: Int

    init(example: JNStoryMath, reclaim: Bool, elapsed: Double) {
        func fraction(_ start: Double, _ duration: Double) -> Double {
            min(1, max(0, (elapsed - start) / duration))
        }
        settling = reclaim ? 1 : fraction(0, 1.05)
        sleep = reclaim ? 1 : fraction(Timing.dimStart, Timing.dimDuration)
        let progress = fraction(Timing.phoneStart, Timing.phoneDuration)
        phone = reclaim ? example.phoneDots : Int((progress * Double(example.phoneDots)).rounded())
        recovered = reclaim ? Int((fraction(0.54, 0.85) * Double(example.recoveredDots)).rounded()) : 0
    }
}
