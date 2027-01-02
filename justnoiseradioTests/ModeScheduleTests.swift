import SwiftUI
import XCTest
@testable import justnoiseradio

final class ModeScheduleTests: XCTestCase {
    // Keep scheduled starts, Screen Time and the app group's monitor out of these tests.
    private final class ListModel: NFCViewModel {
        private var items: [Schedule] = []
        override var schedules: [Schedule] {
            get { items }
            set { items = newValue }
        }
        override func deleteSchedules(byIDs ids: [UUID], stop: (UUID) -> Void) {
            items.removeAll { ids.contains($0.id) }
        }
    }

    private let owner = UUID()
    private let work = Mode(name: "Work")
    private let sleep = Mode(name: "Sleep")
    private var reference: SavedModeReference { .init(owner: owner, modeID: sleep.id) }

    @MainActor
    private func sample() throws -> (ListModel, UserDefaults) {
        let suite = "ModeSchedules.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let model = ListModel(
            installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
            liveActivityClient: .live,
            scheduleStore: ScheduleStore(sharedDefaults: defaults, legacyDefaults: defaults)
        )
        model.selectHistoryOwner(owner)
        model.modes = [work, Mode(name: "Study"), sleep]
        model.selectedMode = work
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(22.5 * 3600)
        model.schedules = [
            Schedule(name: "Work", modeId: work.id, date: start),
            Schedule(name: "Wind down", modeId: sleep.id, date: start, repeatWeekdays: [2,3,4,5,6]),
            Schedule(name: "Reading", modeId: work.id, date: start, repeatWeekdays: [4]),
            Schedule(name: "Weekend", modeId: sleep.id, date: start.addingTimeInterval(3600),
                     repeatWeekdays: [7,1], isEnabled: false)
        ]
        return (model, defaults)
    }

    @MainActor
    func testInterleavedLinksResolveByIDAndIncludeDisabledSchedules() throws {
        let (model, defaults) = try sample()
        let all = model.schedules
        let rows = ScheduleRows(model: model, linkedMode: reference, defaults: defaults)
        XCTAssertEqual(rows.entries, [all[1], all[3]])
        XCTAssertEqual(ScheduleRows(model: model, linkedMode: nil).entries, all)
        XCTAssertNil(rows.index(of: all[0].id, in: model))
        model.schedules.swapAt(0, 3)
        let index = try XCTUnwrap(rows.index(of: all[1].id, in: model))
        model.schedules[index].isEnabled = false
        XCTAssertTrue(model.schedules[3].isEnabled)
        rows.delete(at: IndexSet([0, 50]), in: model)
        XCTAssertEqual(model.schedules, [all[3], all[2], all[0]])
        XCTAssertEqual(NFCViewModel.deletionBlock(for: sleep.id, activeID: nil, schedules: model.schedules), .scheduled)
        rows.delete(at: IndexSet(integer: 1), in: model)
        XCTAssertEqual(model.schedules, [all[2], all[0]])
        XCTAssertTrue(reference.linked(model.schedules).isEmpty)
        XCTAssertEqual(model.selectedMode?.id, work.id)
    }

    @MainActor
    func testStaleRowsCannotChangeAnotherModeOrAccount() throws {
        let (model, defaults) = try sample()
        let rows = ScheduleRows(model: model, linkedMode: reference, defaults: defaults)
        model.schedules[1].modeId = work.id
        XCTAssertNil(rows.index(of: rows.entries[0].id, in: model))
        rows.delete(at: IndexSet(integer: 0), in: model)
        XCTAssertEqual(model.schedules.count, 4)
        model.isAppsBlocked = true
        XCTAssertFalse(rows.canChange(in: model))
        model.isAppsBlocked = false
        defaults.set(true, forKey: SharedKeys.accountDeletionQuiescenceKey)
        XCTAssertFalse(rows.canChange(in: model))
        defaults.removeObject(forKey: SharedKeys.accountDeletionQuiescenceKey)
        XCTAssertTrue(rows.canChange(in: model))
        model.modes[2].name = "Rest"
        XCTAssertEqual(reference.resolve(in: model)?.name, "Rest")
        model.selectHistoryOwner(UUID())
        model.modes = [sleep]
        XCTAssertNil(reference.resolve(in: model))
        rows.delete(at: IndexSet(integer: 1), in: model)
        XCTAssertEqual(model.schedules.count, 4)
    }

    @MainActor
    func testUnreadableStorePreventsLinkedMutationAndModeDeletion() throws {
        let (model, defaults) = try sample()
        let rows = ScheduleRows(model: model, linkedMode: reference, defaults: defaults)
        let key = FocusWorkspace(owner: owner).key(SharedKeys.allSchedulesKey)
        let damaged = Data("[{}]".utf8)
        defaults.set(damaged, forKey: key)
        model.loadSchedules()
        XCTAssertTrue(model.scheduleStorageUnavailable)
        XCTAssertFalse(rows.canChange(in: model))
        rows.delete(at: IndexSet([0, 1]), in: model)
        XCTAssertEqual(model.schedules.count, 4)
        XCTAssertThrowsError(try model.deleteMode(id: model.modes[1].id))
        XCTAssertEqual(defaults.data(forKey: key), damaged)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testScreens() async throws {
        let (model, _) = try sample()
        model.modes = [work, sleep]
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func render(_ name: String, _ screen: some View) async throws {
            let window = UIWindow(windowScene: scene)
            let root = screen.environmentObject(model as NFCViewModel).preferredColorScheme(.dark)
            let controller = UIHostingController(rootView: root)
            window.rootViewController = controller
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            window.isHidden = false
            defer { window.isHidden = true; window.rootViewController = nil }
            controller.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(500))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
            }
            let attachment = XCTAttachment(image: image, quality: .original)
            attachment.name = "mode-schedule-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        try await render("linked", EditModeView(mode: sleep))
        try await render("list", NavigationStack(path: .constant([sleep.id])) {
            Color.black.navigationTitle("Edit mode").navigationDestination(for: UUID.self) { id in
                ScheduleListContent(schedules: self.reference.linked(model.schedules), modes: model.modes,
                                    authorized: true, next: nil, edit: { _ in }, setEnabled: { _, _ in },
                                    delete: { _ in }, add: {}, linkedModeID: id)
                    .navigationTitle("Schedules")
            }
        }.tint(.white))
        model.schedules = []
        try await render("none", EditModeView(mode: sleep))
        try await render("large", EditModeView(mode: sleep).dynamicTypeSize(.accessibility2))
        XCTAssertEqual(model.selectedMode?.id, work.id)
    }
    #endif
}
