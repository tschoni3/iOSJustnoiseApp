import SwiftUI
import FamilyControls
import ManagedSettings

struct ModesView: View {
    @EnvironmentObject private var model: NFCViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var editingMode: Mode?
    @State private var isCreating = false
    @State private var pickerMode: Mode?
    @State private var repairedModeID: UUID?
    @State private var checkedInitialMode = false

    private let initialTargetModeID: UUID?

    init(initialTargetModeID: UUID? = nil) {
        self.initialTargetModeID = initialTargetModeID
    }

    private var canChoose: Bool {
        !model.scanningZap && !StrictMode.sessionRunning(in: JNShared.suite, local: model.isAppsBlocked)
    }

    var body: some View {
        NavigationStack {
            ModeChooser(modes: model.modes.map(ModeChoice.init),
                        selectedID: model.selectedMode?.id,
                        perform: perform, create: { if canChoose { isCreating = true } })
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                            .labelStyle(.iconOnly)
                            .tint(.white)
                    }
                }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isCreating) {
            CreateModeView(isPresented: $isCreating).environmentObject(model)
        }
        .sheet(item: $editingMode) { mode in
            EditModeView(mode: mode).environmentObject(model)
        }
        .sheet(item: $pickerMode, onDismiss: pickerClosed) { original in
            FamilyActivityPickerView(mode: original) { draft in
                guard canChoose, draft.selectedApps.hasBlockingTargets,
                      var current = model.modes.first(where: { $0.id == original.id }) else { return }
                current.selectedApps = draft.selectedApps
                model.updateMode(current)
                if !original.selectedApps.hasBlockingTargets { repairedModeID = original.id }
            }
        }
        .onChange(of: model.strictModeLocked, initial: true) { _, locked in
            if locked { dismiss() }
        }
        .onAppear {
            guard !checkedInitialMode else { return }
            checkedInitialMode = true
            guard let id = initialTargetModeID, model.selectedMode?.id == id,
                  let mode = model.modes.first(where: { $0.id == id }),
                  !mode.selectedApps.hasBlockingTargets else { return }
            perform(.pickApps(id))
        }
    }

    private func perform(_ action: ModeChoice.Action) {
        guard canChoose, let mode = model.modes.first(where: { $0.id == action.id }) else { return }
        switch action {
        case .edit:
            editingMode = mode
        case .select where mode.selectedApps.hasBlockingTargets:
            model.selectMode(mode)
            dismiss()
        case .select, .pickApps:
            pickerMode = mode
        }
    }

    private func pickerClosed() {
        defer { repairedModeID = nil }
        // Only a successful repair of an empty row completes a selection. Closing
        // the picker or editing an existing selection never switches modes.
        guard let repairedModeID,
              let updated = model.modes.first(where: { $0.id == repairedModeID }),
              updated.selectedApps.hasBlockingTargets, canChoose else { return }
        if model.selectedMode?.id != updated.id { model.selectMode(updated) }
        dismiss()
    }
}

/// A configured row only needs its identity, display name and readiness.
struct ModeChoice: Identifiable {
    let id: UUID
    let name: String
    let isReady: Bool

    enum Action: Equatable {
        case select(UUID), pickApps(UUID), edit(UUID)

        var id: UUID {
            switch self {
            case .select(let id), .pickApps(let id), .edit(let id): return id
            }
        }
    }

    var primaryAction: Action { isReady ? .select(id) : .pickApps(id) }
    var setupPrompt: String? { isReady ? nil : "Choose apps to block" }
}

extension ModeChoice {
    init(_ mode: Mode) {
        self.init(id: mode.id, name: mode.name, isReady: mode.selectedApps.hasBlockingTargets)
    }
}

