#if ECHO_ENABLED
import SwiftUI

/// The backs are physical layers, independent of how many events are left.
/// The session consumes an event only when the top back turns edge-on.
struct EchoShuffleDeck: View {
    let second: Bool
    let shuffleTrigger: Int
    let onShuffle: () -> Void
    @Binding var reveal: EchoDeckMotion?

    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @Environment(\.scenePhase) private var scenePhase
    @State private var mix: EchoDeckMotion?
    private var motion: EchoDeckMotion? { reveal ?? mix }
    @State private var count = 0
    @State private var queued = false
    @GestureState private var pulling = false
    @State private var drag = CGSize.zero

    private var layers: Int { second ? 5 : 6 }
    private var blocked: Bool { !enabled || scenePhase != .active }
    private var drawing: Bool { reveal != nil }
    private var appearing: Bool { count == 0 || motion?.opening == true }

    var body: some View {
        GeometryReader { proxy in
            let space = max(1, proxy.size.height - 114)
            let width = max(1, min(proxy.size.width * 0.53, space * 0.44))
            let distance = max(34, 0.21 * width)
            let ready = hypot(drag.width, drag.height) > distance
            ZStack(alignment: .top) {
                pile(width: width)
                    .frame(width: width * (motion?.opening == true ? 1.78 : 1.32), height: width * 1.50)
                    .opacity(count == 0 && !reduced ? 0 : 1)
                    .contentShape(Rectangle())
                    .gesture(pull(width: width, threshold: distance))
                    .allowsHitTesting(!blocked && !drawing)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Draw the top card")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { draw() }
                    .accessibilityHidden(drawing)
                    .position(x: proxy.size.width / 2, y: space * 0.486)
                Group {
                    hint(ready: ready)
                        .padding(.top, space * 0.045)
                        .opacity(appearing || drawing || drag.height < -70 ? 0 : 1)
                        .offset(y: drawing ? -12 : 0)
                        .scaleEffect(drawing ? 0.98 : 1, anchor: .top)
                        .allowsHitTesting(false)
                    actions
                        .padding(.horizontal, proxy.size.width * 0.057)
                        .padding(.bottom, 8)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .opacity(appearing || drawing ? 0 : 1)
                        .allowsHitTesting(!appearing && !drawing)
                }
                .accessibilityHidden(appearing || drawing)
                .animation(reduced ? nil : .easeOut(duration: 0.21), value: appearing)
                .animation(reduced ? nil : .timingCurve(0.2, 0.8, 0.24, 1, duration: 0.204), value: drawing)
            }
        }
        .onChange(of: blocked, initial: true) {
            if blocked { interrupt() }
            else if count == 0 { shuffle(opening: true) }
        }
        .onDisappear { interrupt() }
        .onChange(of: pulling) { _, active in
            // A cancelled gesture has no onEnded callback.
            if !active && drag != .zero { returnCard() }
        }
        .onChange(of: shuffleTrigger) { shuffle() }
        .task(id: mix?.id) { [run = mix] in
            guard let run, !blocked else { return }
            do {
                if !reduced {
                    try await Task.sleep(for: .seconds(max(0, run.duration + run.start.timeIntervalSinceNow)))
                }
            } catch { return }
            // A cancelled shuffle must never consume the next draw, even if
            // the sheet closes again before its original end time.
            guard mix?.id == run.id, !Task.isCancelled else { return }
            let drawNext = queued
            interrupt()
            if drawNext { draw(queuedHint: "Let’s mix it up.") }
        }
    }

