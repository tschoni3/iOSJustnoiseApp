import SwiftUI

/// One phase drives the dots, reflected light and the wider wave. The disc
/// itself stays at its Meet Zap position until the sign-in handoff.
struct ZapPulse {
    let date: Date
    let time: Double
    init(date: Date, start: Date) {
        self.date = date
        time = max(0, date.timeIntervalSince(start))
    }

    var afterHit: Double { time - ZapConnectionTiming.burst }
    var glow: Double { ZapConnectionTiming.glow(at: time) }
    var drawIn: Double { ZapConnectionTiming.ease((time - 0.12) / 0.45) }
    var reveal: Double { ZapConnectionTiming.ease(afterHit / 0.12) }
    var settle: Double { ZapConnectionTiming.ease((afterHit - 0.20) / 0.87) }
    var title: Double { ZapConnectionTiming.ease((afterHit - 0.27) / 0.52) * (1 - handoff) }
    var handoff: Double { ZapConnectionTiming.ease((time - 2.56) / 0.84) }
    var ambient: Double { (1 - 0.55 * travel) * (1 - settle * 0.89) * (1 - handoff) }
    var halo: Double { (1 - settle * 0.39) * (1 - handoff) }
    var travel: Double { drawIn * (1 - ZapConnectionTiming.ease(afterHit / 0.24)) }
    var waveRadius: Double { max(0, afterHit) * 690 + 90 }
    var waveOpacity: Double { reveal * (1 - ZapConnectionTiming.ease(afterHit / 0.7)) }
}

/// Only Meet Zap supplies motion. The disc returns to center for pairing.
struct JNStoryZapArtwork: View, Animatable {
    let tint: Color
    var pulse: ZapPulse?
    var tilt: CGSize = .zero
    var showsSwarm = true
    var isScanning = false
    @Environment(\.self) private var environment

    var animatableData: CGSize.AnimatableData {
        get { tilt.animatableData }
        set { tilt.animatableData = newValue }
    }

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            let canvas = side * (190 / 342) * HomeZapRenderer.canvasScale
            let dx = tilt.width * side / 342
            let dy = tilt.height * side / 342
            let rotation = SIMD2<Float>(Float(tilt.width), Float(tilt.height)) * (7 * .pi / 180)
            let rgb = tint.resolve(in: environment)
            let glow = pulse?.glow ?? 0
            let halo = pulse?.halo ?? 1
            let rim = showsSwarm ? 0.52 * (1 - (pulse?.drawIn ?? 0)) + (pulse?.reveal ?? 0) : 1
            let exit = pulse?.handoff ?? 0
            let light = SIMD3<Float>(rgb.red, rgb.green, rgb.blue) * Float(1 - exit)
            ZStack {
                if let pulse, pulse.waveOpacity > 0 {
                    let radius = side * pulse.waveRadius / 342
                    RadialGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: tint.opacity(0.35), location: 0.54),
                        .init(color: .white.opacity(0.45), location: 0.78),
                        .init(color: .clear, location: 1)
                    ], center: .center, startRadius: max(0, radius - 140), endRadius: radius)
                    .frame(width: 2 * radius, height: 2 * radius)
                    // Let the wave expand without resizing the dot canvas.
                    .frame(width: side, height: side)
                    .opacity(pulse.waveOpacity)
                    .blendMode(.plusLighter)
                }
                RadialGradient(stops: [
                    .init(color: tint.opacity(0.94), location: 0),
                    .init(color: tint.opacity(0.78), location: 0.20),
                    .init(color: tint.opacity(0.45), location: 0.45),
                    .init(color: .clear, location: 1)
                ], center: UnitPoint(x: 0.5, y: 0.488),
                   startRadius: side * 0.24, endRadius: side * 0.45)
                .scaleEffect(1 + 0.32 * glow)
                .brightness(0.15 * glow)
                .opacity(rim * halo * (1 - 0.7 * (pulse?.settle ?? 0)))
                .offset(x: -4 * dx, y: -4 * dy)
                if showsSwarm {
                    // Give the outer lights space without enlarging the scan target.
                    ZapSwarm(pulse: pulse, isScanning: isScanning)
                        .frame(width: side * 410 / 342, height: side * 410 / 342)
                        .offset(x: 3 * dx, y: 3 * dy)
                        .allowsHitTesting(false)
                }
                HomeZapModel(angle: 0, light: light, tilt: rotation)
                    .frame(width: canvas, height: canvas)
                    .offset(x: 8 * dx, y: 8 * dy)
                    .brightness(0.16 * glow + 0.035 * exit)
            }
            .frame(width: side, height: side)
            .position(x: area.size.width / 2, y: area.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Each light follows its own orbit. Reuse its phase across the NFC sheet and
/// the confirmation, even when SwiftUI replaces the screen between frames.
struct ZapSwarm: View {
    static let tint = Color(red: 1, green: 0.32, blue: 0.23)
    static let spriteImages = [0xff5a4d, 0xff7a58, 0xff9a68, 0xffc08a, 0xf0388f, 0xffffff]
        .map(StoryLights.spriteImage)
    private static let sprites = spriteImages.map { Image(uiImage: $0) }
    let pulse: ZapPulse?
    var isScanning = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if reduced || voiceOver {
            particles(at: 0, pull: 0)
        } else if let pulse {
            if pulse.drawIn < 1 {
                particles(at: pulse.date.timeIntervalSinceReferenceDate, pull: pulse.drawIn)
            }
        } else if phase == .background {
            particles(at: 0, pull: 0)
        } else {
            ZStack {
                if isScanning {
                    ZapScanLights()
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: phase != .active)) { frame in
                        particles(at: frame.date.timeIntervalSinceReferenceDate, pull: 0)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.16), value: isScanning)
        }
    }

    struct Light {
        let center: CGPoint
        let diameter: Double
        let opacity: Double
        var rect: CGRect {
            CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        }

        static func speed(_ y: Double) -> Double { 0.22 + 0.5 * y }
        static func sprite(_ seed: StoryLights.Particle, index: Int) -> Int { seed.y < 0.6 ? index % 5 : 5 }

        init(_ seed: StoryLights.Particle, time: Double, pull: Double) {
            let speed = Self.speed(seed.y)
            let angle = seed.x * 2 * .pi + time * speed + pull * (1.3 + seed.y)
            let drift = 11 * sin(time * 1.7 + seed.x * 30)
            let orbit = 122 + 54 * seed.phase * seed.phase + drift
            // Spiral behind the opaque 95 pt disc before the glow and haptic hit.
            let radius = orbit * (1 - 0.62 * pull)
            center = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            let shimmer = 0.64 + 0.36 * sin(time * (5 + seed.x * 6) + seed.phase * 35)
            opacity = (0.3 + 0.6 * seed.y) * shimmer * (1 - pull * pull)
            diameter = (0.9 + 1.7 * seed.phase) * 6.9
        }
    }

    private func particles(at time: Double, pull: Double) -> some View {
        Canvas { context, size in
            let lights = Self.sprites.map { context.resolve($0) }
            context.translateBy(x: size.width / 2, y: size.height / 2)
            let scale = min(size.width, size.height) / 410
            context.scaleBy(x: scale, y: scale)
            context.blendMode = .plusLighter
            for (index, seed) in StoryLights.field.enumerated() {
                let light = Light(seed, time: time, pull: pull)
                context.opacity = light.opacity
                context.draw(lights[Light.sprite(seed, index: index)], in: light.rect)
            }
        }
    }
}

#Preview("Meet Zap") {
    JNStoryZapArtwork(tint: ZapSwarm.tint)
        .frame(width: 342, height: 342)
        .background(.black)
}
