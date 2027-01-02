import SwiftUI

struct NFCActivationView: View {
    @EnvironmentObject private var nfcViewModel: NFCViewModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("hasSeenZapScanGuide") private var hasSeenZapScanGuide = false
    @State private var story: JNStoryProgress
    @State private var showIntroduction = false
    @State private var activateAfterIntroduction = false
    @State private var help = false
    // Keep the Meet scene intact until its parent presents the successful scan.
    @State private var startedPairing = false
    private let onScanTint: (Color) -> Void
    private let onContinue: () -> Void

    init(includeIntroduction: Bool = false,
         onScanTint: @escaping (Color) -> Void = { _ in },
         onContinue: @escaping () -> Void = {}) {
        var initial = JNStoryProgress()
        // A legacy installation waiting for activation resumes directly at Meet Zap.
        if !includeIntroduction { initial.skip() }
        _story = State(initialValue: initial)
        self.onScanTint = onScanTint
        self.onContinue = onContinue
    }

    var body: some View {
        ZapAccessGate(proceed: startPairing) { activate in
            Group {
                if help {
                    JNSetupPage(tint: JNOnboarding.coral, back: { help = false }) {
                        Image(systemName: "wave.3.right.circle")
                            .font(.system(size: 78, weight: .light)).foregroundStyle(JNOnboarding.coral)
                            .padding(.bottom, 50).accessibilityHidden(true).jnAppear()
                        JNHeading("Zap not connecting?", "Keep the back of your phone close to your Zap. Slowly move it until your phone picks up the signal.")
                        Text("A thick case can get in the way.")
                            .font(.subheadline).foregroundStyle(JNOnboarding.secondary).padding(.top, 25)
                    } footer: {
                        Button("Watch how it works") { showIntroduction = true }.buttonStyle(.plain)
                        Button("Try again", action: activate).buttonStyle(JNPrimaryButton())
                    }
                } else {
                    JNStoryScreen(story: $story, isPaired: nfcViewModel.isActivated && !startedPairing,
                                  isScanning: nfcViewModel.scanningZap,
                                  howItWorks: { showIntroduction = true }, setup: activate)
                }
            }
            // Keep the current page behind Core NFC so cancelling resumes in place.
            .disabled(nfcViewModel.scanningZap || showIntroduction)
            .background(Color.black.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .animation(reduced ? nil : JNOnboarding.transition, value: help)
            .alert(item: $nfcViewModel.activeAlert) { alert in
                switch alert {
                case .error(let item):
                    return Alert(title: item.title, message: item.message,
                                 dismissButton: .default(Text("OK")) { help = true })
                }
            }
            .fullScreenCover(isPresented: $showIntroduction, onDismiss: {
                guard activateAfterIntroduction else { return }
                activateAfterIntroduction = false
                activate()
            }) {
                OnboardingVideoOverlay(continueTitle: nfcViewModel.isActivated ? "Continue" : "Activate Zap") {
                    activateAfterIntroduction = true
                }
            }
        }
    }

    private func startPairing() {
        guard !nfcViewModel.scanningZap else { return }
        if nfcViewModel.isActivated {
            onContinue()
            return
        }
        startedPairing = true
        onScanTint(JNStoryIllustrations.tint(for: story.idea))
        #if JN_FIRST_SESSION_REVIEW
        if !nfcViewModel.isPairingReview { hasSeenZapScanGuide = true }
        #else
        hasSeenZapScanGuide = true
        #endif
        nfcViewModel.startScanning(purpose: .activation)
    }
}

#if JN_FIRST_SESSION_REVIEW
struct ReviewPairingView: View {
    var onScanTint: (Color) -> Void = { _ in }
    let onPaired: () -> Void
    @StateObject private var reader = NFCViewModel.pairingReview()

    var body: some View {
        NFCActivationView(includeIntroduction: true, onScanTint: onScanTint, onContinue: onPaired)
            .environmentObject(reader)
            .onChange(of: reader.isActivated) { _, paired in
                if paired { onPaired() }
            }
            .onDisappear { reader.cancelPairingReview() }
    }
}
#endif

#Preview {
    NFCActivationView().environmentObject(NFCViewModel())
}
