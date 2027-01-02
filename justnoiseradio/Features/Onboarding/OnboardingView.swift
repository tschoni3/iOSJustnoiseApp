import AVKit
import SwiftUI

/// Shared by first-run onboarding and the Settings replay action.
struct OnboardingVideoOverlay: View {
    var continueTitle: LocalizedStringKey = "Continue"
    var onContinue: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var player: AVQueuePlayer?
    @State private var playerLooper: AVPlayerLooper?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .accessibilityLabel("Close guide")
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("How it works")
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    Group {
                        if let player {
                            InlineVideoSurface(player: player)
                                .aspectRatio(1350.0 / 1080.0, contentMode: .fit)
                                .accessibilityHidden(true)
                        } else {
                            Text("The video is unavailable. You can continue setup.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(24)
                                .frame(maxWidth: .infinity, minHeight: 180)
                        }
                    }
                    .background(.white.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .overlay {
                        RoundedRectangle(cornerRadius: 24)
                            .strokeBorder(.white.opacity(0.1), lineWidth: 1)
                    }

                    VStack(spacing: 20) {
                        instructionStep(1, title: "Tap", detail: "Tap the Zap button in the app.")
                        instructionStep(2, title: "Hold", detail: "Hold your phone against Zap.")
                        instructionStep(3, title: "Done", detail: "Wait for the tone. You’re all set.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: 520)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                onContinue?()
                dismiss()
            } label: {
                Text(continueTitle)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 24)
                    .padding(.vertical, 16)
                    .padding(.horizontal, 24)
                    .foregroundStyle(.black)
                    .background(.white, in: Capsule())
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity)
            .background(Color.black)
        }
        .onAppear {
            guard player == nil,
                  let url = Bundle.main.url(forResource: "JN_onboarding_intro", withExtension: "mp4") else { return }
            let introduction = AVQueuePlayer()
            playerLooper = AVPlayerLooper(player: introduction, templateItem: AVPlayerItem(url: url))
            player = introduction
            introduction.play()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { player?.play() }
            else { player?.pause() }
        }
        .onDisappear {
            player?.pause()
            playerLooper?.disableLooping()
            playerLooper = nil
            player?.removeAllItems()
            player = nil
        }
    }

    private func instructionStep(_ number: Int, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(number.formatted())
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.1), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

}
