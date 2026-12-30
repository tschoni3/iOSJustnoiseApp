import SwiftUI

enum JNOnboarding {
    static let mint = Color(red: 0.32, green: 0.95, blue: 0.875)
    static let violet = Color(red: 0.78, green: 0.72, blue: 1)
    static let coral = Color(red: 1, green: 0.54, blue: 0.46)
    static let secondary = Color(white: 0.73)
    static let panel = Color(white: 0.085)
    static let presets = ["Focus", "Work", "Study", "Sleep"]
    static let initialMode = presets[0]
    static let pendingKey = "jnFirstModeAwaitingSetup"
    static let transition = Animation.easeInOut(duration: 0.38)
}

struct JNPrimaryButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .tracking(-0.45)
            .foregroundStyle(.black)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(.white, in: Capsule())
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}

struct JNBack: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 22, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Back")
        .buttonStyle(.plain)
    }
}

struct JNGlow: View {
    let tint: Color
    var body: some View {
        RadialGradient(colors: [tint.opacity(0.18), tint.opacity(0.05), .clear],
                       center: .top, startRadius: 0, endRadius: 265)
            .background(.black)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

private struct JNAppearance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    let delay: Double
    @State private var entered = false

    func body(content: Content) -> some View {
        let visible = entered || reduceMotion
        content
            .opacity(visible ? 1 : 0)
            .blur(radius: visible ? 0 : 7)
            .offset(y: visible ? 0 : 8)
            .allowsHitTesting(visible)
            .task {
                if !reduceMotion && delay > 0 {
                    try? await Task.sleep(for: .seconds(delay))
                }
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { entered = true }
            }
    }
}

extension View {
    func jnAppear(_ delay: Double = 0) -> some View {
        modifier(JNAppearance(delay: delay))
    }
}

/// Keeps the primary action in the safe area while shorter displays and large type scroll.
struct JNSetupPage<Content: View, Footer: View>: View {
    var tint: Color = JNOnboarding.violet
    var back: (() -> Void)? = nil
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            if let back {
                JNBack(action: back)
                    .padding(.leading, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            GeometryReader { area in
                ScrollView {
                    VStack(spacing: 0) { content() }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 16)
                        .frame(minHeight: area.size.height)
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
            VStack(spacing: 12) { footer() }
                .padding(.horizontal, 28)
                .padding(.top, 8)
                .padding(.bottom, 22)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(JNGlow(tint: tint))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
    }
}

struct JNHeading: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    init(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(title)
                .font(.largeTitle.bold()).tracking(-1.3)
                .minimumScaleFactor(0.88)
                .accessibilityAddTraits(.isHeader)
                .jnAppear(0.08)
            Text(detail)
                .font(.body)
                .foregroundStyle(JNOnboarding.secondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .jnAppear(0.32)
        }
    }
}

/// A twisted band of dots. The same geometry becomes a quieter halo after pairing.
struct JNOnboardingOrbit: View {
    let tint: Color
    var twist: Double = 0.14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30,
                                paused: reduceMotion || scenePhase != .active)) { frame in
            let time = reduceMotion ? 0 : frame.date.timeIntervalSince(start)
            Canvas { context, size in
                let side = min(size.width, size.height)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                for band in 0..<13 {
                    var path = Path()
                    let u = Double(band) / 12
                    for j in 0..<94 {
                        let angle = Double(j) / 94 * .pi * 2 + u * 0.27 + time * 0.085
                        let wave = cos(3 * angle + u * 3.6 - time * 0.76)
                        let radius = side * (0.32 + u * 0.134 + 0.05 * wave)
                        let point = CGPoint(x: center.x + radius * cos(angle),
                                            y: center.y + radius * sin(angle + twist * wave))
                        let d = max(0.9, side * (0.0065 + 0.0025 * wave))
                        path.addEllipse(in: CGRect(x: point.x - d/2, y: point.y - d/2, width: d, height: d))
                    }
                    context.fill(path, with: .color(tint.opacity(0.42 + 0.33 * sin(u * .pi))))
                }
            }
        }
        .background(RadialGradient(colors: [tint.opacity(0.15), .clear], center: .center, startRadius: 0, endRadius: 124))
        .accessibilityHidden(true)
    }
}

struct JNZapRings: View {
    var scanning = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        JNStoryZapArtwork(tint: JNOnboarding.mint)
            .overlay {
                GeometryReader { area in
                    let unit = area.size.width / 342
                    // The top of the phone meets the disc. While the reader
                    // is open, keep it in place so the cue is to hold still.
                    let holding = scanning || reduceMotion || phase != .active
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: holding)) { frame in
                        let time = frame.date.timeIntervalSinceReferenceDate
                        let travel = holding ? 0 : max(0, cos(time * 2 * .pi / 3.4))
                        let outline = RoundedRectangle(cornerRadius: 20 * unit, style: .continuous)
                        outline
                            .fill(Color(white: 0.10))
                            .overlay(outline.strokeBorder(.white.opacity(0.82), lineWidth: 2 * unit))
                            .overlay(alignment: .top) {
                                Capsule().fill(.white.opacity(0.82))
                                    .frame(width: 22 * unit, height: 6 * unit)
                                    .padding(.top, 10 * unit)
                            }
                            .frame(width: 84 * unit, height: 150 * unit)
                            .position(x: area.size.width / 2,
                                      y: area.size.height / 2 + (145 + 40 * travel * travel) * unit)
                    }
                }
                .mask(LinearGradient(colors: [.white, .clear],
                                     startPoint: UnitPoint(x: 0.5, y: 0.83), endPoint: .bottom))
            }
            .clipped()
            .frame(maxWidth: 328)
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }
}
