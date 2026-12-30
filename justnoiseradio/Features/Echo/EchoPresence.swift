#if ECHO_ENABLED
import SwiftUI

/// The landing and listening cue share a face. Its clock only drives idle movement
/// and blinks. All speech reactions come from the current on-device input meter.
struct EchoPresence: View {
    let voice: EchoDictation?
    let size: CGFloat
    let rings: Bool
    let greets: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var appeared: Date?

    init(voice: EchoDictation? = nil, size: CGFloat = 103, rings: Bool = true, greets: Bool = false) {
        self.voice = voice
        self.size = size
        self.rings = rings
        self.greets = greets
    }

    private var scale: CGFloat { size / 103 }
    private var fire: Color { .echoRGB(scheme == .dark ? 0xFF8C56 : 0xFA7848) }
    private var ink: Color { .echoRGB(scheme == .dark ? 0x30211A : 0x2B241D) }
    private var plays: Bool { appeared != nil && !reduceMotion && scenePhase == .active && size > 24 }

    var body: some View {
        let listening = voice?.isListening == true
        let level = plays && listening ? CGFloat(voice?.level ?? 0) : 0
        ZStack {
            if rings {
                ZStack {
                    ring(135, 134, rotation: -28, opacity: 0.43)
                    ring(160, 156, rotation: 44, opacity: 0.215)
                    ring(185, 178, rotation: 97, opacity: 0.1032)
                }
                .scaleEffect(1 + 0.19 * level)
                .animation(plays ? .easeOut(duration: 0.12) : nil, value: level)
            }
            TimelineView(.animation(minimumInterval: 1 / 30.0, paused: !plays)) { tick in
                let elapsed = plays ? max(0, tick.date.timeIntervalSince(appeared ?? tick.date)) : 0
                let offset = plays && !listening ? 2.5 * cos(elapsed * 2 * .pi / 5) - 0.5 : 0
                face(openness: blink(at: elapsed), glance: glance(at: elapsed))
                    .offset(y: CGFloat(offset) * scale)
            }
            .frame(width: size, height: size)
            .scaleEffect(1 + 0.09 * level)
            .animation(plays ? .easeOut(duration: 0.14) : nil, value: level)
        }
        // The translucent outer ring extends slightly beyond the layout frame.
        .frame(width: rings ? 172 * scale : size, height: rings ? 156 * scale : size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { appeared = Date() }
        .onDisappear { appeared = nil }
    }

    private func ring(_ width: CGFloat, _ height: CGFloat, rotation: Double, opacity: Double) -> some View {
        EchoOutline(ring: true)
            .stroke(fire.opacity(opacity), lineWidth: max(0.65, scale))
            .frame(width: width * scale, height: height * scale)
            .rotationEffect(.degrees(rotation))
    }

    private func face(openness: CGFloat, glance: CGFloat) -> some View {
        let mini = size <= 24
        return ZStack {
            EchoOutline(ring: false).fill(fire)
            HStack(spacing: size * 0.14) {
                ForEach(0..<2, id: \.self) { _ in
                    Ellipse()
                        .fill(ink)
                        .frame(width: size * (mini ? 0.12 : 0.11), height: size * (mini ? 0.15 : 0.13))
                        .scaleEffect(x: 1, y: openness)
                }
            }.offset(y: size * 0.075 * glance)
        }
        .frame(width: size, height: size)
    }

    private func blink(at elapsed: TimeInterval) -> CGFloat {
        if greets && elapsed < 0.55 {
            return 0.1 + 0.9 * min(1, abs(elapsed - 0.35) / 0.08)
        }
        let phase = (elapsed / 6.7).truncatingRemainder(dividingBy: 1)
        let distance = min(abs(phase - 0.455), abs(phase - 0.835))
        return CGFloat(0.13 + 0.435 * (1 - cos(.pi * min(1, distance / 0.015))))
    }

    private func glance(at elapsed: TimeInterval) -> CGFloat {
        guard greets, elapsed > 0.45, elapsed < 1.35 else { return 0 }
        return CGFloat(min(1, (elapsed - 0.45) * 5, (1.35 - elapsed) * 5))
    }
}

private struct EchoOutline: Shape {
    let ring: Bool

    func path(in rect: CGRect) -> Path {
        let radii = ring
            ? RectangleCornerRadii(topLeading: 50, bottomLeading: 46, bottomTrailing: 53, topTrailing: 49)
            : RectangleCornerRadii(topLeading: 51, bottomLeading: 52, bottomTrailing: 48, topTrailing: 49)
        return Path(roundedRect: CGRect(x: 0, y: 0, width: 100, height: 100), cornerRadii: radii, style: .circular)
            .applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
                .scaledBy(x: rect.width / 100, y: rect.height / 100))
    }
}

/// A new amplitude enters at the center and moves toward both edges. The bars
/// use a static listening indicator instead of moving when Reduce Motion is on.
struct EchoWaveform: View {
    let voice: EchoDictation
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let listening = voice.isListening && scenePhase == .active
        let levels = listening && !reduceMotion ? voice.levels : []
        GeometryReader { proxy in
            let width = min(3, proxy.size.width / 73)
            HStack(spacing: width) {
                ForEach(0..<37, id: \.self) { index in
                    Capsule()
                        .fill(Color.echoRGB(scheme == .dark ? 0xD5E8D8 : 0x263F33))
                        .frame(width: width, height: height(index, levels: levels, listening: listening))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion || !listening ? nil : .linear(duration: 0.095), value: levels)
        }
        .frame(height: 56)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func height(_ index: Int, levels: [Double], listening: Bool) -> CGFloat {
        guard listening else { return 4 }
        if reduceMotion { return CGFloat(6 + abs(sin(Double(index) * 1.1)) * 23) }
        let sample = levels.count - 1 - abs(index - 18)
        guard sample >= 0 else { return 4 }
        let taper = sin(.pi * Double(index + 1) / 38)
        return CGFloat(4 + 44 * levels[sample] * taper)
    }
}

private extension Color {
    static func echoRGB(_ value: UInt32) -> Color {
        Color(.sRGB, red: Double(value >> 16 & 255) / 255,
              green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
#endif
