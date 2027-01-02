import FamilyControls
import ManagedSettings
import SwiftUI

/// The list edits a local set. Only opening the picker or saving touches the
/// FamilyActivitySelection, which also owns any category and website choices.
struct FirstFocusAppsView: View {
    private let mode: Mode
    @State private var pickerSelection: FamilyActivitySelection
    @State private var selected: Set<ApplicationToken>
    @State private var suggestions: [SuggestedApp<ApplicationToken>] = []
    @State private var showPicker = false
    @State private var warning: String?
    let authorized: Bool
    let close: () -> Void
    let save: (Mode) -> Bool
    let requestAccess: () -> Void

    init(mode: Mode, authorized: Bool, close: @escaping () -> Void,
         save: @escaping (Mode) -> Bool, requestAccess: @escaping () -> Void) {
        self.mode = mode
        _pickerSelection = State(initialValue: mode.selectedApps)
        _selected = State(initialValue: mode.selectedApps.applicationTokens)
        self.authorized = authorized
        self.close = close
        self.save = save
        self.requestAccess = requestAccess
    }

    var body: some View {
        FirstModeAppsPage(modeName: mode.name, suggestions: suggestions, selected: $selected,
                          categories: pickerSelection.categoryTokens.count,
                          sites: pickerSelection.webDomainTokens.count,
                          warning: $warning, back: close, choose: openPicker, save: saveMode,
                          icon: { SuggestedAppIcon(token: $0, scale: 1.15) })
            .modifier(SuggestedAppsLoader(suggestions: $suggestions))
            .familyActivityPicker(isPresented: $showPicker, selection: $pickerSelection)
            .onChange(of: pickerSelection) { _, selection in
                selected = selection.applicationTokens
                warning = nil
            }
    }

    private func openPicker() {
        guard authorized, AuthorizationCenter.shared.authorizationStatus.allowsBlocking else {
            requestAccess()
            return
        }
        pickerSelection.applicationTokens = selected
        showPicker = true
    }

    private func saveMode() {
        guard authorized, AuthorizationCenter.shared.authorizationStatus.allowsBlocking else {
            requestAccess()
            return
        }
        var draft = mode
        draft.selectedApps = pickerSelection
        draft.selectedApps.applicationTokens = selected
        guard draft.selectedApps.hasBlockingTargets else { return }
        if !save(draft) {
            warning = String(localized: "Your modes changed. Go back to check them.")
        }
    }
}

struct FirstModeAppsPage<Token: Hashable, Icon: View & Equatable>: View {
    var modeName = JNOnboarding.initialMode
    let suggestions: [SuggestedApp<Token>]
    @Binding var selected: Set<Token>
    let categories: Int
    let sites: Int
    @Binding var warning: String?
    let back: () -> Void
    let choose: () -> Void
    let save: () -> Void
    let icon: (Token) -> Icon

    private let iconSize: CGFloat = 32
    private var nameInset: CGFloat { iconSize + 12 }

    private var canSave: Bool {
        TargetSelectionRule.isValid(applicationCount: selected.count, categoryCount: categories, websiteCount: sites)
    }

    var body: some View {
        JNSetupPage(back: back) {
            JNHeading("Create your first mode", "Choose the apps to pause during \(modeName).")
                .padding(.bottom, 28)
            if suggestions.isEmpty {
                browse
                    .padding(.horizontal, 18)
                    .background(JNOnboarding.panel, in: RoundedRectangle(cornerRadius: 20))
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(suggestions) { app in
                        row(app)
                            .overlay(alignment: .bottom) {
                                if app.id != suggestions.last?.id {
                                    Divider().overlay(Color.white.opacity(0.06))
                                        .padding(.leading, nameInset)
                                }
                            }
                    }
                }
                .padding(.horizontal, 18)
                .background(JNOnboarding.panel, in: RoundedRectangle(cornerRadius: 24))
            }
        } footer: {
            if let warning {
                Text(warning).font(.subheadline).foregroundStyle(JNOnboarding.coral)
            }
            if !suggestions.isEmpty { browse.padding(.horizontal, 6) }
            Button("Save mode", action: save)
                .buttonStyle(JNPrimaryButton())
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.45)
        }
    }

    private func row(_ app: SuggestedApp<Token>) -> some View {
        let checked = selected.contains(app.id)
        return Button {
            app.toggle(in: &selected)
            if warning != nil { warning = nil }
        } label: {
            HStack(spacing: 16) {
                Text(verbatim: app.name)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(checked ? JNOnboarding.mint : Color.white.opacity(0.32))
                    .frame(width: 26)
                    .accessibilityHidden(true)
            }
            .padding(.leading, nameInset)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Keep the system icon outside the button's changing label. The full
        // row, including the space beneath the icon, remains a single target.
        .overlay(alignment: .leading) {
            icon(app.id).equatable()
                .frame(width: iconSize, height: iconSize)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityHint(checked ? "Remove from blocked apps" : "Add to blocked apps")
    }

    private var browse: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                Text(suggestions.isEmpty ? "Choose apps" : "Browse all apps")
                    .font(.body.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if canSave {
                    Text(verbatim: BlockedAppsCard.editorTitle(apps: selected.count, categories: categories, sites: sites))
                        .font(.subheadline)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(JNOnboarding.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(JNOnboarding.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(minHeight: suggestions.isEmpty ? 60 : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
