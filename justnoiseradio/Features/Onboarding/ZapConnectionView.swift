import FamilyControls
import SwiftUI

/// One clock for the burst, the haptic and the handoff. Resuming the scene
/// continues the same confirmation instead of starting another pulse.
struct ZapConnectionTiming {
    static let burst = 0.72
    static let glowRise = 0.08
    static let glowFade = 0.94
    static let glowDuration = glowRise + glowFade
    static let duration = 3.4
    private(set) var start: Date?
    private(set) var didPulse = false

    mutating func begin(freshScan: Bool, at now: Date) {
        guard freshScan, start == nil else { return }
        start = now
    }

    @discardableResult
    mutating func pulse(at now: Date, reduced: Bool) -> Bool {
        guard let start, !didPulse else { return false }
        let time = now.timeIntervalSince(start)
        let hit = reduced ? 0 : Self.burst
        guard time >= hit, time < hit + 0.18 else { return false }
        didPulse = true
        return true
    }

    static func glow(at time: TimeInterval) -> Double {
        let elapsed = time - burst
        return ease(elapsed / glowRise) * (1 - ease((elapsed - glowRise) / glowFade))
    }

    static func ease(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }
}

/// A valid Zap read completes activation. Only older interrupted setups or
/// revoked Screen Time access need the recovery action after pairing.
struct ZapConnectionView: View {
    enum Stage { case connected, access }
    private static let connectedTitle: LocalizedStringKey = "Your Zap is connected"

    var tint = JNStoryIllustrations.tint(for: 0)
    var freshScan = false
    var leadsToWelcome = true
    var hasAccess: () -> Bool = { AuthorizationCenter.shared.authorizationStatus.allowsBlocking }
    var initial: Stage? = nil
    let onContinue: () -> Void

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showAccess = false
    @State private var advanced = false
    @State private var timing = ZapConnectionTiming()

