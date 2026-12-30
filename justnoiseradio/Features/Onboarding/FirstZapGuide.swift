import FamilyControls
import SwiftUI

/// Only a committed change in blocking advances the guide. Canceling a scan
/// leaves it in place. Only the initial setup handoff can open it.
enum FirstZapPhase: String {
    case closed, ready, active

    func updated(blocked: Bool) -> Self {
        switch self {
        case .closed: .closed
        case .ready: blocked ? .active : .ready
        case .active: blocked ? .active : .closed
        }
    }
}

struct FirstZapGuide: View {
    let phase: FirstZapPhase
    var scanning = false
    var elapsed: TimeInterval = 0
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
        Group {
            if scanning {
                JNScanPage(message: active ? "Ending your session…" : "Starting your session…")
            } else {
                JNSetupPage(tint: active ? JNOnboarding.mint : JNOnboarding.violet) {
                    if active {
                        Text(verbatim: Self.clock(elapsed))
                            .font(.system(size: 104, weight: .semibold).monospacedDigit())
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
                    Button(action: scan) {
                        Text(active ? "Scan to end session" : "Scan to start session")
                    }
                    .buttonStyle(JNPrimaryButton())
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
            }
        }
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
