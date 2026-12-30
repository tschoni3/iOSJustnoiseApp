#if ECHO_ENABLED
import SwiftUI

/// Keep animation ticks inside the drawing, separate from the conversation.
private struct EchoMotionCanvas: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false
    let draw: (inout GraphicsContext, CGSize, Date?) -> Void

    var body: some View {
        let plays = visible && !reduceMotion && scenePhase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !plays)) { tick in
            Canvas { context, size in
                draw(&context, size, plays ? tick.date : nil)
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .accessibilityHidden(true)
    }
}

private func phase(_ elapsed: TimeInterval, _ period: TimeInterval) -> CGFloat {
    CGFloat((max(0, elapsed) / period).truncatingRemainder(dividingBy: 1))
}

private func ease(_ fraction: CGFloat) -> CGFloat {
    (1 - cos(.pi * min(1, max(0, fraction)))) / 2
}

private func wave(_ elapsed: TimeInterval, _ period: TimeInterval) -> CGFloat {
    ease(1 - abs(2 * phase(elapsed, period) - 1))
}

struct EchoAvatar: View {
    let thinking: Bool
    let listening: Bool
    let nod: Int
    @State private var appeared = Date()
    @State private var moodStarted = Date()
    @State private var nodStarted: Date?

    var body: some View {
        EchoMotionCanvas { context, size, date in
            let side = min(size.width, size.height)
            guard side > 0 else { return }
            context.translateBy(x: (size.width - side) / 2, y: (size.height - side) / 2)
            var openness: CGFloat = 1
            if let date {
                let blink = phase(date.timeIntervalSince(appeared), 5.7)
                openness = 0.08 + 0.92 * ease(abs(blink - 0.545) / 0.015)
                context.translateBy(x: side * 0.5, y: side * 0.8)
                pose(&context, at: date)
                context.translateBy(x: -side * 0.5, y: -side * 0.8)
            }
            context.scaleBy(x: side, y: side)
            context.fill(Self.silhouette, with: .color(EchoPalette.orange))
            if thinking { context.translateBy(x: 2 / side, y: -3 / side) }
            let height = 0.14 * openness
            for x: CGFloat in [0.31, 0.57] {
                let eye = CGRect(x: x, y: 0.51 - height / 2, width: 0.12, height: height)
                context.fill(Path(ellipseIn: eye), with: .color(EchoPalette.rgb(0x27251F)))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: thinking) { _, _ in moodStarted = Date() }
        .onChange(of: listening) { _, _ in moodStarted = Date() }
        .onChange(of: nod) { _, _ in nodStarted = Date() }
    }

    private func pose(_ context: inout GraphicsContext, at date: Date) {
        let elapsed = date.timeIntervalSince(moodStarted)
        if let nodStarted, date.timeIntervalSince(nodStarted) < 0.48 {
            let t = CGFloat(date.timeIntervalSince(nodStarted) / 0.48)
            let dip = ease(t / 0.35) - ease((t - 0.35) / 0.35)
            let lift = ease((t - 0.35) / 0.35) - ease((t - 0.7) / 0.3)
            context.translateBy(x: 0, y: 3 * dip - 2 * lift)
            context.scaleBy(x: 1 + 0.05 * dip - 0.02 * lift, y: 1 - 0.08 * dip + 0.025 * lift)
        } else if thinking {
            let tilt = wave(elapsed, 1.3)
            context.rotate(by: .degrees(-8 * Double(tilt)))
            context.translateBy(x: 0, y: -tilt)
        } else if listening {
            let lean = wave(elapsed, 1.5)
            context.rotate(by: .degrees(6 * Double(lean)))
            context.scaleBy(x: 1 + 0.045 * lean, y: 1 + 0.045 * lean)
        } else {
            let breath = wave(elapsed, 5)
            context.translateBy(x: 0, y: -1.5 * breath)
            context.scaleBy(x: 1 + 0.02 * breath, y: 1 + 0.02 * breath)
        }
    }

    // The asymmetric radii give Echo its slightly fuller lower half.
    private static let silhouette = Path { p in
        p.move(to: CGPoint(x: 0.49, y: 0))
        p.addCurve(to: CGPoint(x: 1, y: 0.54), control1: CGPoint(x: 0.772, y: 0), control2: CGPoint(x: 1, y: 0.242))
        p.addCurve(to: CGPoint(x: 0.53, y: 1), control1: CGPoint(x: 1, y: 0.794), control2: CGPoint(x: 0.79, y: 1))
        p.addCurve(to: CGPoint(x: 0, y: 0.54), control1: CGPoint(x: 0.237, y: 1), control2: CGPoint(x: 0, y: 0.794))
        p.addCurve(to: CGPoint(x: 0.49, y: 0), control1: CGPoint(x: 0, y: 0.242), control2: CGPoint(x: 0.219, y: 0))
        p.closeSubpath()
    }
}

struct EchoRunner: View {
    @State private var started = Date()