struct ModeChooser: View {
    let modes: [ModeChoice]
    let selectedID: UUID?
    let perform: (ModeChoice.Action) -> Void
    let create: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if modes.isEmpty {
                ContentUnavailableView("What do you want to make space for?",
                                       systemImage: "slider.horizontal.3",
                                       description: Text("Choose a name and the apps you want to block."))
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(Array(modes.enumerated()), id: \.element.id) { index, mode in
                                ModeChoiceRow(mode: mode, index: index, selected: selectedID == mode.id,
                                              perform: perform)
                                    .id(mode.id)
                            }
                        }
                        .padding(8)
                        .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 28))
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .sensoryFeedback(.selection, trigger: selectedID)
                    .onChange(of: selectedID, initial: true) { _, id in
                        if let id { reader.scrollTo(id) }
                    }
                }
                .padding(.horizontal, 12)
            }
            Button(action: create) {
                Label(modes.isEmpty ? "Create your first mode" : "New mode", systemImage: "plus")
            }
            .buttonStyle(JNPrimaryButton())
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.043).ignoresSafeArea())
        .navigationTitle("Choose a mode")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ModeChoiceRow: View {
    let mode: ModeChoice
    let index: Int
    let selected: Bool
    let perform: (ModeChoice.Action) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 4) {
            Button { perform(mode.primaryAction) } label: {
                HStack(spacing: 12) {
                    if !typeSize.isAccessibilitySize {
                        ModeLightSwatch(index: index)
                            .overlay {
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.white)
                                        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                                }
                            }
                            .accessibilityHidden(true)
                    } else if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.headline)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mode.name)
                            .font(.headline)
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                        if let prompt = mode.setupPrompt {
                            Text(prompt).font(.subheadline)
                                .foregroundStyle(Color(white: 0.95))
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(mode.isReady ? "Select this mode and return to Home" : "Choose apps to block")
            .accessibilityIdentifier("mode.choose.\(mode.id)")

            Button { perform(.edit(mode.id)) } label: {
                ModeEditPencil()
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Edit \(mode.name)")
            .accessibilityIdentifier("mode.edit.\(mode.id)")
        }
        .buttonStyle(.plain)
        .padding(8)
        .background(selected ? Color(white: 0.165) : .clear, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct ModeEditPencil: View {
    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 9.40, y: 22.65))
            p.addLine(to: CGPoint(x: 10.36, y: 18.94))
            p.addQuadCurve(to: CGPoint(x: 10.80, y: 18.17), control: CGPoint(x: 10.45, y: 18.55))
            p.addLine(to: CGPoint(x: 18.42, y: 10.53))
            p.addCurve(to: CGPoint(x: 21.63, y: 10.51), control1: CGPoint(x: 19.43, y: 9.50), control2: CGPoint(x: 20.60, y: 9.48))
            p.addCurve(to: CGPoint(x: 21.84, y: 13.93), control1: CGPoint(x: 22.88, y: 11.76), control2: CGPoint(x: 22.95, y: 12.82))
            p.addLine(to: CGPoint(x: 14.19, y: 21.58))
            p.addQuadCurve(to: CGPoint(x: 13.23, y: 22.05), control: CGPoint(x: 13.87, y: 21.90))
            p.closeSubpath()
            p.move(to: CGPoint(x: 17.30, y: 11.75))
            p.addLine(to: CGPoint(x: 20.64, y: 15.10))
        }
        .stroke(.white, style: StrokeStyle(lineWidth: 1.52, lineCap: .round, lineJoin: .round))
        .frame(width: 32, height: 32)
    }
}

struct BlockedAppsCard: View {
    let selection: FamilyActivitySelection
    var embeddedInRow = false

    nonisolated static func editorTitle(apps: Int, categories: Int, sites: Int) -> String {
        var parts = [String]()
        if apps > 0 { parts.append(apps == 1 ? "1 app" : "\(apps) apps") }
        if categories > 0 { parts.append(categories == 1 ? "1 category" : "\(categories) categories") }
        if sites > 0 { parts.append(sites == 1 ? "1 site" : "\(sites) sites") }
        return parts.isEmpty ? "Choose apps to block" : parts.joined(separator: " · ")
    }

    private var title: String {
        guard embeddedInRow else { return "Blocked Apps" }
        return Self.editorTitle(apps: selection.applicationTokens.count,
                                categories: selection.categoryTokens.count,
                                sites: selection.webDomainTokens.count)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.subheadline)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 16)

            selectedItems
        }
        .padding(.vertical, 16)
        .background { if !embeddedInRow { shape.fill(.ultraThinMaterial) } }
        .overlay { if !embeddedInRow { shape.strokeBorder(.primary.opacity(0.08)) } }
    }

    private var selectedItems: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(Array(selection.applicationTokens), id: \.self) { token in
                    lockedIcon(Label(token))
                }
                ForEach(Array(selection.categoryTokens), id: \.self) { token in
                    lockedIcon(Label(token))
                }
                ForEach(Array(selection.webDomainTokens), id: \.self) { token in
                    lockedWebsite(Label(token))
                }
                if selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty && selection.webDomainTokens.isEmpty {
                    Text("Nothing blocked yet")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
        }
        .frame(height: 40)
    }

    private func lockedIcon(_ label: some View) -> some View {
        label
            .labelStyle(.iconOnly)
            .scaleEffect(1.4)
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.black.opacity(0.55))
                    .overlay {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.white)
                            .accessibilityHidden(true)
                    }
            }
    }

    private func lockedWebsite(_ label: some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .accessibilityHidden(true)
            label.labelStyle(.titleOnly)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(.primary.opacity(0.08), in: Capsule())
    }
}

