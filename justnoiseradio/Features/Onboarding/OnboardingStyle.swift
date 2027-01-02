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
