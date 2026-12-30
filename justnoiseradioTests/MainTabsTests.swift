import SwiftUI
import XCTest
@testable import justnoiseradio

final class MainTabsTests: XCTestCase {
    @Observable final class Selection {
        var tab: MainTab = .home
    }

    /// The app uses the same binding for the visible bar and the native tab container.
    /// Guard against three labels above a single unchanged page or recreated tab contents.
    @MainActor
    func testSwitchTabsAndReturnToSamePage() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        @Bindable var selection = Selection()
        var visits: [(MainTab, UUID)] = []
        func visit(_ tab: MainTab, _ instance: UUID) { visits.append((tab, instance)) }
        let root = MainTabs(selection: $selection.tab, settings: {}) {
            Probe(tab: .home, visit: visit)
        } schedule: {
            Probe(tab: .schedule, visit: visit)
        } timeline: {
            Probe(tab: .timeline, visit: visit)
        }
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: root)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        var original: [MainTab: UUID] = [:]
        for tab in [MainTab.home, .schedule, .timeline, .home, .timeline, .schedule] {
            selection.tab = tab
            for _ in 0..<50 where visits.last?.0 != tab {
                try await Task.sleep(for: .milliseconds(40))
            }
            let visit = try XCTUnwrap(visits.last)
            XCTAssertEqual(visit.0, tab)
            if let first = original[tab] {
                XCTAssertEqual(visit.1, first)
            } else {
                original[tab] = visit.1
            }
        }
        XCTAssertEqual(original.count, 3)
    }

    private struct Probe: View {
        let tab: MainTab
        let visit: (MainTab, UUID) -> Void
        @State private var instance = UUID()

        var body: some View {
            Text(tab.rawValue).onAppear { visit(tab, instance) }
        }
    }
}
