#if ECHO_ENABLED
import SwiftUI

struct EchoRubEntry {
    let identity: EchoIdentity
    let open: (CGPoint) -> Void
}

extension EnvironmentValues {
    @Entry var echoRubEntry: EchoRubEntry? = nil
}

/// Travel is measured in disc diameters, so short strokes and circles work on small screens too.
/// Only real finger travel counts. Waiting, lifting and moving outside the disc add no energy.
struct EchoRub {
    static let cooldown: TimeInterval = 0.75
    private static let pulses: [CGFloat] = [0.17, 0.35, 0.51, 0.65, 0.77, 0.87, 0.95]
    private var previous: CGPoint?
    private var chargeAnchor: CGFloat?
    private var lastCharge: Date?
    private var speed: CGFloat = 0
    private var velocity: CGFloat = 0
    private var reversal: CGFloat = 0
    private var samples: [(time: Date, x: CGFloat)] = []
    private(set) var coast: Coast?
    private(set) var spin: CGFloat = 0
    private(set) var progress: CGFloat = 0
    private(set) var lastMovement: Date?

    var unlocked: Bool { progress >= 1 }
    var pulse: Int { Self.pulses.prefix { progress >= $0 }.count }
    var settledSpin: CGFloat { (spin / (2 * .pi)).rounded() * (2 * .pi) }

    /// Choose duration from release speed before aligning the face. The angle
    /// at lift can change travel, but never shorten a faster swipe.
    struct Coast {
        let start: Date
        let duration: TimeInterval
        let target: CGFloat
        private let origin: CGFloat
        private let slope: CGFloat

        init(from angle: CGFloat, turnsPerSecond: CGFloat, at time: Date) {
            start = time
            origin = angle
            let sign: CGFloat = turnsPerSecond < 0 ? -1 : 1
            let speed = abs(turnsPerSecond)
            duration = 0.70 + 3.10 * (1 - exp(-speed / 4))

            // Soften very fast flicks and choose the first forward-facing stop
            // reachable with a slope of at most three.
            let rate = 9 * tanh(speed / 9)
            let turns = sign * angle / (2 * .pi)
            let stop = ceil(turns + rate * duration / 3)
            let travel = stop - turns
            target = sign * stop * (2 * .pi)
            slope = travel > 0 ? min(3, max(2, rate * duration / travel)) : 2
        }

        func angle(at time: Date) -> CGFloat {
            let t = time.timeIntervalSince(start) / duration
            if t <= 0 { return origin }
            if t >= 1 { return target }
            // Over this slope range speed only decreases. Both speed and
            // acceleration reach zero at the end, including at low frame rates.
            let remaining = 1 - t
            let tail = remaining * remaining * remaining * (1 + (3 - slope) * t)
            return target + (origin - target) * tail
        }
    }

    func spin(at time: Date) -> CGFloat { coast?.angle(at: time) ?? spin }

    /// Glow and vibration react to recent speed. A short gap while reversing
    /// direction is harmless, then the light eases all the way back to idle.
    func intensity(at time: Date) -> CGFloat {
        if unlocked { return 1 }
        guard let lastCharge else { return 0 }
        let t = min(1, max(0, (time.timeIntervalSince(lastCharge) - 0.07) / (Self.cooldown - 0.07)))
        // A faint touch after a pause shouldn't instantly relight a charged disc.
        return (0.50 * speed + 0.50 * progress * min(1, speed * 2)) * (1 - t) * (1 - t)
    }

    private mutating func trackVelocity(x: CGFloat, delta: CGFloat, at time: Date) {
        // Measure the last 120 ms of the stroke using touch timestamps. A
        // coalesced frame or slow final sample must not erase a fast flick.
        let window: TimeInterval = 0.12
        if let last = samples.last, time.timeIntervalSince(last.time) > window {
            samples.removeAll(keepingCapacity: true)
            velocity = 0
        }
        let interval = samples.last.map { time.timeIntervalSince($0.time) } ?? 1.0 / 30
        // A small twitch on lift still turns the model but doesn't flip a throw.
        if delta * velocity < 0 {
            reversal += abs(delta)
            guard reversal >= 2 else { return }
            samples.removeAll(keepingCapacity: true)
        }
        reversal = 0
        while samples.count > 1, time.timeIntervalSince(samples[1].time) >= window {
            samples.removeFirst()
        }
        if let first = samples.first {
            velocity = (x - first.x) / max(1.0 / 240, time.timeIntervalSince(first.time))
        } else {
            velocity = delta / min(window, max(1.0 / 240, interval))
        }
        samples.append((time, x))
    }