    private var access: Bool { initial == .access || (initial == nil && showAccess) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60,
                                paused: phase != .active || access || reduced || voiceOver || timing.start == nil)) { tick in
            let pulse = timing.start.map { ZapPulse(date: tick.date, start: $0) }
            scene(pulse: reduced || voiceOver ? nil : pulse)
        }
        .foregroundStyle(.white)
        .task(id: phase) { await confirmScan() }
    }

    private func scene(pulse: ZapPulse?) -> some View {
        let showSwarm = freshScan && !reduced && !voiceOver
        let light = showSwarm ? ZapSwarm.tint.mix(with: tint, by: pulse?.drawIn ?? 0) : tint
        let handoff = access ? 0 : (pulse?.handoff ?? 0)
        return ZStack {
            if access {
                JNStoryAtmosphere(page: .hours, tint: .orange)
            } else {
                Color.black.ignoresSafeArea()
                JNStoryAtmosphere(page: .meet, tint: light, zapReveal: showSwarm ? (pulse?.reveal ?? 0) : 1)
                    .opacity(pulse?.ambient ?? 1)
                if leadsToWelcome, handoff > 0 {
                    WelcomeBackdrop(live: false).opacity(handoff)
                }
            }
            VStack(spacing: 0) {
                JNStoryHeader(back: nil, filmProgress: leadsToWelcome ? handoff : 0)
                    .opacity(leadsToWelcome ? 1 : 1 - handoff)
                if access {
                    ZapAccessGate(proceed: onContinue) { activate in
                        explanation(activate)
                    }
                } else {
                    confirmation(pulse: pulse, light: light, showSwarm: showSwarm)
                }
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 480)
        }
    }

    private func confirmScan() async {
        // Let the NFC sheet leave the foreground before timing the confirmation.
        guard initial == nil, !access, !advanced, phase == .active else { return }
        timing.begin(freshScan: freshScan, at: Date())
        if let start = timing.start {
            let skipAnimation = reduced || voiceOver
            let haptic = ZapGlowHaptic()
            defer { haptic.stop() }
            if !skipAnimation {
                let burst = start.addingTimeInterval(ZapConnectionTiming.burst)
                if !timing.didPulse && burst.timeIntervalSinceNow > 0 { haptic.prepare() }
                let delay = burst.timeIntervalSinceNow
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            }
            guard !Task.isCancelled, phase == .active else { return }
            let now = Date()
            if timing.pulse(at: now, reduced: skipAnimation) {
                let elapsed = now.timeIntervalSince(start) - ZapConnectionTiming.burst
                if skipAnimation || !haptic.play(elapsed: elapsed) {
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred(intensity: 1)
                }
            }
            if !skipAnimation {
                let remaining = start.addingTimeInterval(ZapConnectionTiming.duration).timeIntervalSinceNow
                if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            }
        }
        guard !Task.isCancelled, phase == .active, !advanced else { return }
        if hasAccess() {
            // The timeline has already faded the confirmation. A second animated
            // removal keeps the outgoing screen alive while sign-in appears.
            advanced = true
            var transition = Transaction(animation: nil)
            transition.disablesAnimations = true
            withTransaction(transition) {
                onContinue()
            }
        } else {
            withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { showAccess = true }
        }
    }

    private func confirmation(pulse: ZapPulse?, light: Color, showSwarm: Bool) -> some View {
        GeometryReader { area in
            // Reserve the same space as Meet Zap's two links and primary action.
            let footer: CGFloat = 44 + 4 + 56 + 4 + 44 + 16 + 10
            let height = area.size.height - footer
            let exit = pulse?.handoff ?? 0
            let side = min(342, max(196, height - 96))
            VStack(spacing: 0) {
                Text(Self.connectedTitle)
                    .font(.title.bold()).tracking(-0.9)
                    .accessibilityAddTraits(.isHeader)
                    .opacity(pulse?.title ?? (freshScan && !reduced && !voiceOver ? 0 : 1))
                Spacer(minLength: 12)
                // A verified read can replace Meet Zap before iOS dismisses the NFC sheet.
                JNStoryZapArtwork(tint: light, pulse: pulse, showsSwarm: showSwarm,
                                  isScanning: freshScan && phase == .inactive && timing.start == nil)
                    .frame(maxWidth: side)
                    .opacity(1 - exit)
                Spacer(minLength: 12)
            }
            .padding(.top, height < 460 ? 16 : 32)
            .padding(.bottom, footer)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func explanation(_ activate: @escaping () -> Void) -> some View {
        let authorized = hasAccess()
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                        Text(Self.connectedTitle)
                    }
                    .font(.subheadline)
                    .foregroundStyle(JNOnboarding.secondary)
                    .padding(.bottom, 20)
                    Text("Why we need access")
                        .font(.title.bold()).tracking(-0.9)
                        .accessibilityAddTraits(.isHeader)
                    Text(authorized
                         ? "Screen Time access is already on. This is what it means here."
                         : "Apple asks about Screen Time next. This is what it means here.")
                        .foregroundStyle(JNOnboarding.secondary)
                        .padding(.top, 8)
                        .fixedSize(horizontal: false, vertical: true)
                    details.padding(.top, 20)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 32)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            Button("Continue", action: activate)
                .buttonStyle(JNPrimaryButton())
                .accessibilityHint(authorized ? "Continue setup" : "Request Screen Time access")
                .padding(.top, 16)
                .padding(.bottom, 10)
        }
        .multilineTextAlignment(.leading)
    }

    private var details: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                if textSize <= .large {
                    HStack(spacing: 4) {
                        blockingRow.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        HookTiles()
                            .fixedSize()
                            .scaleEffect(0.35)
                            .saturation(0).opacity(0.75)
                            .frame(width: 64, height: 28)
                    }
                }
                blockingRow
            }
            Divider().overlay(.white.opacity(0.09))
            row("checkmark", "App names stay on your iPhone", "Your iPhone handles the app list")
            Divider().overlay(.white.opacity(0.09))
            row("xmark", "Can’t see what you do in them", "No messages, no pages, no searches")
            Divider().overlay(.white.opacity(0.09))
            row("gearshape", "You can switch it off", "Any time, in your iPhone settings")
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 16)
        .background(Color(white: 0.102).opacity(0.88), in: RoundedRectangle(cornerRadius: 20))
    }

    private var blockingRow: some View {
        row("checkmark", "Blocks the apps you pick", "Only while a session is on")
    }

    private func row(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).tracking(-0.35)
                Text(detail).font(.footnote).foregroundStyle(JNOnboarding.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Zap connected") {
    ZapConnectionView(initial: .connected, onContinue: {})
}

#Preview("Screen Time") {
    ZapConnectionView(hasAccess: { false }, initial: .access, onContinue: {})
}
