import AVKit
import FamilyControls
import ManagedSettings
import SwiftUI

struct FirstModeSetupView: View {
    private enum Step { case name, access, why, apps }
    @EnvironmentObject private var nfcViewModel: NFCViewModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage(JNOnboarding.pendingKey) private var pendingSetup = false
    @State private var modeName = JNOnboarding.initialMode
    @State private var selection = FamilyActivitySelection()
    @State private var editingModeID: UUID?
    @State private var loadedDraft = false
    @State private var step: Step = .name
    @State private var showPicker = false
    @State private var requestingAuthorization = false
    @State private var errorMessage: String?
    @State private var permissionDenied = false
    @FocusState private var editing: Bool
    var back: () -> Void = {}

    private var name: String { modeName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var approved: Bool { AuthorizationCenter.shared.authorizationStatus.allowsBlocking }

    var body: some View {
        Group {
            switch step {
            case .name: namePage
            case .access: accessPage
            case .why: whyPage
            case .apps: appsPage
            }
        }
        .animation(reduced ? nil : JNOnboarding.transition, value: step)
        .familyActivityPicker(isPresented: $showPicker, selection: $selection)
        .onAppear {
            guard !loadedDraft else { return }
            loadedDraft = true
            if let mode = nfcViewModel.selectedMode, mode.selectedApps.hasBlockingTargets {
                editingModeID = mode.id
                selection = mode.selectedApps
                modeName = mode.name
                if pendingSetup { step = approved ? .apps : .access }
            }
        }
        .onChange(of: phase) { _, phase in
            if phase == .active && approved && permissionDenied {
                permissionDenied = false
                errorMessage = nil
            }
        }
        .onChange(of: selection.hasBlockingTargets) { _, hasTargets in
            if hasTargets && step == .apps { errorMessage = nil }
        }
    }

    private func move(_ next: Step) {
        editing = false
        errorMessage = nil
        step = next
    }

    @ViewBuilder private var warning: some View {
        if nfcViewModel.isAppsBlocked {
            Text("End your current focus session before changing your mode.")
                .font(.subheadline).foregroundStyle(JNOnboarding.coral)
        } else if let errorMessage {
            Text(errorMessage).font(.subheadline).foregroundStyle(JNOnboarding.coral)
        }
    }

    private var namePage: some View {
        JNSetupPage(back: back) {
            if !editing {
                JNOnboardingOrbit(tint: JNOnboarding.violet, twist: 0.39)
                    .frame(width: 230, height: 230)
                    .padding(.bottom, 32)
                    .jnAppear()
            }
            JNHeading("Name your first mode.", "A mode is a group of apps you can pause together.")
            HStack(spacing: 12) {
                Image(systemName: "pencil.line").foregroundStyle(JNOnboarding.secondary).accessibilityHidden(true)
                TextField("Mode name", text: $modeName)
                    .focused($editing)
                    .textInputAutocapitalization(.words)
                    .multilineTextAlignment(.leading)
                    .font(.body.weight(.medium))
                    .accessibilityLabel("Mode name")
                    .onSubmit(advance)
                    .onChange(of: modeName) { _, _ in errorMessage = nil }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 60)
            .background(JNOnboarding.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(editing ? JNOnboarding.violet : .white.opacity(0.14)))
            .padding(.top, 32)
            .jnAppear(0.45)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                ForEach(JNOnboarding.presets, id: \.self) { preset in
                    Button {
                        modeName = preset
                        editing = false
                    } label: {
                        Text(preset)
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(JNOnboarding.panel, in: Capsule())
                            .overlay(Capsule().stroke(modeName == preset ? JNOnboarding.violet.opacity(0.7) : .white.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(modeName == preset ? .isSelected : [])
                }
            }
            .padding(.top, 13).jnAppear(0.58)
        } footer: {
            warning
            Button("Choose apps", action: advance)
                .buttonStyle(JNPrimaryButton())
                .disabled(nfcViewModel.isAppsBlocked)
                .jnAppear(0.77)
        }
    }

    private func advance() {
        guard !nfcViewModel.isAppsBlocked else { return }
        guard !name.isEmpty else {
            errorMessage = String(localized: "Give your mode a name.")
            editing = true
            return
        }
        modeName = name
        move(approved ? .apps : .access)
    }

    private var accessPage: some View {
        JNSetupPage(back: { move(.name) }) {
            Image("jn_intro_apps").resizable().scaledToFit().frame(maxWidth: 250)
                .blendMode(.screen)
                .overlay(alignment: .bottom) {
                    Image(systemName: "pause.fill")
                        .font(.title3).foregroundStyle(.black)
                        .frame(width: 44, height: 44)
                        .background(Color(white: 0.95), in: Circle())
                        .offset(x: 38, y: 4)
                }
                .accessibilityHidden(true).padding(.bottom, 65).jnAppear()
            JNHeading("Let Zap pause apps.", "Allow JustNoise to block the apps you choose during a session.")
        } footer: {
            warning
            if permissionDenied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .tint(JNOnboarding.violet)
            }
            Button("Why is this needed?") { move(.why) }
                .buttonStyle(.plain).frame(minHeight: 44)
            Button {
                Task { await chooseApps() }
            } label: {
                if requestingAuthorization { ProgressView().tint(.black) }
                else { Text(approved ? "Choose apps" : "Allow access") }
            }
            .buttonStyle(JNPrimaryButton())
            .disabled(requestingAuthorization || nfcViewModel.isAppsBlocked)
            .jnAppear(0.68)
        }
        .disabled(requestingAuthorization)
    }

    private var whyPage: some View {
        JNSetupPage(back: { move(.access) }) {
            Image(systemName: "checkmark.shield").font(.system(size: 62, weight: .light))
                .foregroundStyle(JNOnboarding.violet).accessibilityHidden(true)
                .padding(.bottom, 60).jnAppear()
            JNHeading("You’re in control.", "JustNoise uses this permission to pause the apps you pick when you start a session.")
            Text("You can change access in your phone’s settings.")
                .font(.subheadline).foregroundStyle(JNOnboarding.secondary)
                .padding(.top, 26).jnAppear(0.55)
        } footer: {
            Button("Back to setup") { move(.access) }.buttonStyle(JNPrimaryButton())
        }
    }

    private var appsPage: some View {
        FirstModeAppsPage(selection: $selection, blocked: nfcViewModel.isAppsBlocked,
                          back: { move(.name) }, choose: {
            if approved { showPicker = true } else { move(.access) }
        }, save: saveMode) { warning }
    }

    @MainActor private func chooseApps() async {
        guard !requestingAuthorization, !nfcViewModel.isAppsBlocked else { return }
        requestingAuthorization = true
        errorMessage = nil
        defer { requestingAuthorization = false }
        do {
            if !approved { try await AuthorizationCenter.shared.requestAuthorization(for: .individual) }
            guard !Task.isCancelled else { return }
            guard approved else {
                permissionDenied = true
                errorMessage = String(localized: "Allow Screen Time access to choose apps to block.")
                return
            }
            permissionDenied = false
            move(.apps)
        } catch {
            permissionDenied = true
            errorMessage = String(localized: "Screen Time access wasn’t granted. Try again to choose apps to block.")
        }
    }

    private func saveMode() {
        guard !nfcViewModel.isAppsBlocked, !requestingAuthorization else { return }
        guard !name.isEmpty else { move(.name); return }
        guard approved else {
            move(.access)
            permissionDenied = true
            errorMessage = String(localized: "Allow Screen Time access before saving your mode.")
            return
        }
        guard selection.hasBlockingTargets else {
            errorMessage = String(localized: "Choose at least one app to continue.")
            return
        }
        let mode = Mode(id: editingModeID ?? UUID(), name: name, selectedApps: selection)
        if nfcViewModel.modes.contains(where: { $0.id == mode.id }) {
            nfcViewModel.updateMode(mode)
        } else {
            nfcViewModel.addMode(mode)
        }
        guard !nfcViewModel.strictModeLocked else { return }
        nfcViewModel.selectedMode = mode
        pendingSetup = true
        hasCompletedOnboarding = true
    }
}

struct FirstModeAppsPage<Warning: View>: View {
    @Binding var selection: FamilyActivitySelection
    let blocked: Bool
    let back: () -> Void
    let choose: () -> Void
    let save: () -> Void
    @ViewBuilder var warning: () -> Warning
    @State private var suggestions: [ApplicationToken] = []

    var body: some View {
        JNSetupPage(back: back) {
            JNHeading("What can wait?", "Pick the apps you want to pause. Everything else stays available.")
                .padding(.bottom, 32)
            VStack(alignment: .leading, spacing: 24) {
                Button(action: choose) {
                    BlockedAppsCard(selection: selection)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: "chevron.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(16).accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Select apps to block")
                SuggestedAppsSection(selection: $selection, suggestions: suggestions)
                    .padding(.leading, 16)
            }
            .multilineTextAlignment(.leading)
            .disabled(blocked)
            Text("You can change this list anytime.")
                .foregroundStyle(JNOnboarding.secondary).font(.footnote).padding(.top, 27)
        } footer: {
            warning()
            Button("Save mode", action: save).buttonStyle(JNPrimaryButton())
                .disabled(blocked)
        }
        .modifier(SuggestedAppsLoader(suggestions: $suggestions))
    }
}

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
