import SwiftUI

/// The first question shares the same clock as its counter and the second line.
struct JNStoryHook: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()
    @State private var finished = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced || finished || scenePhase != .active)) { clock in
            let time = reduced || finished ? 4.0 : clock.date.timeIntervalSince(start)
            let heat = storyEase((time - 0.95) / 1.65)
            let minutes = 1 + Int((29 * heat * heat).rounded())
            VStack(spacing: 0) {
                Text("Ever open an app\nfor just a minute…")
                    .accessibilityAddTraits(.isHeader)
                    .modifier(HookReveal(time: time, delay: 0.2))

                HookTiles()
                    .modifier(HookReveal(time: time, delay: 0.32, lift: 0))
                    .padding(.top, 26)

                Text(verbatim: "\(minutes)m")
                    .font(ZapTimerFont.font(size: 112))
                    .tracking(0)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color(red: 1, green: 1 - heat * 0.396, blue: 1 - heat * 0.522))
                    .frame(height: 76)
                    .modifier(HookReveal(time: time, delay: 0.5))
                    .padding(.top, 22)
                    .accessibilityLabel("30 minutes")

                Text("…and lose\nhalf an hour?")
                    .modifier(HookReveal(time: time, delay: 2.35))
                    .padding(.top, 22)
            }
            .font(.title.bold())
            .tracking(-0.95)
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            start = Date()
            finished = false
            try? await Task.sleep(for: .seconds(3.15))
            if !Task.isCancelled { finished = true }
        }
    }
}

private func storyEase(_ value: Double) -> Double {
    let v = min(1, max(0, value))
    return v * v * (3 - 2 * v)
}

private struct HookReveal: ViewModifier {
    let time: Double
    let delay: Double
    var lift: CGFloat = 10

    func body(content: Content) -> some View {
        let remaining = pow(1 - min(1, max(0, (time - delay) / 0.75)), 3)
        content.opacity(1 - remaining)
            .blur(radius: 14 * remaining)
            .offset(y: lift * remaining)
    }
}

/// The marks use the prototype's 24-unit paths and 52-point tile layout.
struct HookTiles: View {
    var body: some View {
        HStack(spacing: 10) {
            tile(Color(red: 0.094, green: 0.467, blue: 0.949), size: 34) { context in
                var path = Path()
                path.move(to: CGPoint(x: 14, y: 8.3))
                path.addLine(to: CGPoint(x: 16, y: 8.3))
                path.addLine(to: CGPoint(x: 16, y: 5.2))
                path.addLine(to: CGPoint(x: 13.4, y: 5.2))
                path.addCurve(to: CGPoint(x: 9.6, y: 9), control1: CGPoint(x: 10.9, y: 5.2),
                              control2: CGPoint(x: 9.6, y: 6.7))
                for (x, y) in [(9.6, 10.6), (7.8, 10.6), (7.8, 13.6), (9.6, 13.6), (9.6, 21),
                               (12.9, 21), (12.9, 13.6), (15.4, 13.6), (15.9, 10.6), (12.9, 10.6), (12.9, 9.3)] {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addCurve(to: CGPoint(x: 14, y: 8.3), control1: CGPoint(x: 12.9, y: 8.6),
                              control2: CGPoint(x: 13.2, y: 8.3))
                context.fill(path, with: .color(.white))
            }
            .rotationEffect(.degrees(-7)).offset(y: -6)

            tile(LinearGradient(stops: [
                .init(color: Color(red: 0.992, green: 0.773, blue: 0.353), location: 0),
                .init(color: Color(red: 0.949, green: 0.349, blue: 0.165), location: 0.28),
                .init(color: Color(red: 0.839, green: 0.161, blue: 0.463), location: 0.58),
                .init(color: Color(red: 0.478, green: 0.231, blue: 0.816), location: 1)
            ], startPoint: UnitPoint(x: 0.1, y: 1.07), endPoint: UnitPoint(x: 0.9, y: -0.07)), size: 34) { context in
                let frame = CGRect(x: 4.5, y: 4.5, width: 15, height: 15)
                let lens = CGRect(x: 8.4, y: 8.4, width: 7.2, height: 7.2)
                context.stroke(Path(roundedRect: frame, cornerRadius: 4.6), with: .color(.white), lineWidth: 1.8)
                context.stroke(Path(ellipseIn: lens), with: .color(.white), lineWidth: 1.8)
                context.fill(Path(ellipseIn: CGRect(x: 15, y: 6.6, width: 2.4, height: 2.4)), with: .color(.white))
            }
            .offset(y: 8)

            tile(Color.white, size: 36) { context in
                let box = CGRect(x: 2.5, y: 6, width: 19, height: 12.6)
                context.fill(Path(roundedRect: box, cornerRadius: 3.6), with: .color(Color(red: 1, green: 0, blue: 0.2)))
                var play = Path()
                play.move(to: CGPoint(x: 10.2, y: 9.4))
                play.addLine(to: CGPoint(x: 10.2, y: 15.2))
                play.addLine(to: CGPoint(x: 15.2, y: 12.3))
                context.fill(play, with: .color(.white))
            }
            .rotationEffect(.degrees(7)).offset(y: -8)
        }
        .accessibilityHidden(true)
    }

    private func tile<S: ShapeStyle>(_ fill: S, size: CGFloat,
                                     mark: @escaping (inout GraphicsContext) -> Void) -> some View {
        RoundedRectangle(cornerRadius: 15, style: .circular)
            .fill(fill)
            .frame(width: 52, height: 52)
            .overlay {
                Canvas { context, _ in
                    context.scaleBy(x: size / 24, y: size / 24)
                    mark(&context)
                }
                .frame(width: size, height: size)
            }
    }
}

struct JNStoryAtmosphere: View {
    let page: JNStoryPage
    let tint: Color
    var motion: MeetZapMotion?
    var zapReveal: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()