    @discardableResult
    mutating func move(from start: CGPoint, to location: CGPoint, diameter: CGFloat, pointsPerTurn: CGFloat = 125,
                       at time: Date, sampleTime: Date? = nil) -> CGFloat {
        guard !unlocked, diameter > 0, pointsPerTurn > 0 else { return 0 }
        func normalized(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x / diameter - 0.5, y: point.y / diameter - 0.5)
        }
        let point = normalized(location)
        let prior = previous ?? normalized(start)
        previous = point
        let dx = point.x - prior.x
        guard dx != 0 else { return 0 }
        if let lastMovement, time.timeIntervalSince(lastMovement) >= Self.cooldown {
            cool()
        }
        // Catch a spinning disc exactly where it is, even halfway through a throw.
        if let coast {
            spin = coast.angle(at: time)
            self.coast = nil
        }
        // Gesture timestamps share an epoch with each other, not necessarily
        // with the display clock used for cooling and the coast animation.
        trackVelocity(x: location.x, delta: dx * diameter, at: sampleTime ?? time)
        let turns = dx * diameter / pointsPerTurn
        spin += 2 * .pi * turns
        lastMovement = time
        // Follow a captured drag past the rim, but only rub inside the disc.
        guard hypot(point.x, point.y) <= 0.5, hypot(prior.x, prior.y) <= 0.5 else {
            chargeAnchor = nil
            return 0
        }
        let anchor = chargeAnchor ?? prior.x
        let distance = abs(point.x - anchor)
        guard distance >= 0.022 else {
            chargeAnchor = anchor
            return turns
        }
        chargeAnchor = point.x
        // Distances are in disc diameters. Filter speed independently of input
        // frequency. Slow travel loses heat, brisk strokes overcome the loss.
        let elapsed = lastCharge.map { max(0, time.timeIntervalSince($0)) } ?? 1.0 / 30
        if elapsed >= Self.cooldown { progress = 0; speed = 0 }
        let travel = min(distance, 0.20, elapsed * 4.5)
        let rate = travel / max(elapsed, 1.0 / 240)
        speed += (min(1, rate / 2.4) - speed) * (1 - exp(-elapsed / 0.13))
        let heat = travel * min(1, rate / 1.25) / 2.8
        progress = min(1, max(0, progress - 0.14 * elapsed) + heat)
        lastCharge = time
        return turns
    }

    mutating func endContact() {
        previous = nil
        chargeAnchor = nil
        samples.removeAll(keepingCapacity: true)
        velocity = 0
        reversal = 0
    }

    mutating func lift(velocity: CGFloat = 0, pointsPerTurn: CGFloat = 125, at time: Date = Date()) {
        defer { endContact() }
        guard !unlocked, previous != nil, pointsPerTurn > 0, let lastMovement,
              time.timeIntervalSince(lastMovement) < 0.12 else { return }
        // Use the system estimate only for a throw too short to sample.
        let agrees = abs(velocity) >= 30 && velocity * self.velocity > 0
        let release = samples.count < 3 && agrees ? velocity : self.velocity
        guard abs(release) >= 30 else { return }
        let motion = Coast(from: spin, turnsPerSecond: release / pointsPerTurn, at: time)
        coast = motion
        spin = motion.target
    }

    mutating func finishCoast() { coast = nil }

    mutating func cool() {
        guard !unlocked else { return }
        // Settle upright without rewinding through all the previous turns.
        spin = settledSpin
        progress = 0
        samples.removeAll(keepingCapacity: true)
        velocity = 0
        reversal = 0
        speed = 0
        lastMovement = nil
        chargeAnchor = nil
        lastCharge = nil
    }
}

