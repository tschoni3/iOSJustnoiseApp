import CoreHaptics
import Foundation

/// One silent event for the bright part of a successful activation.
/// The connection task owns the engine and stops it on interruption.
@MainActor
final class ZapGlowHaptic {
    private typealias Timing = ZapConnectionTiming
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?

    func prepare() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = try? CHHapticEngine() else { return }
        engine.playsHapticsOnly = true
        self.engine = engine
        // Warm up during the draw-in without blocking the animation.
        engine.start(completionHandler: nil)
    }

    // Sample the same smoothstep as the artwork, including the exact peak.
    // If the main thread woke slightly late, trim the start, never extend the tail.
    static func intensityCurve(elapsed: TimeInterval) -> CHHapticParameterCurve {
        let rise = (1...4).map { Timing.glowRise * Double($0) / 4 }
        let fade = (1...10).map { Timing.glowRise + Timing.glowFade * Double($0) / 10 }
        let times = [elapsed] + (rise + fade).filter { $0 > elapsed }
        return CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: times.map {
            .init(relativeTime: $0 - elapsed, value: Float(Timing.glow(at: Timing.burst + $0)))
        }, relativeTime: 0)
    }

    static func pattern(elapsed: TimeInterval) throws -> CHHapticPattern {
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            .init(parameterID: .hapticIntensity, value: 1),
            .init(parameterID: .hapticSharpness, value: 0.25)
        ], relativeTime: 0, duration: Timing.glowDuration - elapsed)
        return try CHHapticPattern(events: [event], parameterCurves: [intensityCurve(elapsed: elapsed)])
    }

    func play(elapsed: TimeInterval) -> Bool {
        guard let engine, elapsed >= 0, elapsed < Timing.glowDuration else { return false }
        do {
            let player = try engine.makePlayer(with: Self.pattern(elapsed: elapsed))
            try player.start(atTime: CHHapticTimeImmediate)
            self.player = player
            return true
        } catch {
            return false
        }
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        engine?.stop(completionHandler: nil)
    }
}