    private func pile(width: CGFloat) -> some View {
        let height = width * 194 / 140
        return TimelineView(.animation(paused: motion == nil || reduced)) { clock in
            ZStack {
                ForEach(0..<layers, id: \.self) { id in
                    let pose = reduced ? EchoDeckPose.fan(id) : motion?.pose(id, at: clock.date) ?? resting(id, width: width)
                    Image("EchoShuffleBack")
                        .resizable()
                        .frame(width: width, height: height)
                        .overlay {
                            Image("EchoSwirl").renderingMode(.template).resizable().scaledToFit()
                                .foregroundStyle(EchoPalette.rgb(0xF7EACB))
                                .frame(width: width * 0.46)
                        }
                        .shadow(color: EchoPalette.rgb(0xF6E5BB), radius: 0, y: 1)
                        .shadow(color: .black.opacity(0.28), radius: 5, y: 5)
                        .scaleEffect(pose.scale)
                        .rotation3DEffect(.degrees(pose.yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.25)
                        .rotation3DEffect(.degrees(pose.pitch), axis: (x: 1, y: 0, z: 0), perspective: 0.25)
                        .rotationEffect(.degrees(pose.roll))
                        .offset(x: width * pose.x, y: height * pose.y)
                        .opacity(pose.opacity)
                        .zIndex(-Double(pose.rank))
                }
            }
            .transaction { if motion != nil { $0.animation = nil } }
        }
    }

    private func resting(_ id: Int, width: CGFloat) -> EchoDeckPose {
        guard id == 0, !reduced, drag != .zero else { return .fan(id) }
        return .pulled(drag, width: width)
    }

    private func pull(width: CGFloat, threshold: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($pulling) { _, active, _ in active = true }
            .onChanged { value in
                // Touching the opening fan settles it immediately. A short
                // pull can still be abandoned without revealing anything.
                if motion?.opening == true { interrupt() }
                guard motion == nil else { return }
                drag = value.translation
            }
            .onEnded { value in
                let delta = value.translation
                let length = hypot(delta.width, delta.height)
                if length < 7 {
                    drag = .zero
                    draw()
                } else if length > threshold && motion == nil {
                    // Hand off the final finger position in one update. An
                    // animated gesture reset would add the lift a second time.
                    drag = .zero
                    draw(from: .pulled(delta, width: width))
                } else {
                    returnCard()
                }
            }
    }

    private func returnCard() {
        withAnimation(reduced ? nil : .spring(duration: 0.32, bounce: 0.13)) {
            drag = .zero
        }
    }

    private var actions: some View {
        let busy = motion != nil && !drawing && !appearing
        let yellow = EchoPalette.rgb(scheme == .dark ? 0xFFCE0C : 0xFFD019)
        return VStack(spacing: 10) {
            Button { shuffle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "shuffle").accessibilityHidden(true)
                    Text(busy ? "Shuffling…" : "Shuffle")
                }
                .font(.system(size: busy ? 15 : 16, weight: .semibold))
                .foregroundStyle(EchoPalette.ink)
                .frame(minWidth: 140, minHeight: 44)
                .contentShape(Rectangle())
            }
            .disabled(busy)
            Button { draw() } label: {
                Text(second ? "Draw another card" : "Draw a card")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(EchoPalette.onAction)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(yellow, in: Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    private func hint(ready: Bool) -> some View {
        let panel = scheme == .dark ? EchoPalette.rgb(0x30302F) : Color.white
        return Text(verbatim: invitation(ready: ready))
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(EchoPalette.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background {
                let shape = RoundedRectangle(cornerRadius: 20)
                shape.fill(panel).overlay(shape.stroke(EchoPalette.line))
                    .overlay(alignment: .top) {
                        Rectangle().fill(panel)
                            .overlay(alignment: .top) { EchoPalette.line.frame(height: 1) }
                            .overlay(alignment: .leading) { EchoPalette.line.frame(width: 1) }
                            .frame(width: 10, height: 10).rotationEffect(.degrees(45)).offset(y: -5)
                    }
                    .shadow(color: .black.opacity(0.09), radius: 7, y: 4)
            }
    }

    private func invitation(ready: Bool) -> String {
        if let text = reveal?.exitHint { return text }
        if ready { return "Release to reveal" }
        if hypot(drag.width, drag.height) >= 7 { return "Pull a little further" }
        if mix != nil && !appearing { return "Let’s mix it up." }
        if second { return "One more draw for this Zap." }
        let lines = ["Go on. Pull a card if you dare.", "I’ll look away. Pick a card.",
                     "That one winked at you.", "Your move. Pull a card.", "I’ve lost track. Pick one."]
        return lines[max(0, count - 1) % lines.count]
    }

    private func interrupt() {
        drag = .zero
        mix = nil
        queued = false
    }

    private func shuffle(opening: Bool = false) {
        guard !blocked, motion == nil, drag == .zero else { return }
        if !reduced { mix = EchoDeckMotion(layers: layers, opening: opening, side: count.isMultiple(of: 2) ? -1 : 1) }
        count += 1
        onShuffle()
    }

    private func draw(from: EchoDeckPose? = nil, queuedHint: String? = nil) {
        guard !blocked, count > 0, !drawing else { return }
        if motion != nil && !appearing { queued = true; return }
        queued = false
        // Keep the outgoing text fixed, including after the drag state resets.
        let hint = queuedHint ?? invitation(ready: from != nil)
        reveal = EchoDeckMotion(drawFrom: from, layers: layers, hint: hint)
    }
}

struct EchoDeckPose {
    let rank: Int
    var x, y, roll: Double
    var scale = 1.0, yaw = 0.0, pitch = 0.0, opacity = 1.0

    static func fan(_ rank: Int, spread: Double = 1, lift: Double = 0) -> Self {
        let positions = [(-1.3, 0.0, 0.0), (7, 0.092, 0.026), (-7, -0.092, 0.026),
                         (14, 0.174, 0.057), (-14, -0.174, 0.057), (0.3, 0, 0.07)]
        let (r, x, y) = positions[rank]
        let tilt = 0.95 * spread
        return Self(rank: rank, x: x * tilt, y: y + lift, roll: r * tilt)
    }

    static func squared(_ rank: Int) -> Self {
        let i = Double(rank)
        return Self(rank: rank, x: (i - 2) * 0.0038, y: i * 0.0095 - 0.02,
                    roll: -2.5 + i * 0.8, scale: 0.89 - i * 0.004)
    }

    static func pulled(_ drag: CGSize, width: CGFloat) -> Self {
        let dx = Double(drag.width), dy = Double(drag.height)
        let x = 65 * tanh(dx / 72), y = dy < 0 ? 91 * tanh(dy / 98) : 32 * tanh(dy / 47)
        let lift = min(1, hypot(dx, dy) / 65)
        return Self(rank: 0, x: x / width, y: (y - 6 * lift) / (width * 194 / 140),
                    roll: -1.3 + x * 0.13, scale: 1 + lift * 0.055, yaw: -x * 0.31)
    }

    func towards(_ other: Self, _ t: Double, curve: UnitCurve = .linear) -> Self {
        let p = min(1, max(0, t))
        let progress = curve.value(at: p)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
        return Self(rank: rank, x: mix(x, other.x), y: mix(y, other.y), roll: mix(roll, other.roll),
                    scale: mix(scale, other.scale), yaw: mix(yaw, other.yaw), pitch: mix(pitch, other.pitch),
                    opacity: mix(opacity, other.opacity))
    }
}

/// Positions on the same clock as the outgoing back, relative to the edge.
/// Restored cards get the resting pose, without an entry animation.
struct EchoRevealFrame {
    static let finish = 1.086
    private static let unfold = UnitCurve.bezier(startControlPoint: .init(x: 0.18, y: 0.7),
                                                 endControlPoint: .init(x: 0.32, y: 1))
    let elapsed: TimeInterval
    var paper: EchoDeckPose {
        let rest = EchoDeckPose(rank: 0, x: 0, y: 0, roll: 0)
        if elapsed >= 0.511 { return rest }
        let edge = EchoDeckPose(rank: 0, x: 0, y: 0, roll: 3, scale: 0.92, yaw: -89)
        let peak = EchoDeckPose(rank: 0, x: 0, y: 0, roll: -1.5, scale: 1.025, yaw: 7)
        let p = Self.unfold.value(at: max(0, elapsed / 0.511))
        return p < 0.68 ? edge.towards(peak, p / 0.68) : peak.towards(rest, (p - 0.68) / 0.32)
    }

    var buttons: Double { EchoDeckMotion.fanOut.value(at: min(1, max(0, elapsed / 0.322))) }
    var note: Double { EchoDeckMotion.fanOut.value(at: min(1, max(0, (elapsed - 0.207) / 0.317))) }
}

/// Each moving back keeps its own identity through the cuts. Layer order
/// switches only at maximum separation, when the two packets no longer overlap.
private struct DeckCut {
    let before, after: [Int]
    let split: Int
    let side, duration: Double
    let weave: Bool

    func pose(_ id: Int, _ t: Double) -> EchoDeckPose {
        guard let a = before.firstIndex(of: id), let b = after.firstIndex(of: id) else { return .fan(id) }
        let under = a >= split, direction = under ? side : -side
        let depth = Double(under ? a - split : a)
        let moving = under == (split * 2 >= before.count)
        let last = Double(before.count - 1)
        let landing = 1 - (weave ? 0.21 : 0.045) * Double(b) / last
        let p = t <= 0.5 ? t : min(1, 0.5 + 0.5 * (t - 0.5) / (landing - 0.5))
        let bell = sin(Double.pi * p)
        let spread = pow(max(0, bell), 1.65), tuck = 1 - spread
        let loop = sin(2 * Double.pi * p) * bell * (under ? 1 : -1)
        let rank = Double(a) + Double(b - a) * p * p * (3 - 2 * p)
        let x = direction * spread * (0.447 - depth * 0.0045) + (rank - 2) * 0.0038 * tuck
        let y = (rank * 0.0095 - 0.02) * tuck + (depth - 1) * 0.0132 * spread
        let roll = (-2.5 + rank * 0.8) * tuck + direction * (6 - depth * 0.68) * spread
        let scale = (0.89 - rank * 0.004) * tuck + (0.723 - depth * 0.004) * spread
        return EchoDeckPose(rank: t < 0.5 ? a : b, x: x, y: y + loop * (weave ? 0.15 : moving ? 0.23 : 0.12),
                        roll: roll + loop * direction * 3.1, scale: scale - 0.059 * loop,
                        yaw: -direction * spread * (weave ? 19 : 13), pitch: -loop * 10)
    }
}

struct EchoDeckMotion {
    // The prototype specifies keyframe times before playback at 0.9× speed.
    private static let tempo = 0.9
    static let fanOut = UnitCurve.bezier(startControlPoint: .init(x: 0.2, y: 0.8),
                                                endControlPoint: .init(x: 0.24, y: 1))
    private static let gatherOnOpen = UnitCurve.bezier(startControlPoint: .init(x: 0.44, y: 0.07),
                                                       endControlPoint: .init(x: 0.45, y: 1))
    private static let gatherOnShuffle = UnitCurve.bezier(startControlPoint: .init(x: 0.34, y: 0.04),
                                                          endControlPoint: .init(x: 0.32, y: 1))
    private static func gatherDuration(_ opening: Bool) -> Double { opening ? 0.445 : 0.185 }
    private static func settleDuration(_ opening: Bool) -> Double { opening ? 0.310 : 0.270 }

    let id = UUID()
    let start = Date()
    let opening: Bool
    let duration: Double
    private let cuts: [DeckCut]
    private let origin: EchoDeckPose?
    let exitHint: String?
    private let layers: Int
    private static let takeOff = UnitCurve.bezier(startControlPoint: .init(x: 0.42, y: 0),
                                                 endControlPoint: .init(x: 0.66, y: 0.6))

    init(drawFrom: EchoDeckPose?, layers: Int = 6, hint: String? = nil) {
        origin = drawFrom
        self.layers = layers
        exitHint = hint
        cuts = []
        opening = false
        duration = drawFrom == nil ? 0.389 : 0.278
    }

    init(layers: Int, opening: Bool, side: Double) {
        self.opening = opening
        self.layers = layers
        exitHint = nil
        origin = nil
        var stack = Array(0..<layers), passes: [DeckCut] = []
        func cut(_ split: Int, _ side: Double, _ seconds: Double, weave: Bool = false) {
            let upper = stack.prefix(split), lower = stack.dropFirst(split)
            var next: [Int] = []
            if weave {
                for (i, bottom) in lower.enumerated() {
                    next.append(bottom)
                    if i < upper.count { next.append(upper[i]) }
                }
            } else {
                next = Array(lower) + upper
            }
            passes.append(DeckCut(before: stack, after: next, split: split, side: side, duration: seconds, weave: weave))
            stack = next
        }
        if opening {
            cut(layers - 1, side, 0.550)
            cut(2, -side, 0.445)
        }
        cut(layers / 2, -side, opening ? 0.595 : 0.625, weave: true)
        let choices = stack.indices.filter { $0 > 0 && stack[$0] != 0 }
        cut(choices.randomElement() ?? 1, side, opening ? 0.505 : 0.535)
        cuts = passes
        let padding = Self.gatherDuration(opening) + Self.settleDuration(opening)
        duration = (passes.reduce(0.0) { $0 + $1.duration } + padding) / Self.tempo
    }

    func pose(_ id: Int, at date: Date) -> EchoDeckPose {
        let elapsed = max(0, date.timeIntervalSince(start))
        if cuts.isEmpty {
            if id != 0 {
                let depth = layers - 1 - id
                let delay = (14 * Double(depth) / Self.tempo).rounded() / 1000
                let exit = EchoDeckPose(rank: id, x: 0, y: 0.18, roll: depth.isMultiple(of: 2) ? 6 : -6,
                                        scale: 0.72, opacity: 0)
                return EchoDeckPose.fan(id).towards(exit, (elapsed - delay) / (origin == nil ? 0.300 : 0.214),
                                                    curve: Self.fanOut)
            }
            // Web Animations applies the easing once across the whole keyframe list.
            let p = Self.takeOff.value(at: min(1, elapsed / duration))
            let end = EchoDeckPose(rank: 0, x: 0, y: -0.05, roll: 2, scale: 1.32, yaw: 89)
            if let origin { return origin.towards(end, p) }
            let lift = EchoDeckPose(rank: 0, x: 0.04, y: -0.10, roll: 5, scale: 1.07)
            return p < 0.43 ? EchoDeckPose.fan(0).towards(lift, p / 0.43) : lift.towards(end, (p - 0.43) / 0.57)
        }
        var time = elapsed * Self.tempo
        let begin = Self.gatherDuration(opening)
        if time < begin {
            guard opening else {
                return EchoDeckPose.fan(id).towards(.squared(id), time / begin, curve: Self.gatherOnShuffle)
            }
            // The backmost card arrives first, including on the five-card redraw.
            let depth = Double(cuts[0].before.count - 1 - id)
            let reveal = 0.056 + depth * 0.015
            let arrival = 0.278 + depth * 0.013
            let folded = EchoDeckPose(rank: id, x: 0, y: 0.15, roll: -6, scale: 0.54, yaw: 20, opacity: 0)
            if time < reveal {
                let start = EchoDeckPose(rank: id, x: 0, y: 0.18, roll: -7, scale: 0.42, yaw: 20, opacity: 0)
                return start.towards(folded, time / reveal, curve: Self.fanOut)
            }
            let fan = EchoDeckPose.fan(id, spread: 0.93, lift: -0.012)
            if time < arrival {
                return folded.towards(fan, (time - reveal) / (arrival - reveal), curve: Self.fanOut)
            }
            return fan.towards(.squared(id), (time - arrival) / (begin - arrival), curve: Self.gatherOnOpen)
        }
        time -= begin
        for cut in cuts {
            if time <= cut.duration { return cut.pose(id, time / cut.duration) }
            time -= cut.duration
        }
        let rank = cuts.last?.after.firstIndex(of: id) ?? id
        // Settle by the new rank after the last cut, not the original layer ID.
        let end = Self.settleDuration(opening)
        let delay = Double(rank) * 0.005
        let release = 0.040 + delay
        let peak = end - 0.090 + delay
        if time <= release { return .squared(rank) }
        if time >= end { return .fan(rank) }
        let wide = EchoDeckPose.fan(rank, spread: 1.045, lift: -0.014)
        if time < peak {
            return EchoDeckPose.squared(rank).towards(wide, (time - release) / (peak - release), curve: Self.fanOut)
        }
        return wide.towards(.fan(rank), (time - peak) / (end - peak), curve: Self.fanOut)
    }
}
#endif