    var body: some View {
        ZStack {
            Color(white: 0.027)
            if page == .hook || page == .hours {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced || scenePhase != .active)) { clock in
                    let t = reduced ? 5 : max(0, clock.date.timeIntervalSince(start))
                    let hot = storyEase((t - 0.95) / 1.65)
                    let hook = page == .hook
                    let hue = Color(red: 0.36 + hot * 0.64, green: 0.33 - hot * 0.05, blue: 0.59 - hot * 0.40)
                    ZStack {
                        RadialGradient(colors: hook ? [hue.opacity(0.5), .clear] : [.orange.opacity(0.4), .clear],
                                       center: UnitPoint(x: 0.5, y: hook ? -0.06 : 1.08),
                                       startRadius: 0, endRadius: 345)
                        Canvas { context, size in
                            StoryLights.paint(in: &context, size: size, time: t, hook: hook, still: reduced)
                        }
                    }
                }
            } else if page == .meet {
                MeetZapLight(tint: tint, motion: motion, reveal: zapReveal)
            } else {
                RadialGradient(colors: [tint.opacity(0.21), .clear], center: .top, startRadius: 0, endRadius: 320)
            }
            if let grain = StoryLights.grain {
                JNStoryGrain(texture: grain, hook: page == .hook, start: start)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: page, initial: true) { _, _ in start = Date() }
    }
}

private struct MeetZapLight: View {
    let tint: Color
    let motion: MeetZapMotion?
    let reveal: Double

    var body: some View {
        let tilt = motion?.tilt ?? .zero
        let center = UnitPoint(x: 0.5 - tilt.width * 0.022, y: 1.11 - tilt.height * 0.01)
        // Before the scan, keep the warm light above Zap and the controls dark.
        RadialGradient(colors: [ZapSwarm.tint.opacity(0.22), .clear],
                       center: UnitPoint(x: center.x, y: -0.06 - tilt.height * 0.01),
                       startRadius: 0, endRadius: 335)
            .opacity(1 - reveal)
        RadialGradient(stops: [
            .init(color: tint.opacity(0.82), location: 0.26),
            .init(color: tint.opacity(0.29), location: 0.55),
            .init(color: .clear, location: 1)
        ], center: center, startRadius: 0, endRadius: 330)
            .scaleEffect(x: 420.0 / 330, y: 1, anchor: .bottom)
            .saturation(1.3)
            .opacity(0.09 + 0.91 * reveal)
    }
}

/// Dissolve between fine-grained crops instead of flashing a new pattern on each tick.
private struct JNStoryGrain: View {
    let texture: CGImage
    let hook: Bool
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    private func crop(_ tick: Double) -> some View {
        let halfTile = CGFloat(texture.width) / 4
        let x = floor(halfTile * sin(tick * 23.73))
        let y = floor(halfTile * cos(tick * 47.31))
        return Image(decorative: texture, scale: 2)
            .resizable(resizingMode: .tile)
            .interpolation(.none)
            .padding(-halfTile)
            .offset(x: x, y: y)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced || phase != .active)) { clock in
            let progress = reduced ? 0 : max(0, clock.date.timeIntervalSince(start)) / 0.15
            let tick = floor(progress)
            let blend = storyEase(progress - tick)
            let strength = hook ? 0.035 : 0.018
            ZStack {
                crop(tick).opacity(strength * (1 - blend))
                crop(tick + 1).opacity(strength * blend)
            }
            .transaction { $0.animation = nil }
        }
        .clipped()
    }
}

