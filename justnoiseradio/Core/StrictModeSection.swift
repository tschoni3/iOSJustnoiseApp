import SwiftUI

private struct ShortcutInstructions: View {
    var body: some View {
        Text("After adding the shortcut, go back to **Library**, tap **Automation**, and turn on **When Settings is opened**.")
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Navigating to Apple's preview doesn't tell us whether the user added
/// anything. Keep those hints local to this visit to Settings.
@MainActor
struct SettingsProtectionFlow {
    enum Row: Equatable { case add, finishSetup, manual, configured }

    let check: StrictModeShortcut
    private(set) var visitedPreview = false
    private(set) var openFailed = false

    init(check: StrictModeShortcut? = nil) {
        self.check = check ?? .shared
    }

    func row(hasReturned: Bool, supportsTemplate: Bool) -> Row {
        if check.state == .missed || check.state == .unavailable {
            return supportsTemplate ? .finishSetup : .manual
        }
        if hasReturned || check.state == .passed { return .configured }
        guard supportsTemplate else { return .manual }
        return visitedPreview ? .finishSetup : .add
    }

    mutating func opened(_ url: URL, accepted: Bool) {
        openFailed = !accepted
        guard accepted else { return }
        if url == StrictModeShortcut.templateURL { visitedPreview = true }
    }

    mutating func reset() {
        visitedPreview = false
        openFailed = false
        check.close()
    }
}

struct StrictModeSection: View {
    let running: Bool
    @Binding var protection: SettingsProtectionFlow
    let openGuide: () -> Void
    @Environment(\.openURL) private var openURL
    @AppStorage(StrictModeShortcut.lastReturnKey, store: JNShared.suite) private var lastReturn = 0.0
    @AppStorage(SharedKeys.strictModeKey, store: JNShared.suite) private var enabled = false
    @AppStorage(SharedKeys.isAppsBlockedKey, store: JNShared.suite) private var sharedRunning = false

    private var active: Bool { running || sharedRunning }
    private var supportsTemplate: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 }
    private var row: SettingsProtectionFlow.Row {
        protection.row(hasReturned: lastReturn > 0, supportsTemplate: supportsTemplate)
    }

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { enabled }, set: { value in
                if StrictMode.setEnabled(value, in: JNShared.suite, local: running) {
                    protection.reset()
                }
            })) {
                Text("Strict Mode")
            }
            .disabled(active)

            if enabled && !active {
                HStack(spacing: 8) {
                    Button(action: setup) {
                        HStack {
                            Text("iOS Settings").foregroundStyle(Color.primary)
                            Spacer()
                            if row == .configured {
                                Text("Configured")
                            } else {
                                Text(row == .finishSetup ? "Finish Setup" : "Set Up")
                            }
                            Image(systemName: row == .add ? "arrow.up.right" : "chevron.right")
                                .font(.caption.bold())
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier(row == .add ? "strict.settings.setup" : "strict.settings.guide")
                    .accessibilityHint(row == .add ? "Opens the shortcut preview" : "Opens the setup guide")
                    if row == .add {
                        Button(action: openGuide) {
                            Image(systemName: "play.circle")
                                .font(.title3)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Watch setup guide")
                        .accessibilityIdentifier("strict.settings.guide")
                    }
                }
                .buttonStyle(.borderless)
                .tint(.white)
                .disabled(protection.check.state == .waiting || protection.check.state == .returning)
            }
        } footer: {
            footer
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var footer: some View {
        if active {
            Text(enabled ? "Locked until your session ends. Emergency Unzap is available." : "Enable Strict Mode after this session ends.")
        } else if !enabled {
            Text("During focus, you can’t delete apps or change modes.")
        } else if protection.openFailed {
            Text("Couldn’t open Shortcuts. Try again.")
        } else if protection.check.state == .missed || protection.check.state == .unavailable {
            Text("No automatic return. Make sure the shortcut is on.")
        } else if protection.check.state == .passed {
            Text("The shortcut brought you back to JustNoise.")
        } else if row == .finishSetup {
            ShortcutInstructions()
        } else if row == .configured {
            Text("During focus, opening Settings brings you back to JustNoise.")
        } else {
            Text("Optional. Return to JustNoise when you open Settings during focus.")
        }
    }

    private func setup() {
        guard row == .add else { return openGuide() }
        openURL(StrictModeShortcut.templateURL) { accepted in
            protection.opened(StrictModeShortcut.templateURL, accepted: accepted)
        }
    }
}

struct SettingsProtectionGuide: View {
    @Binding var protection: SettingsProtectionFlow
    let running: Bool
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @AppStorage(StrictModeShortcut.lastReturnKey, store: JNShared.suite) private var lastReturn = 0.0
    @AppStorage(SharedKeys.strictModeKey, store: JNShared.suite) private var enabled = false
    @AppStorage(SharedKeys.isAppsBlockedKey, store: JNShared.suite) private var sharedRunning = false
    @State private var showSteps = false

    private var supportsTemplate: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 }
    private var needsTemplate: Bool {
        protection.row(hasReturned: lastReturn > 0, supportsTemplate: supportsTemplate) == .add
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if supportsTemplate {
                    ShortcutInstructions()
                        .font(.subheadline)
                        .frame(maxWidth: 280)
                }
                StrictModeTutorial(videoName: supportsTemplate ? "StrictModeTutorial27" : "StrictModeTutorial",
                                   openShortcuts: { open(needsTemplate ? StrictModeShortcut.templateURL : StrictModeShortcut.shortcutsURL) })
                if protection.openFailed {
                    Text("Couldn’t open Shortcuts. Try again.")
                } else if protection.check.state == .passed {
                    Label("JustNoise opened automatically.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else if protection.check.state == .missed || protection.check.state == .unavailable {
                    Text("No automatic return. Make sure the automation is on.")
                }
                instructions
            }
            .disabled(!enabled || running || sharedRunning || protection.check.state == .waiting || protection.check.state == .returning)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 450)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(Color(white: 0.043).ignoresSafeArea())
        .navigationTitle("iOS Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { showSteps = voiceOver }
    }

    private var instructions: some View {
        DisclosureGroup("Need help?", isExpanded: $showSteps) {
            VStack(alignment: .leading, spacing: 12) {
                if supportsTemplate {
                    Text("Still in All Shortcuts? Tap the back arrow to find Library.")
                    Text("Look for Automation below Gallery, then find Protect iOS Settings.")
                    if !needsTemplate {
                        Button("Missing shortcut? Add it again") { open(StrictModeShortcut.templateURL) }
                            .accessibilityIdentifier("strict.settings.retry")
                    }
                } else {
                    Text("1. In Shortcuts, tap Automation, then + or New Automation. Choose App.")
                    Text("2. Select Settings, Is Opened and Run Immediately. Tap Next.")
                    Text("3. Create a blank automation. Add Protect iOS Settings from JustNoise and tap Done.")
                }
                Button("Check Shortcut", action: checkReturn)
                    .accessibilityIdentifier("strict.settings.check")
            }
            .multilineTextAlignment(.leading)
            .padding(.top, 8)
        }
        .font(.subheadline)
    }

    private func open(_ url: URL) {
        openURL(url) { accepted in
            protection.opened(url, accepted: accepted)
            if !accepted { showSteps = true }
        }
    }

    private func checkReturn() {
        guard enabled, !running, !sharedRunning, let url = URL(string: UIApplication.openSettingsURLString) else { return }
        protection.reset()
        protection.check.beginTest()
        openURL(url) { accepted in
            if !accepted { protection.check.returnedToGuide() }
        }
    }
}

#Preview {
    @Previewable @State var showGuide = false
    @Previewable @State var protection = SettingsProtectionFlow()
    NavigationStack {
        SettingsList("Strict Mode") {
            StrictModeSection(running: false, protection: $protection) { showGuide = true }
        }
        .navigationDestination(isPresented: $showGuide) { SettingsProtectionGuide(protection: $protection, running: false) }
    }
    .preferredColorScheme(.dark)
}