#Preview("Choose a mode") {
    let modes = [
        ModeChoice(id: UUID(), name: "Focus", isReady: true),
        ModeChoice(id: UUID(), name: "Sleep", isReady: true),
        ModeChoice(id: UUID(), name: "Study", isReady: true)
    ]
    NavigationStack {
        ModeChooser(modes: modes, selectedID: modes[1].id, perform: { _ in }, create: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("First mode") {
    ModesView().environmentObject(NFCViewModel())
}

extension FamilyControls.AuthorizationStatus {
    var allowsBlocking: Bool {
        if #available(iOS 26.4, *), self == .approvedWithDataAccess { return true }
        return self == .approved
    }
}

struct SuggestedApp<Token: Hashable>: Identifiable {
    let id: Token
    let name: String

    func toggle(in selected: inout Set<Token>) {
        if !selected.insert(id).inserted { selected.remove(id) }
    }
}

struct SuggestedAppsLoader: ViewModifier {
    @ObservedObject private var authorization = AuthorizationCenter.shared
    @Environment(\.scenePhase) private var phase
    @Binding var suggestions: [SuggestedApp<ApplicationToken>]

    private static let recommended: [(String, String)] = [
        ("com.facebook.facebook", "Facebook"), ("com.burbn.instagram", "Instagram"),
        ("com.reddit.reddit", "Reddit"), ("com.google.ios.youtube", "YouTube"),
        ("com.amazon.amazon", "Amazon"), ("com.zhiliaoapp.musically", "TikTok"),
        ("com.twitter.twitter", "X"), ("com.toyopagroup.picaboo", "Snapchat"),
        ("com.netflix.netflix", "Netflix"), ("pinterest", "Pinterest"),
        ("net.whatsapp.whatsapp", "WhatsApp"), ("com.burbn.barcelona", "Threads"),
        ("com.cardify.tinder", "Tinder"), ("co.hinge.mobile.ios", "Hinge"),
        ("com.moxco.bumble", "Bumble")
    ]

    private var canReadApps: Bool {
        guard #available(iOS 26.4, *) else { return false }
        return phase == .active && authorization.authorizationStatus == .approvedWithDataAccess
    }

    // A Form can skip the lifecycle of a Section with no rows. Load on the form itself.
    func body(content: Content) -> some View {
        content.task(id: canReadApps) {
            suggestions = []
            guard #available(iOS 26.4, *), phase == .active else { return }
            #if DEBUG
            print("JNModeCheck authorization=\(authorization.authorizationStatus)")
            #endif
            guard canReadApps else { return }
            do {
                let apps = try await FamilyActivityData.shared.installedApplications
                guard !Task.isCancelled, canReadApps else { return }
                // Resolve names once. Keep only the approved matches in view state.
                var byID: [String: ManagedSettings.Application] = [:]
                for app in apps {
                    if let id = app.bundleIdentifier?.lowercased(), app.token != nil {
                        byID[id] = app
                    }
                }
                var seen = Set<ApplicationToken>()
                suggestions = Self.recommended.compactMap { id, fallback in
                    guard let app = byID[id], let token = app.token, seen.insert(token).inserted else { return nil }
                    let name = app.localizedDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return SuggestedApp(id: token, name: name.isEmpty ? fallback : name)
                }
                #if DEBUG
                print("JNModeCheck matches=\(suggestions.count)")
                #endif
            } catch {
                #if DEBUG
                print("JNModeCheck error=\((error as NSError).domain) \((error as NSError).code)")
                #endif
            }
        }
    }
}

/// The system supplies the app icon. Keep it separate from selection changes.
struct SuggestedAppIcon: View, Equatable {
    let token: ApplicationToken
    var scale: CGFloat = 1.8
    var body: some View {
        Label(token).labelStyle(.iconOnly).scaleEffect(scale)
    }
}

struct SuggestedAppsSection: View {
    @Binding var selection: FamilyActivitySelection
    let suggestions: [SuggestedApp<ApplicationToken>]

    var body: some View {
        let selected = selection.applicationTokens
        Section {
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Suggested").font(.headline)
                    GeometryReader { proxy in
                        let size: CGFloat = 52
                        // Reserve half an icon at the trailing edge when more apps follow.
                        let available = proxy.size.width - size / 2
                        let count = max(1, (available / (size + 8)).rounded(.down))
                        let gap = max(8, available / count - size)
                        let spacing = suggestions.count > Int(count) ? gap : min(18, gap)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: spacing) {
                                ForEach(suggestions) { app in
                                    let isSelected = selected.contains(app.id)
                                    Button {
                                        app.toggle(in: &selection.applicationTokens)
                                    } label: {
                                        SuggestedAppIcon(token: app.id).equatable()
                                            .frame(width: size, height: size)
                                            .background(.secondary.opacity(0.15))
                                            .overlay {
                                                Color.black.opacity(0.48)
                                                Image(systemName: isSelected ? "checkmark" : "plus")
                                                    .font(.system(size: 21, weight: .bold))
                                                    .foregroundStyle(isSelected ? JNOnboarding.mint : Color.white)
                                                    .accessibilityHidden(true)
                                            }
                                            .clipShape(RoundedRectangle(cornerRadius: 13))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                                    .accessibilityHint(isSelected ? "Remove from blocked apps" : "Add to blocked apps")
                                }
                            }
                        }
                    }
                    .frame(height: 52)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 0))
            }
        }
    }
}