enum StoryLights {
    struct Particle {
        let x = Double.random(in: 0...1)
        let y = Double.random(in: 0...1)
        let phase = Double.random(in: 0...1)
    }

    // The opening icons and Meet Zap draw from the same stable seeds.
    static let field = (0..<620).map { _ in Particle() }
    static let grain: CGImage? = {
        let side = 160
        let pixels = (0..<(side * side)).map { _ in UInt8(255 * pow(Double.random(in: 0...1), 2)) }
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8,
                       bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                       provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()

    // Cache small glowing sprites so each frame needs just one image draw per point.
    private static let sprites = [0x3f86ff, 0xf0388f, 0xff3b30, 0xff9b3d].map(sprite)

    static func sprite(_ rgb: Int) -> Image {
        Image(uiImage: spriteImage(rgb))
    }

    static func spriteImage(_ rgb: Int) -> UIImage {
        let r = CGFloat(rgb >> 16) / 255, g = CGFloat((rgb >> 8) & 255) / 255, b = CGFloat(rgb & 255) / 255
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 48, height: 48), format: format).image { renderer in
            let alpha: [CGFloat] = [1, 1, 0.30, 0.1, 0]
            let colors = alpha.map { CGColor(red: r, green: g, blue: b, alpha: $0) }
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                            locations: [0, 0.29, 0.345, 0.6, 1]) else { return }
            let center = CGPoint(x: 24, y: 24)
            renderer.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                                  endCenter: center, endRadius: 24, options: [])
        }
        return image
    }

    static func paint(in context: inout GraphicsContext, size: CGSize, time: Double, hook: Bool, still: Bool) {
        let lights = sprites.map { context.resolve($0) }
        context.blendMode = .plusLighter
        let width = Double(size.width), height = Double(size.height)
        let centerX = width / 2, centerY = height * 0.38
        for (i, p) in field.prefix(hook ? 620 : 150).enumerated() {
            let x: Double, y: Double, diameter: Double, opacity: Double, color: Int
            if hook {
                let age = time - 0.9 - 1.5 * p.phase
                guard age > 0 else { continue }
                let origin = i % 3
                let x0 = centerX + Double(origin - 1) * 62
                let y0 = centerY + [-6.0, 8, -8][origin]
                let targetX = p.x * width + sin(time * 0.9 + p.phase * 20) * 9
                let targetY = p.y * height + cos(time * 0.8 + p.x * 20) * 9
                let drift = age * (2.1 + p.phase * 1.6)
                let travel = 1 - (1 + drift) * exp(-drift)
                let launch = age * 540 * exp(-drift)
                let angle = p.y * 6.283 + p.phase * 7
                x = x0 + (targetX - x0) * travel + cos(angle) * launch
                y = y0 + (targetY - y0) * travel + sin(angle) * launch
                let distance = hypot((x - centerX) / 200, (y - centerY) / 230)
                let halo = i % 29 == 0
                let strength = distance < 1 ? 0.07 + 0.3 * pow(distance, 3) : 0.95
                let flicker = still ? 1 : 0.55 + 0.45 * sin(time * 10 + p.phase * 30)
                opacity = strength * flicker * (halo ? 0.3 : 1)
                diameter = (halo ? 5 + p.y * 5 : 1.1 + p.phase * 1.8) * 6.9
                color = origin == 1 && p.phase < 0.5 ? 3 : origin
            } else {
                let range = max(1, height * 0.75)
                let z = (time * (9 + 20 * p.phase) + p.y * range).truncatingRemainder(dividingBy: range)
                x = width * p.x + sin(time * 0.4 + p.y * 9) * 12
                y = height + 8 - z
                diameter = (0.7 + 1.3 * p.phase) * 6.9
                opacity = 0.75 * pow(1 - z / range, 1.6)
                color = 3
            }
            context.opacity = opacity
            let rect = CGRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter)
            context.draw(lights[color], in: rect)
        }
    }
}
