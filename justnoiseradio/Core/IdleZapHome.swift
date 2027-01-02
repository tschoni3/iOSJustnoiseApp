import SwiftUI

/// The idle surface reads the current selection. ContentView owns all session and sheet actions.
struct IdleZapHome: View {
    struct Selection: Identifiable {
        let id: UUID
        let name: String
        let hasTargets: Bool
    }

    let authorized: Bool
    let modes: [Selection]
    let selectedID: UUID?
    let selectMode: (UUID) -> Void
    let chooseMode: () -> Void
    let createMode: () -> Void
    let scan: () -> Void
    let startWithoutScan: () -> Void
    let selectApps: (UUID) -> Void
    var allowsTilt = true
    @State var motion = MeetZapMotion()

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.isEnabled) private var enabled
    @Environment(\.layoutDirection) private var direction
    @GestureState private var dragPosition: CGFloat?
    @State private var haptics = ZapHaptics()
    @Environment(\.scenePhase) private var scenePhase
    @State private var pressing = false
    @State private var panelWidth: CGFloat = 375
    private var selectedIndex: Int? { modes.firstIndex { $0.id == selectedID } }
    private var selection: Selection? { selectedIndex.map { modes[$0] } }
    private var position: CGFloat {
        let settled = CGFloat(selectedIndex ?? 0)
        return reduceMotion ? settled : dragPosition ?? settled
    }
    private var slide: Animation? {
        guard !reduceMotion else { return nil }
        return dragPosition == nil
            ? .spring(response: 0.34, dampingFraction: 0.88, blendDuration: 0.08)
            : HomeModeSwipe.tracking
    }

    private enum TiltState: Equatable {
        case paused, following(UUID?)
    }

    private var tiltState: TiltState {
        guard allowsTilt, enabled, scenePhase == .active, !reduceMotion, !voiceOver,
              dragPosition == nil else { return .paused }
        return .following(selectedID)
    }

    enum StartAction: Equatable {
        case requestAccess, createMode, chooseMode, selectApps(UUID), scan
    }

    var startAction: StartAction {
        guard authorized else { return .requestAccess }
        guard let selection else { return modes.isEmpty ? .createMode : .chooseMode }
        return selection.hasTargets ? .scan : .selectApps(selection.id)
    }

    private var actionTitle: LocalizedStringKey {
        switch startAction {
        case .requestAccess: "Give access"
        case .createMode: "Create a mode"
        case .chooseMode: "Choose a mode"
        case .selectApps: "Choose apps to block"
        case .scan: "Start with Zap"
        }
    }

    // Both surfaces share a single entry point, including VoiceOver and the manual shortcut.
    func performStart(manual: Bool = false) {
        switch startAction {
        case .requestAccess:
            if manual && selection?.hasTargets == true { startWithoutScan() }
            else { scan() }
        case .createMode: createMode()
        case .chooseMode: chooseMode()
        case .selectApps(let id): selectApps(id)
        case .scan: manual ? startWithoutScan() : scan()
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            ViewThatFits(in: .vertical) {
                panelContents
                ScrollView { panelContents }
            }
            .mainTabPanel(softEdge: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { panelWidth = $0 }
            .simultaneousGesture(swipe, isEnabled: authorized && selectedIndex != nil && modes.count > 1)
            .onChange(of: dragPosition) { old, new in
                guard let new, scenePhase == .active else { haptics.stop(); return }
                let delta = new - (old ?? CGFloat(selectedIndex ?? 0))
                haptics.move(turns: delta)
            }
            .task { haptics.prepare() }
            .onChange(of: scenePhase) { if scenePhase != .active { haptics.stop() } }
            .onDisappear { haptics.stop() }
            .sensoryFeedback(.selection, trigger: selectedID)

            Button { performStart() } label: {
                Text(actionTitle)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            .buttonStyle(JNPrimaryButton())
            .padding(.horizontal, 12)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.043).ignoresSafeArea())
        .task(id: tiltState) {
            // One sensor for both panel layouts. Recalibrate after the carousel
            // settles so a swipe never becomes part of the next resting pose.
            withAnimation(reduceMotion || voiceOver ? nil : .easeOut(duration: 0.16)) {
                motion.tilt = .zero
            }
            guard tiltState != .paused else { return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            await motion.followPhone()
        }
    }

    private var panelContents: some View {
        VStack(spacing: typeSize.isAccessibilitySize ? 10 : 18) {
            heading.fixedSize(horizontal: false, vertical: true)
            GeometryReader { space in
                let diameter = min(220, space.size.width * 0.88, space.size.height * 0.97)
                zap(diameter: diameter)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minHeight: 120, idealHeight: 120)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.top, typeSize.isAccessibilitySize ? 18 : 28)
        .padding(.bottom, typeSize.isAccessibilitySize ? 16 : 24)
        .frame(maxWidth: .infinity)
    }

    private func pick(_ index: Int) {
        guard authorized, modes.indices.contains(index) else { return }
        if index == selectedIndex { chooseMode() }
        else { selectMode(modes[index].id) }
    }

    private func offset(for translation: CGSize, tracking: Bool = false) -> CGFloat? {
        HomeModeSwipe.offset(translation, width: panelWidth, tracking: tracking)
            .map { direction == .rightToLeft ? -$0 : $0 }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($dragPosition) { value, state, _ in
                guard let start = selectedIndex,
                      let delta = offset(for: value.translation, tracking: state != nil) else { return }
                state = HomeModeSwipe.preview(from: start, by: delta, count: modes.count)
            }
            .onEnded { value in
                guard let start = selectedIndex, let delta = offset(for: value.translation) else { return }
                let destination = HomeModeSwipe.destination(
                    from: start, by: delta, projected: offset(for: value.predictedEndTranslation) ?? delta,
                    count: modes.count
                )
                if destination != start { pick(destination) }
            }
    }

    @ViewBuilder private var heading: some View {
        if authorized {
            VStack(spacing: typeSize.isAccessibilitySize ? 6 : 12) {
                if selection != nil && !typeSize.isAccessibilitySize {
                    HomeModeCarousel(modes: modes, position: position, pick: pick, create: createMode)
                        .padding(.horizontal, -20)
                        .animation(slide, value: position)
                } else {
                    Button(action: chooseMode) {
                        HStack(spacing: 8) {
                            Text(selection?.name ?? "No mode selected").font(.title.bold())
                            Image(systemName: "chevron.down").font(.subheadline.bold()).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                    }
                }
                if selection == nil {
                    Button("Choose which apps and sites to block", action: chooseMode)
                        .font(.subheadline)
                        .foregroundStyle(Color(white: 0.76))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Select a mode")
            .accessibilityValue(Text(selection?.name ?? "No mode selected"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { chooseMode() }
            .accessibilityAction(named: "New mode") { createMode() }
            .accessibilityAdjustableAction { adjustment in
                guard let index = selectedIndex else { return }
                switch adjustment {
                case .increment: pick(index + 1)
                case .decrement: pick(index - 1)
                @unknown default: break
                }
            }
            .coachMarkTarget(id: "mode")
        } else {
            VStack(spacing: 8) {
                Text("Protection is off").font(.title.bold())
                Text("Give JustNoise Screen Time access to block distractions.")
                    .font(.subheadline)
                    .foregroundStyle(Color(white: 0.76))
            }
        }
    }

    private func zap(diameter: CGFloat) -> some View {
        HomeZapArt(position: position, count: modes.count, diameter: diameter,
                   illuminated: startAction == .scan, reduceMotion: reduceMotion, tilt: motion.tilt,
                   softHalo: true)
            .animation(slide, value: position)
            .scaleEffect(pressing && !reduceMotion ? 0.965 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: pressing)
            .contentShape(Circle())
            .onTapGesture { performStart() }
            .onLongPressGesture(minimumDuration: 0.5, maximumDistance: 9,
                                pressing: { pressing = $0 }) { performStart(manual: true) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(actionTitle))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { performStart() }
            .accessibilityActions {
                if selection?.hasTargets == true {
                    Button("Start without scanning") { performStart(manual: true) }
                }
            }
            .coachMarkTarget(id: "scan")
    }

}

#Preview("Idle Home") {
    @Previewable @State var modes = ["Work", "Sleep", "Family"].map {
        IdleZapHome.Selection(id: UUID(), name: $0, hasTargets: true)
    }
    @Previewable @State var selected: UUID?
    MainTabs(selection: .constant(.home), settings: {}) {
        IdleZapHome(authorized: true, modes: modes, selectedID: selected ?? modes.first?.id,
                    selectMode: { selected = $0 }, chooseMode: {}, createMode: {}, scan: {},
                    startWithoutScan: {}, selectApps: { _ in })
    } schedule: { Color.clear } timeline: { Color.clear }
}
