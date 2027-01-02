import SwiftUI
import XCTest
@testable import justnoiseradio

final class ModeChooserTests: XCTestCase {
    func testFastSuggestionTogglesKeepOtherAppSelections() {
        var selected: Set = ["picked in system picker"]
        for token in ["A", "B", "A", "C", "B", "B"] {
            SuggestedApp(id: token, name: token).toggle(in: &selected)
        }
        XCTAssertEqual(selected, ["picked in system picker", "C", "B"])
    }

    func testReadyRowsSelectByIDIncludingCategoryAndWebsiteOnly() {
        for (apps, categories, sites) in [(1, 0, 0), (0, 2, 0), (0, 0, 1), (2, 1, 3)] {
            let ready = TargetSelectionRule.isValid(applicationCount: apps, categoryCount: categories, websiteCount: sites)
            let row = ModeChoice(id: UUID(), name: "Study", isReady: ready)
            XCTAssertNil(row.setupPrompt)
            XCTAssertEqual(row.primaryAction, .select(row.id))
            XCTAssertNotEqual(row.primaryAction, .edit(row.id))
        }
    }

    func testEditorDescribesTheSelectionAndOmitsZeroCounts() {
        XCTAssertEqual(BlockedAppsCard.editorTitle(apps: 1, categories: 0, sites: 0), "1 app")
        XCTAssertEqual(BlockedAppsCard.editorTitle(apps: 0, categories: 2, sites: 0), "2 categories")
        XCTAssertEqual(BlockedAppsCard.editorTitle(apps: 0, categories: 0, sites: 1), "1 site")
        XCTAssertEqual(BlockedAppsCard.editorTitle(apps: 2, categories: 1, sites: 3), "2 apps · 1 category · 3 sites")
        XCTAssertEqual(BlockedAppsCard.editorTitle(apps: 0, categories: 0, sites: 0), "Choose apps to block")
    }

    func testEmptyModeOpensPickerForThatMode() {
        let empty = Mode(name: "Morning")
        let row = ModeChoice(empty)
        XCTAssertEqual(row.primaryAction, .pickApps(empty.id))
        XCTAssertEqual(row.setupPrompt, "Choose apps to block")
    }

    private final class ChooserModel: NFCViewModel {
        private var samples = [Mode(name: "Work"), Mode(name: "Study")]
        var current: Mode?
        var writes = 0

        override var modes: [Mode] {
            get { samples }
            set { samples = newValue }
        }

        override var selectedMode: Mode? {
            get { current }
            set { current = newValue; writes += 1 }
        }

        override func updateMode(_ mode: Mode) {
            writes += 1
        }
    }

    #if targetEnvironment(simulator)
    private struct RepairFromHome: View {
        let id: UUID
        @State private var visible = false

        var body: some View {
            Color.black.onAppear { visible = true }
                .sheet(isPresented: $visible) {
                    ModesView(initialTargetModeID: id).modeChooserSheet(count: 2)
                }
        }
    }

    @MainActor
    func testDirectPickerPresentsAndCancelDoesNotWrite() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let model = ChooserModel()
        let empty = try XCTUnwrap(model.modes.last)
        model.current = empty
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: RepairFromHome(id: empty.id).environmentObject(model as NFCViewModel))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        for _ in 0..<100 where controller.presentedViewController?.presentedViewController == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let chooser = try XCTUnwrap(controller.presentedViewController)
        let picker = try XCTUnwrap(chooser.presentedViewController)
        if let transition = picker.transitionCoordinator {
            try await Task.sleep(for: .seconds(transition.transitionDuration + 0.1))
        }
        await withCheckedContinuation { done in
            picker.dismiss(animated: false) { done.resume() }
        }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(chooser.presentedViewController)
        XCTAssertEqual(model.current?.id, empty.id)
        XCTAssertEqual(model.writes, 0)
    }
    #endif

    @MainActor
    func testDismissalPreservesSelectionChangedWhileChooserWasOpen() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let model = ChooserModel()
        model.current = model.modes.first
        var appeared = false
        var disappeared = false
        let chooser = ModesView().environmentObject(model as NFCViewModel)
            .onAppear { appeared = true }
            .onDisappear { disappeared = true }
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: AnyView(chooser))
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        for _ in 0..<50 where !appeared { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(appeared)

        // A scheduled start can replace the selected mode and close the sheet together.
        model.current = model.modes.last
        controller.rootView = AnyView(Color.clear)
        for _ in 0..<50 where !disappeared { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(disappeared)
        XCTAssertEqual(model.selectedMode?.id, model.modes.last?.id)
        XCTAssertEqual(model.writes, 0)
    }
}