    var body: some View {
        EchoMotionCanvas { context, _, date in
            let time = date?.timeIntervalSince(started) ?? 0
            let progress = phase(time, 1.04)
            let travel = ease(progress / 0.42) - ease((progress - 0.49) / 0.43)
            let turn = ease((progress - 0.42) / 0.07) - ease((progress - 0.92) / 0.08)
            if date != nil { Self.drawTrail(&context, time: time) }

            // Fit the supplied 52 × 50 runner into 42 × 42, turning around its center.
            let scale: CGFloat = 42 / 52
            context.translateBy(x: 21 + 52 * travel, y: 21)
            context.scaleBy(x: scale * (1 - 2 * turn), y: scale)
            context.translateBy(x: -26, y: -25)
            let stride = date == nil ? 0.5 : wave(time, 0.46)
            let bounce = date == nil ? 0.5 : wave(time, 0.23)
            Self.limb(context, from: (32, 25), via: (40, 28), to: (46, 22), angle: -26 + 53 * stride)
            Self.limb(context, from: (23, 32), via: (20, 41), to: (13, 42), angle: 30 - 59 * stride)
            Self.limb(context, from: (28, 32), via: (32, 42), to: (38, 41), angle: -29 + 59 * stride)
            Self.drawBody(context, bounce: bounce)
            Self.limb(context, from: (16, 24), via: (8, 29), to: (4, 24), angle: 27 - 53 * stride)
        }
        .frame(width: 106, height: 42, alignment: .leading)
    }

    private static func drawTrail(_ context: inout GraphicsContext, time: TimeInterval) {
        for i in 0..<3 {
            let t = phase(time - 0.11 * Double(i), 1.04)
            let opacity = 0.72 * (ease((t - 0.06) / 0.26) - ease((t - 0.32) / 0.36))
            let dot = CGRect(x: CGFloat(8 + i * 9), y: 22, width: 4, height: 4)
            context.fill(Path(ellipseIn: dot), with: .color(EchoPalette.orange.opacity(Double(opacity))))
        }
    }

    private static func limb(
        _ source: GraphicsContext,
        from: (CGFloat, CGFloat),
        via: (CGFloat, CGFloat),
        to: (CGFloat, CGFloat),
        angle: CGFloat
    ) {
        var context = source
        context.translateBy(x: from.0, y: from.1)
        context.rotate(by: .degrees(Double(angle)))
        var path = Path()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: via.0 - from.0, y: via.1 - from.1))
        path.addLine(to: CGPoint(x: to.0 - from.0, y: to.1 - from.1))
        context.stroke(path, with: .color(EchoPalette.rgb(0x3D3326)),
                       style: StrokeStyle(lineWidth: 3.8, lineCap: .round, lineJoin: .round))
    }

    private static func drawBody(_ source: GraphicsContext, bounce: CGFloat) {
        var context = source
        context.translateBy(x: 26.5, y: 37 - 1.6 * bounce)
        context.scaleBy(x: 1.02 - 0.03 * bounce, y: 0.97 + 0.05 * bounce)
        context.translateBy(x: -26.5, y: -37)
        context.fill(bodyShape, with: .color(EchoPalette.orange))
        for x: CGFloat in [23, 33] {
            let eye = CGRect(x: x, y: 18.2, width: 4, height: 5.6)
            context.fill(Path(ellipseIn: eye), with: .color(EchoPalette.rgb(0x28271F)))
        }
        var smile = Path()
        smile.move(to: CGPoint(x: 28, y: 27))
        smile.addQuadCurve(to: CGPoint(x: 33, y: 27), control: CGPoint(x: 30.5, y: 29.4))
        context.stroke(smile, with: .color(EchoPalette.rgb(0x573322)),
                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }

    private static let bodyShape = Path { p in
        p.move(to: CGPoint(x: 10, y: 24))
        p.addCurve(to: CGPoint(x: 27, y: 6), control1: CGPoint(x: 10, y: 12), control2: CGPoint(x: 17, y: 6))
        p.addCurve(to: CGPoint(x: 43, y: 25), control1: CGPoint(x: 37, y: 6), control2: CGPoint(x: 43, y: 14))
        p.addCurve(to: CGPoint(x: 26, y: 37), control1: CGPoint(x: 43, y: 35), control2: CGPoint(x: 35, y: 37))
        p.addCurve(to: CGPoint(x: 10, y: 24), control1: CGPoint(x: 17, y: 37), control2: CGPoint(x: 10, y: 34))
        p.closeSubpath()
    }
}
#endif
