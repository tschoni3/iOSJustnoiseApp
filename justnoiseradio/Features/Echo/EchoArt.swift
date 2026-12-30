#if ECHO_ENABLED
import SwiftUI

enum EchoPalette {
    static let paper = adaptive(0xFFFFFF, 0x151515)
    static let surface = adaptive(0xFFFFFF, 0x222222)
    static let ink = adaptive(0x000000, 0xFFFFFF)
    static let action = Color.yellow.opacity(0.9)
    static let onAction = Color.black
    static let muted = adaptive(0x626262, 0xBDBDBD)
    static let line = adaptive(0xDADADA, 0x444444)
    static let lime = rgb(0xDDFF00)
    static let orange = rgb(0xFA7548)
    static let userBubble = adaptive(0xF3F3F3, 0x303030)
    static let inkOrange = rgb(0xE9683C)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        let a = UIColor(rgb(light)), b = UIColor(rgb(dark))
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? b : a })
    }

    private static let papers = [
        rgb(0xF5DECA), rgb(0xDCE6F6), rgb(0xE1ECD9),
        rgb(0xFBEBC1), rgb(0xEEE3F3), rgb(0xD8ECE6)
    ]

    static func card(_ index: Int) -> Color {
        papers.indices.contains(index) ? papers[index] : paper
    }

    static func rgb(_ value: UInt32) -> Color {
        Color(
            .sRGB,
            red: Double(value >> 16 & 255) / 255,
            green: Double(value >> 8 & 255) / 255,
            blue: Double(value & 255) / 255
        )
    }
}

/// The six drawings share the reference's 200 × 160 coordinate space at every size.
struct EchoCardIllustration: View {
    let index: Int

    private static let discs = [
        EchoPalette.rgb(0xE49C71), EchoPalette.rgb(0xAFC2E0), EchoPalette.rgb(0x9EBC99),
        EchoPalette.rgb(0xEDC453), EchoPalette.rgb(0xB9A2D0), EchoPalette.rgb(0x86BDB4)
    ]

    var body: some View {
        Canvas { context, size in
            guard Self.discs.indices.contains(index) else { return }
            let scale = min(size.width / 200, size.height / 160)
            context.translateBy(x: size.width / 2 - 100 * scale, y: size.height / 2 - 80 * scale)
            context.scaleBy(x: scale, y: scale)
            context.fill(
                Path(ellipseIn: CGRect(x: 37, y: 17, width: 126, height: 126)),
                with: .color(Self.discs[index])
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: 25, y: 5, width: 150, height: 150)),
                with: .color(EchoPalette.rgb(0x283428).opacity(0.34)),
                style: StrokeStyle(lineWidth: 1, dash: [1, 5])
            )
            context.stroke(
                Self.drawing(index),
                with: .color(EchoPalette.rgb(0x253229)),
                style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
            )
        }
        .accessibilityHidden(true)
    }

    private static func drawing(_ index: Int) -> Path {
        var path = Path()
        func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
        func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
        func curve(_ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
        }
        func ring(_ y: CGFloat, _ radius: CGFloat) {
            path.addEllipse(in: CGRect(x: 100 - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        }

        switch index {
        case 0: // Crossroads
            move(100, 139)
            line(100, 89)
            curve(100, 74, 85, 60)
            line(59, 36)
            move(100, 95)
            curve(100, 75, 113, 64)
            line(147, 31)
            move(132, 31)
            line(147, 31)
            line(147, 46)
            move(59, 51)
            line(59, 36)
            line(74, 36)
        case 1: // Mirror
            ring(80, 61)
            move(100, 20)
            curve(44, 80, 100, 140)
            curve(156, 80, 100, 20)
            move(100, 35)
            line(100, 125)
        case 2: // Anchor
            move(100, 47)
            line(100, 133)
            move(65, 66)
            line(135, 66)
            move(44, 87)
            curve(51, 124, 100, 135)
            curve(149, 124, 156, 87)
            move(36, 103)
            line(44, 87)
            line(59, 98)
            move(164, 103)
            line(156, 87)
            line(141, 98)
            ring(33, 14)
        case 3: // Spark
            move(100, 12)
            curve(106, 72, 163, 80)
            curve(106, 88, 100, 148)
            curve(94, 88, 37, 80)
            curve(94, 72, 100, 12)
            path.closeSubpath()
            move(151, 19)
            line(151, 41)
            move(140, 30)
            line(162, 30)
            move(59, 116)
            line(59, 134)
            move(50, 125)
            line(68, 125)
        case 4: // Weight
            move(28, 117)
            curve(100, -34, 172, 117)
            path.closeSubpath()
            move(45, 132)
            line(155, 132)
            move(100, 22)
            line(100, 72)
            ring(88, 16)
        case 5: // Compass
            ring(80, 61)
            move(128, 34)
            line(116, 90)
            line(72, 126)
            line(84, 70)
            path.closeSubpath()
            move(84, 70)
            line(116, 90)
            move(100, 10)
            line(100, 25)
            move(100, 135)
            line(100, 150)
            move(30, 80)
            line(45, 80)
            move(155, 80)
            line(170, 80)
        default:
            break
        }
        return path
    }
}
#endif
