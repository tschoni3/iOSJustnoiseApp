import FamilyControls
import SwiftUI

/// The overlay can be dismissed for emergency controls. Keep the handoff tied
/// to the actual manual session even if the view or process is recreated.
struct FirstZapSession {
    static let key = "jnFirstZapSessionID"
    static let modeKey = "jnFirstZapModeID"
    var defaults: UserDefaults = .standard
    var workspace: FocusWorkspace? = nil
    private var modeKey: String { workspace?.key(Self.modeKey) ?? Self.modeKey }
    private var sessionKey: String { workspace?.key(Self.key) ?? Self.key }
    var pendingKey: String { workspace?.key(JNOnboarding.pendingKey) ?? JNOnboarding.pendingKey }

    var pendingModeID: UUID? {
        guard defaults.bool(forKey: pendingKey),
              let value = defaults.string(forKey: modeKey) else { return nil }
        return UUID(uuidString: value)
    }

    func ready(mode: Mode) {
        guard defaults.bool(forKey: pendingKey), !FirstFocusSetup.isReviewMode(mode) else { return }
        defaults.set(mode.id.uuidString, forKey: modeKey)
    }

    /// Dismissing the guide changes the UI only. A manual start of the saved
    /// first mode still counts, while schedules have no manual session ID.
    func observeStart(id: String?, mode: Mode?, phase: FirstZapPhase) {
        guard let id, let mode else { return }
        if FirstFocusSetup.isReviewMode(mode) {
            guard phase == .active else { return }
        } else {
            guard pendingModeID == mode.id else { return }
        }
        started(id: id)
    }

    func started(id: String) {
        defaults.set(id, forKey: sessionKey)
    }

    func resume(runningID: String?) -> Bool {
        guard let id = defaults.string(forKey: sessionKey) else { return false }
        guard id == runningID else {
            defaults.removeObject(forKey: sessionKey)
            return false
        }
        return true
    }

    /// Only a committed end scan finishes setup. Emergency and mirrored
    /// stops use the normal completion UI. A replay leaves real setup alone.
    func ended(scannedID: String?, review: Bool) -> Bool {
        guard let id = defaults.string(forKey: sessionKey) else { return false }
        defaults.removeObject(forKey: sessionKey)
        guard id == scannedID else { return false }
        if !review && defaults.bool(forKey: pendingKey) {
            defaults.removeObject(forKey: modeKey)
            defaults.set(false, forKey: pendingKey)
        }
        return true
    }
}

/// Only a committed change in blocking advances the guide. Canceling a scan
/// leaves it in place. Only the initial setup handoff can open it.
enum FirstZapPhase: String {
    case closed, ready, active

    func allowsScan(elapsed: TimeInterval, hasSessionClock: Bool = true) -> Bool {
        self == .ready || (self == .active && (!hasSessionClock || AccidentalStopGuard.allowsStop(elapsedSeconds: elapsed)))
    }

    func updated(blocked: Bool, manual: Bool = true) -> Self {
        if blocked && !manual { return .closed }
        return switch self {
        case .closed: .closed
        case .ready: blocked ? .active : .ready
        case .active: blocked ? .active : .closed
        }
    }
}

// Fade the timer and its button before revealing the Home controls beneath.
private struct FirstZapDissolve: AnimatableModifier {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(max(0, 1 - 2 * progress))
            .background(Color.black.ignoresSafeArea())
            .opacity(min(1, 2 * (1 - progress)))
    }
}

extension AnyTransition {
    static var firstZapExit: AnyTransition {
        .asymmetric(insertion: .identity,
                    removal: .modifier(active: FirstZapDissolve(progress: 1),
                                       identity: FirstZapDissolve(progress: 0)))
    }
}

struct FirstZapGuide: View {
    let phase: FirstZapPhase
    var scanning = false
    var elapsed: TimeInterval = 0
    var hasSessionClock = true
    var selection: FamilyActivitySelection?
    let scan: () -> Void
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var active: Bool { phase == .active }

    private var check: LocalizedStringKey {
        if selection?.applicationTokens.isEmpty == true {
            if selection?.categoryTokens.isEmpty == false {
                return "Open an app in a category you picked. You should see a block screen. Then come back here."
            }
            if selection?.webDomainTokens.isEmpty == false {
                return "Visit a website you picked. You should see a block screen. Then come back here."
            }
        }
        return "Try opening an app you picked. You should see a block screen. Then come back here."
    }

    private var websitesOnly: Bool {
        guard let selection else { return false }
        return selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty
            && !selection.webDomainTokens.isEmpty
    }

    static func clock(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds < 3600 { return String(format: "%02d:%02d", seconds / 60, seconds % 60) }
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    var body: some View {
        JNSetupPage(tint: active ? JNOnboarding.mint : JNOnboarding.violet) {
            if active {
                Text(verbatim: Self.clock(elapsed))
                    .font(ZapTimerFont.font(size: 104))
                    .tracking(-5)
                    .foregroundStyle(JNOnboarding.mint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.36)
                    .contentTransition(.numericText(countsDown: false))
                    .animation(reduced ? nil : .easeOut(duration: 0.22), value: Int(elapsed))
                    .accessibilityLabel("Time elapsed")
                    .accessibilityValue(Text(Duration.seconds(Int(elapsed)).formatted(.units(width: .wide))))
                    .padding(.bottom, 30)
                JNHeading(websitesOnly ? "Your sites are paused." : "Your apps are paused.", check)
            } else {
                FirstZapPlayMark()
                    .padding(.bottom, 34)
                JNHeading("Try your first session.", websitesOnly
                    ? "Tap below, then hold your phone against your Zap to pause the sites you picked."
                    : "Tap below, then hold your phone against your Zap to pause the apps you picked.")
            }
        } footer: {
            let enabled = phase.allowsScan(elapsed: elapsed, hasSessionClock: hasSessionClock)
            Button(action: scan) {
                Text(active ? "Scan to end session" : "Scan to start session")
            }
            .buttonStyle(JNPrimaryButton())
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
            .jnAppear(0.52)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 16)
            .accessibilityLabel("Go to Zap controls")
        }
        .allowsHitTesting(!scanning)
        .animation(reduced ? nil : JNOnboarding.transition, value: phase)
    }
}

/// Echoes the intro grid without repeating the hardware pairing visual.
private struct FirstZapPlayMark: View {
    var body: some View {
        Canvas { context, size in
            let pitch = size.height / 19
            var dots = Path()
            for row in -9...9 {
                let last = min(15, 16 - abs(row) * 2 + 1)
                for column in 0...max(0, last) {
                    let x = size.width / 2 + (CGFloat(column) - 6) * pitch
                    let y = size.height / 2 + CGFloat(row) * pitch
                    let radius = pitch * 0.36
                    dots.addEllipse(in: CGRect(x: x - radius, y: y - radius,
                                               width: radius * 2, height: radius * 2))
                }
            }
            context.fill(dots, with: .linearGradient(
                Gradient(colors: [.white, JNOnboarding.violet, Color(red: 0.55, green: 0.4, blue: 1)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
        }
        .frame(width: 190, height: 190)
        .shadow(color: JNOnboarding.violet.opacity(0.45), radius: 16)
        .accessibilityHidden(true)
        .jnAppear(0)
    }
}

#Preview("First scan") {
    FirstZapGuide(phase: .ready, scan: {}, close: {})
}

#Preview("Check a blocked app") {
    FirstZapGuide(phase: .active, elapsed: 7, scan: {}, close: {})
}
