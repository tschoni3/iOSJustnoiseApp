import SwiftUI

/// Only recognize clear mode names. Custom names are always displayed as entered.
enum SessionCompletionStyle: Equatable {
    case focus, rest, movement, family, personal, emergency, emergencyRest

    init(modeName: String, wasEmergency: Bool) {
        let name = modeName.lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .joined(separator: " ")
        switch name {
        case "sleep", "rest", "bedtime", "nap": self = wasEmergency ? .emergencyRest : .rest
        case _ where wasEmergency: self = .emergency
        case "work", "deep work", "study", "studying", "focus": self = .focus
        case "gym", "workout", "work out", "training", "exercise", "yoga", "running": self = .movement
        case "family", "family time", "friends", "kids": self = .family
        default: self = .personal
        }
    }

    var title: String {
        switch self {
        case .focus: "Nice work"
        case .rest: "Room to rest"
        case .movement: "Strong finish"
        case .family: "Time together"
        case .personal: "Time well spent"
        case .emergency, .emergencyRest: "Session ended"
        }
    }
}

struct SessionCompleteArtwork: View {
    let style: SessionCompletionStyle
    let light: Color
    let reduceMotion: Bool
    @State private var entered = false

    private var picture: Picture? {
        switch style {
        case .focus: .fistBump
        case .rest, .emergencyRest: .moon
        case .movement: .dumbbell
        case .family: .hearts
        case .personal: .stars
        case .emergency: nil
        }
    }

    var body: some View {
        if let picture {
            let settled = entered || reduceMotion
            let spread: CGFloat = style == .focus && !settled ? 22 : 0
            ZStack {
                picture.white.fill(.white)
                    .offset(x: -spread)
                picture.accent.fill(light)
                    .shadow(color: light.opacity(0.65), radius: 8)
                    .offset(x: spread)
                picture.glints.fill(.white)
                    .opacity(settled ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22).delay(0.38), value: entered)
            }
            .frame(width: 156, height: 108)
            .offset(y: settled || style == .focus ? 0 : 14)
            .opacity(settled ? 1 : 0)
            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.9, 0.3, 1.15, duration: 0.7).delay(0.12), value: entered)
            .onAppear { entered = true }
            .accessibilityHidden(true)
        }
    }

    /// Cache each 39 × 27 drawing once, independent of the mode's light.
    private struct Picture {
        var white = Path()
        var accent = Path()
        var glints = Path()

        static let fistBump: Self = {
            var art = Self()
            let rows = [
                10...17, 9...18, 8...18,
                0...11, 0...18, 0...18, 0...18,
                0...11, 0...18, 0...18, 0...18,
                0...11, 8...18, 8...18, 9...17
            ]
            for (row, columns) in rows.enumerated() {
                for x in columns {
                    art.white.dot(x, row + 7)
                    art.accent.dot(38 - x, row + 7)
                }
            }
            for row in [0, 1, 2, 3, 25, 26] { art.glints.dot(19, row) }
            for row in 1...3 {
                art.glints.dot(12 + row, row)
                art.glints.dot(26 - row, row)
            }
            return art
        }()

        static let moon: Self = {
            var art = Self()
            // Offset the inner disc to leave a crescent.
            for y in -11...11 {
                for x in -11...11 where x * x + y * y <= 130 {
                    if (x - 5) * (x - 5) + (y + 4) * (y + 4) > 102 {
                        art.accent.dot(x + 18, y + 13)
                    }
                }
            }
            art.white.star(24, 7, radius: 5)
            art.glints.star(31, 15, radius: 2)
            art.glints.star(5, 6, radius: 2)
            return art
        }()

        static let dumbbell: Self = {
            var art = Self()
            for x in 1...37 {
                let distance = abs(x - 19)
                let height: Int
                switch distance {
                case 8, 11: height = 8
                case 9, 10: height = 9
                case 13, 16: height = 5
                case 14, 15: height = 6
                default: height = 1
                }
                for y in -height...height {
                    if height == 1 { art.white.dot(x, 14 + y) }
                    else { art.accent.dot(x, 14 + y) }
                }
            }
            art.glints.star(19, 5, radius: 4)
            art.glints.star(19, 22, radius: 2)
            return art
        }()

        static let hearts: Self = {
            var art = Self()
            for (y, width) in [5, 7, 8, 8, 8, 8, 7, 6, 5, 4, 3, 2, 1, 0].enumerated() {
                for x in -width...width where abs(x) + y > 1 {
                    art.white.dot(10 + x, 4 + y)
                    art.accent.dot(28 + x, 10 + y)
                }
            }
            art.glints.star(24, 5, radius: 3)
            art.glints.star(13, 21, radius: 2)
            return art
        }()

        static let stars: Self = {
            var art = Self()
            art.accent.star(18, 13, radius: 11)
            art.white.star(29, 6, radius: 4)
            art.glints.star(7, 6, radius: 3)
            art.glints.star(28, 20, radius: 2)
            art.glints.star(7, 20, radius: 1)
            return art
        }()
    }
}

private extension Path {
    mutating func dot(_ x: Int, _ y: Int) {
        addRect(CGRect(x: CGFloat(x) * 4 + 0.35, y: CGFloat(y) * 4 + 0.35, width: 3.3, height: 3.3))
    }

    mutating func star(_ x: Int, _ y: Int, radius: Int) {
        for dy in -radius...radius {
            let width = (radius - abs(dy)) / (1 + abs(dy))
            for dx in -width...width { dot(x + dx, y + dy) }
        }
    }
}

#Preview("Completed sessions") {
    VStack(spacing: 10) {
        ForEach(Array(["Work", "Sleep", "Gym", "Writing", "Family"].enumerated()), id: \.offset) { index, name in
            SessionCompleteArtwork(style: .init(modeName: name, wasEmergency: false),
                                   light: HomeLight.color(index), reduceMotion: true)
        }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(white: 0.065))
}
