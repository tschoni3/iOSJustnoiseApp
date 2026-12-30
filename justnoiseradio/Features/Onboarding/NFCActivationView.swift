import SwiftUI

struct NFCActivationView: View {
    @EnvironmentObject private var nfcViewModel: NFCViewModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("hasCompletedOnboarding") private var completed = false
    @AppStorage(JNOnboarding.pendingKey) private var pendingSetup = false
    @AppStorage("hasSeenZapScanGuide") private var hasSeenZapScanGuide = false
    @State private var showIntroduction = false
    @State private var scanAfterIntroduction = false
    @State private var help = false

    private var canEdit: Bool {
        pendingSetup && !nfcViewModel.isAppsBlocked && !nfcViewModel.scanningZap
    }

    private func editMode() {
        completed = false
    }

    var body: some View {
        Group {
            if nfcViewModel.scanningZap {
                JNScanPage(message: "Connecting…")
            } else if help {
                JNSetupPage(tint: JNOnboarding.coral, back: { help = false }) {
                    Image(systemName: "wave.3.right.circle")
                        .font(.system(size: 78, weight: .light)).foregroundStyle(JNOnboarding.coral)
                        .padding(.bottom, 50).accessibilityHidden(true).jnAppear()
                    JNHeading("Zap not connecting?", "Keep the back of your phone close to your Zap. Slowly move it until your phone picks up the signal.")
                    Text("A thick case can get in the way.")
                        .font(.subheadline).foregroundStyle(JNOnboarding.secondary).padding(.top, 25)
                } footer: {
                    Button("Watch how it works") { showIntroduction = true }.buttonStyle(.plain)
                    Button("Try again", action: startActivation).buttonStyle(JNPrimaryButton())
                }
            } else {
                JNSetupPage(tint: JNOnboarding.mint, back: canEdit ? editMode : nil) {
                    JNHeading("Connect your Zap.", "Start the scan, then hold your phone against your Zap.")
                        .padding(.bottom, 24)
                    Button(action: startActivation) { JNZapRings() }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Connect Zap")
                        .jnAppear(0.35)
                    Button("Watch how it works") { showIntroduction = true }
                        .font(.subheadline).tint(JNOnboarding.secondary).frame(minHeight: 44)
                } footer: {
                    Link("Don’t have a Zap?", destination: URL(string: "https://justnoise.shop/pages/the-zap")!)
                        .foregroundStyle(.white).frame(minHeight: 44)
                    Button("Start scan", action: startActivation).buttonStyle(JNPrimaryButton()).jnAppear(0.66)
                }
            }
        }
        .animation(reduced ? nil : JNOnboarding.transition, value: help)
        .alert(item: $nfcViewModel.activeAlert) { alert in
            switch alert {
            case .error(let item):
                return Alert(title: item.title, message: item.message,
                             dismissButton: .default(Text("OK")) { help = true })
            }
        }
        .fullScreenCover(isPresented: $showIntroduction, onDismiss: {
            guard scanAfterIntroduction else { return }
            scanAfterIntroduction = false
            startActivation()
        }) {
            OnboardingVideoOverlay(continueTitle: "Start scan") { scanAfterIntroduction = true }
        }
    }

    private func startActivation() {
        guard !nfcViewModel.isActivated, !nfcViewModel.scanningZap else { return }
        hasSeenZapScanGuide = true
        nfcViewModel.startScanning(purpose: .activation)
    }
}

/// Core NFC owns the system reader sheet, including cancellation.
struct JNScanPage: View {
    let message: LocalizedStringKey
    var body: some View {
        JNSetupPage(tint: JNOnboarding.mint) {
            JNZapRings(scanning: true)
            Text("Hold your phone\nagainst your Zap.").font(.title.bold()).tracking(-1)
            Text(message).foregroundStyle(JNOnboarding.mint).padding(.top, 22)
        } footer: {
            EmptyView()
        }
    }
}

#Preview {
    NFCActivationView().environmentObject(NFCViewModel())
}