struct EchoRubDisc<Disc: View>: View {
    let diameter: CGFloat
    let accent: Color
    var pointsPerTurn: CGFloat = 125
    let discover: (CGPoint) -> Void
    @ViewBuilder let disc: (CGFloat) -> Disc
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var dragging = false
    @State private var rub = EchoRub()
    @State private var haptics = ZapHaptics()
    @State private var center = CGPoint.zero
    @State private var bursting = false

    var body: some View {
        TimelineView(.animation(paused: rub.coast == nil && (rub.lastMovement == nil || rub.unlocked))) { frame in
            let spin = reduced ? 0 : (bursting ? rub.settledSpin : rub.spin(at: frame.date))
            disc(spin)
                .background {
                    EchoRubLight(accent: accent, progress: rub.intensity(at: frame.date), spin: spin, burst: bursting)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: .global)
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { center = $0 }
            .contentShape(Circle())
            .simultaneousGesture(
                // Compact layouts must let the parent scroll even during a coast.
                DragGesture(minimumDistance: diameter < 155 ? 24 : (rub.coast != nil ? 3 : 10), coordinateSpace: .local)
                    .updating($dragging) { _, active, _ in active = true }
                    .onChanged { value in
                        guard scenePhase == .active, !rub.unlocked else { return }
                        let time = Date()
                        let turns = withAnimation(reduced ? nil : .interactiveSpring(response: 0.065, dampingFraction: 1)) {
                            rub.move(from: value.startLocation, to: value.location, diameter: diameter,
                                     pointsPerTurn: pointsPerTurn, at: time, sampleTime: value.time)
                        }
                        let intensity = rub.intensity(at: time)
                        if rub.unlocked || turns == 0 {
                            haptics.stop()
                        } else if intensity > 0 {
                            haptics.move(turns: turns, charge: intensity)
                        }
                    }
                    .onEnded { value in
                        haptics.stop()
                        guard !reduced, scenePhase == .active else { rub.endContact(); return }
                        rub.lift(velocity: value.velocity.width, pointsPerTurn: pointsPerTurn)
                    }
            )
            .onChange(of: dragging) { _, active in
                // iOS can cancel a gesture without calling onEnded.
                if !active { haptics.stop(); rub.endContact() }
            }
            .task { haptics.prepare() }
            .onChange(of: scenePhase) {
                if scenePhase != .active { haptics.stop(); rub.endContact(); rub.finishCoast(); rub.cool() }
            }
            .onDisappear { haptics.stop() }
            .accessibilityAction(named: "Discover Echo") {
                if !rub.unlocked { discover(center) }
            }
            .sensoryFeedback(trigger: rub.pulse) { old, new in
                guard new > old, !rub.unlocked, !haptics.playing else { return nil }
                return .impact(flexibility: .rigid, intensity: 0.18 + Double(new) * 0.10)
            }
            .sensoryFeedback(.success, trigger: rub.unlocked) { _, unlocked in unlocked }
            .task(id: rub.coast?.start) {
                guard let coast = rub.coast else { return }
                do { try await Task.sleep(for: .seconds(coast.duration)) } catch { return }
                if rub.coast?.start == coast.start { rub.finishCoast() }
            }
            .task(id: rub.lastMovement != nil && !rub.unlocked) {
                while let last = rub.lastMovement, !rub.unlocked, !Task.isCancelled {
                    let delay = EchoRub.cooldown + last.timeIntervalSinceNow
                    if delay <= 0 {
                        withAnimation(reduced ? nil : .spring(duration: 0.42, bounce: 0.12)) { rub.cool() }
                        return
                    }
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                }
            }
            .task(id: rub.unlocked) {
                guard rub.unlocked else { return }
                if !reduced {
                    withAnimation(.easeOut(duration: 0.18)) { bursting = true }
                    do { try await Task.sleep(for: .milliseconds(165)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                discover(center)
            }
    }
}
#endif
