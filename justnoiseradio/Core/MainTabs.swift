import SwiftUI

enum MainTab: String, CaseIterable {
    case home = "Home"
    case schedule = "Schedule"
    case timeline = "Timeline"
}

/// Each tab keeps its own navigation and scroll state until a Zap starts.
struct MainTabs<Home: View, SchedulePage: View, TimelinePage: View>: View {
    @Binding var selection: MainTab
    let settings: () -> Void
    @ViewBuilder let home: () -> Home
    @ViewBuilder let schedule: () -> SchedulePage
    @ViewBuilder let timeline: () -> TimelinePage

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selection) {
                page(.home, content: home)
                page(.schedule, content: schedule)
                page(.timeline, content: timeline)
            }
            MainTabBar(selection: $selection)
        }
        .background(Color(white: 0.043).ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func page(_ tab: MainTab, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack {
            content()
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) { JustNoiseWordmark.toolbar }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape", action: settings)
                            .labelStyle(.iconOnly)
                            .imageScale(.large)
                            .tint(.white)
                    }
                }
        }
        .toolbar(.hidden, for: .tabBar)
        .tag(tab)
    }
}

private struct MainTabBar: View {
    @Binding var selection: MainTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                let selected = selection == tab
                Button {
                    if !selected { selection = tab }
                } label: {
                    VStack(spacing: 5) {
                        Text(tab.rawValue)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(selected ? .white : Color(white: 0.69))
                        ZStack {
                            if selected {
                                Circle().fill(.white)
                                    .matchedGeometryEffect(id: "selection", in: indicator)
                            }
                        }
                        .frame(width: 4, height: 4)
                        .accessibilityHidden(true)
                    }
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab.\(tab.rawValue)")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .coachMarkTarget(id: tab.rawValue.lowercased())
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: selection)
        .sensoryFeedback(.selection, trigger: selection)
        .padding(.horizontal, typeSize.isAccessibilitySize ? 8 : 24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Main navigation")
    }
}

/// Idle Home uses a wider, quieter edge so the mode light stays in focus.
extension View {
    func mainTabPanel(softEdge: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 44, style: .continuous)
        let wash = softEdge
            ? ShadowStyle.inner(color: .white.opacity(0.055), radius: 36, y: -1)
            : ShadowStyle.inner(color: .white.opacity(0.10), radius: 25, y: -6)
        let rim = softEdge
            ? ShadowStyle.inner(color: .white.opacity(0.035), radius: 6)
            : ShadowStyle.inner(color: .white.opacity(0.20), radius: 1.5)
        return background {
            shape.fill(Color(white: 0.082).shadow(wash).shadow(rim))
        }
        .clipShape(shape)
        .contentShape(shape)
    }
}
