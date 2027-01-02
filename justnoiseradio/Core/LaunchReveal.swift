import SwiftUI

/// Keep the reveal outside the router so sign-in, account changes and warm resumes never replay it.
struct LaunchReveal: View {
    enum Phase { case waiting, ready, bypass }

    let phase: Phase
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.0
    @State private var finished = false

    private var presentation: Phase {
        if voiceOver || scenePhase == .background { return .bypass }
        return phase
    }

    var body: some View {
        ZStack {
            if presentation == .ready && !finished {
                LaunchSurface(progress: progress, reduced: reduceMotion)
                    .transition(.identity)
            }
        }
        .onChange(of: presentation, initial: true) { _, next in
            guard !finished else { return }
            switch next {
            case .waiting:
                // The router owns the static launch image until the workspace is safe to show.
                if progress > 0 { finished = true }
            case .bypass:
                finished = true
            case .ready:
                withAnimation(.linear(duration: reduceMotion ? 0.15 : 1), completionCriteria: .removed) {
                    progress = 1
                } completion: {
                    finished = true
                }
            }
        }
    }
}

/// At rest this matches Launch Screen.storyboard, including its full-screen center.
struct LaunchSurface: View, Animatable {
    var progress = 0.0
    var reduced = false

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private func ease(_ start: Double, _ end: Double) -> Double {
        let t = min(1, max(0, (progress - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    var backdrop: Double { 1 - ease(reduced ? 0 : 0.70, 1) }
    var wordmark: Double { reduced ? backdrop : 1 - ease(0.70, 0.91) }

    // One light travels from outside the leading edge to beyond the trailing edge.
    // The mask contains only the curved rims, leaving the chrome face unchanged.
    var reflectionX: CGFloat? {
        guard !reduced, progress > 0, progress < 0.74 else { return nil }
        return 182 * progress / 0.74 - 91
    }

    var body: some View {
        ZStack {
            Color.black.opacity(backdrop)
            JustNoiseWordmark.splash
                .overlay {
                    if let reflectionX {
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .cyan.opacity(0.35), location: 0.24),
                            .init(color: .white, location: 0.46),
                            .init(color: .white, location: 0.59),
                            .init(color: .white.opacity(0.32), location: 0.78),
                            .init(color: .clear, location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 36, height: 52)
                        .rotationEffect(.degrees(18))
                        .offset(x: reflectionX)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                        .mask { Image(JustNoiseWordmark.launchRim).resizable() }
                        .transition(.identity)
                    }
                }
                .opacity(wordmark)
        }
        .ignoresSafeArea()
        // A tap on the wordmark must not start a scan through the opaque curtain.
        .contentShape(Rectangle())
        .allowsHitTesting(backdrop > 0.5)
        .accessibilityHidden(true)
    }
}

#Preview("Cold launch") {
    ZStack {
        Color(white: 0.1).ignoresSafeArea()
        JustNoiseWordmark.toolbar.frame(maxHeight: .infinity, alignment: .top)
        LaunchReveal(phase: .ready)
    }
}
