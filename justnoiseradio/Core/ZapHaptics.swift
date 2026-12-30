import CoreHaptics
import QuartzCore

/// A soft motor under the finger. The mode carousel stays light, while an
/// active Zap grows stronger as Echo charges. No audio or idle render loop.
@MainActor
final class ZapHaptics {
    private var engine: CHHapticEngine?
    private var feedback: Task<Void, Never>?
    private var lastMove: CFTimeInterval?
    private var strength: Float = 0
    private(set) var playing = false

    nonisolated static func intensity(turnsPerSecond: CGFloat, charge: CGFloat?) -> Float {
        let speed = min(1, abs(turnsPerSecond) / 5)
        guard let charge else { return Float(0.19 + 0.18 * speed) }
        return Float(0.29 + 0.16 * speed + 0.41 * min(1, max(0, charge)))
    }

    func prepare() {
        guard engine == nil, CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = try? CHHapticEngine() else { return }
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        self.engine = engine
    }

    func move(turns: CGFloat, charge: CGFloat? = nil) {
        guard let engine, abs(turns) > 0.001 else { return }
        let now = CACurrentMediaTime()
        let interval = lastMove.map { max(1.0 / 120, now - $0) } ?? 1.0 / 30
        lastMove = now
        strength = Self.intensity(turnsPerSecond: turns / interval, charge: charge)
        guard feedback == nil else { return }

        feedback = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled { feedback = nil; playing = false }
            }
            do {
                try await engine.start()
                // A cold start can outlast a quick gesture.
                guard !Task.isCancelled, moving else { return }
                let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                    .init(parameterID: .hapticIntensity, value: 1),
                    .init(parameterID: .hapticSharpness, value: 0.24),
                    .init(parameterID: .attackTime, value: 0.04)
                ], relativeTime: 0, duration: 8)
                let initial = CHHapticDynamicParameter(parameterID: .hapticIntensityControl,
                                                       value: strength, relativeTime: 0)
                let pattern = try CHHapticPattern(events: [event], parameters: [initial])
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
                playing = true
                defer { try? player.stop(atTime: CHHapticTimeImmediate) }
                let end = CACurrentMediaTime() + event.duration
                var level = strength
                while moving && CACurrentMediaTime() < end {
                    try await Task.sleep(for: .milliseconds(25))
                    guard moving, !Task.isCancelled else { break }
                    level += 0.5 * (strength - level)
                    let gain = CHHapticDynamicParameter(parameterID: .hapticIntensityControl,
                                                        value: level, relativeTime: 0)
                    try player.sendParameters([gain], atTime: CHHapticTimeImmediate)
                }
            } catch {
                // Cancellation or a system interruption leaves the native feedback
                // available. The next movement can start a fresh player.
            }
        }
    }

    private var moving: Bool {
        guard let lastMove else { return false }
        return CACurrentMediaTime() - lastMove < 0.08
    }

    func stop() {
        lastMove = nil
        feedback?.cancel()
        feedback = nil
        playing = false
    }
}
