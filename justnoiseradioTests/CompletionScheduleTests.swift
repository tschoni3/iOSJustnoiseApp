import SwiftUI
import XCTest
@testable import justnoiseradio

final class CompletionScheduleTests: XCTestCase {
    // Simulate a saved selection without Screen Time tokens. Writes still go through ScheduleStore.
    private final class Model: NFCViewModel {
        var ready: Set<UUID> = []
        override func schedulableMode(id: UUID) -> Mode? {
            ready.contains(id) ? modes.first { $0.id == id } : nil
        }

        // Skip Device Activity rebalancing in this isolated store.
        override var schedules: [Schedule] {
            get { super.schedules }
            set {
                let previous = isAppsBlocked
                isAppsBlocked = true
                super.schedules = newValue
                isAppsBlocked = previous
            }
        }

        @MainActor override func endLiveActivity(completedSession: Session? = nil) {}
    }

    private let owner = UUID()
    private let work = Mode(name: "Work")
    private let sleep = Mode(name: "Sleep")
    private let duration: TimeInterval = 7 * 3600 + 48 * 60

    @MainActor private func sample() throws -> (Model, UserDefaults) {
        let suite = "CompletionScheduleTests." + UUID().uuidString
        let local = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { local.removePersistentDomain(forName: suite) }
        let model = Model(installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
                          liveActivityClient: .live,
                          scheduleStore: ScheduleStore(sharedDefaults: local, legacyDefaults: local))
        local.set(owner.uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
        model.selectHistoryOwner(owner)
        model.modes = [work, sleep]
        model.ready = [work.id, sleep.id]
        model.selectedMode = sleep
        let calendar = Calendar.current
        let now = Date()
        let anchor = try XCTUnwrap(calendar.nextDate(after: now.addingTimeInterval(-duration),
            matching: DateComponents(hour: 22, minute: 30), matchingPolicy: .strict, direction: .backward))
        // Even when the local day has 25 hours, the latest session must be recently completed.
        let latestDuration = max(duration, now.timeIntervalSince(anchor) - 23 * 3600)
        model.sessionHistory = try [5, 2, 0].map { offset in
            let start = try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: anchor))
            return Session(startDate: start, duration: offset == 0 ? latestDuration : duration,
                           modeName: offset == 0 ? sleep.name : "Rest",
                           modeID: sleep.id, eligibleForRoutine: true)
        }
        return (model, local)
    }

    @MainActor private func prompt(_ model: Model, _ local: UserDefaults) -> CompletionSchedulePrompt? {
        CompletionSchedulePrompt(model: model, candidate: model.sessionHistory.last,
                                 duration: duration, emergency: false, local: local)
    }

    private func store(_ local: UserDefaults) -> ScheduleStore {
        ScheduleStore(sharedDefaults: local, legacyDefaults: local,
                      storageKey: FocusWorkspace(owner: owner).key(SharedKeys.allSchedulesKey))
    }

    @MainActor func testLinkedScheduleUsesSavedModeAndPersistsOnceWithoutChangingHome() throws {
        let (model, local) = try sample()
        model.selectedMode = work
        let context = ScheduleEditorContext.mode(sleep.id)
        let saved = try XCTUnwrap(context.resolveMode(in: model, selection: work.id))
        XCTAssertEqual(saved.id, sleep.id)
        var draft = Schedule(name: saved.name, modeId: saved.id, date: Date().addingTimeInterval(3600))
        var creations = [String]()
        func commit(_ schedule: Schedule, replacing original: Schedule? = nil) -> Bool {
            context.save(schedule, replacing: original, owner: owner, in: model) { source, repeats in
                XCTAssertFalse(repeats)
                creations.append(source)
            }
        }
        XCTAssertEqual(store(local).load(), [])
        XCTAssertTrue(commit(draft))
        XCTAssertFalse(commit(draft))
        XCTAssertEqual(store(local).load(), [draft])
        XCTAssertEqual(ScheduleRows(model: model, linkedMode: nil).entries, [draft])
        let first = draft
        draft.repeatWeekdays = [2, 4]
        XCTAssertTrue(commit(draft, replacing: first))
        XCTAssertEqual(store(local).load(), [draft])
        XCTAssertEqual(model.selectedMode?.id, work.id)
        XCTAssertEqual(creations, ["edit_mode"])
        model.schedules = []
        XCTAssertFalse(commit(draft, replacing: draft))
        XCTAssertEqual(store(local).load(), [])
    }

    @MainActor func testRepeatRequiresDaysAndExplicitSaveAndRechecksHistoryAndOwner() throws {
        let (model, local) = try sample()
        let card = try XCTUnwrap(prompt(model, local))
        let offer = try XCTUnwrap(card.routine)
        XCTAssertEqual(offer.explanation(modeName: sleep.name),
                       "You started Sleep around this time on 3 nights in the past week.")
        XCTAssertEqual(card.draft.name, "Sleep")
        XCTAssertEqual(card.draft.modeId, sleep.id)
        XCTAssertTrue(card.draft.repeatWeekdays.isEmpty)
        let context = ScheduleEditorContext.routine(offer)
        var draft = card.draft
        var sources = [String]()
        func save() -> Bool {
            context.save(draft, replacing: nil, owner: owner, in: model) { source, repeats in
                XCTAssertTrue(repeats)
                sources.append(source)
            }
        }
        XCTAssertFalse(save())
        draft.repeatWeekdays = [2, 4, 6]
        draft.modeId = work.id
        XCTAssertFalse(save())
        draft.modeId = sleep.id
        model.ready.remove(sleep.id)
        XCTAssertFalse(save())
        model.ready.insert(sleep.id)
        model.isAppsBlocked = true
        XCTAssertFalse(save())
        model.isAppsBlocked = false
        let latest = model.sessionHistory.removeLast()
        XCTAssertFalse(save())
        model.sessionHistory.append(latest)
        local.set(UUID().uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
        XCTAssertFalse(save())
        local.set(owner.uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
        XCTAssertEqual(store(local).load(), [])
        XCTAssertTrue(sources.isEmpty)
        draft.date = draft.date.addingTimeInterval(600)
        XCTAssertTrue(save())
        XCTAssertFalse(save())
        XCTAssertEqual(sources, ["routine_suggestion"])
        XCTAssertEqual(store(local).load(), [draft])
        XCTAssertNil(prompt(model, local))
        card.dismiss(in: model, local: local)
        XCTAssertFalse(FocusWorkspace(owner: owner).pausedOffers(for: sleep.id, local: local))
    }

    @MainActor func testDismissalIsPrivateToModeAndAccountAndNeverCreatesASchedule() throws {
        let (model, local) = try sample()
        let card = try XCTUnwrap(prompt(model, local))
        let now = Date()
        card.dismiss(in: model, now: now, local: local)
        let workspace = FocusWorkspace(owner: owner)
        XCTAssertNil(prompt(model, local))
        XCTAssertFalse(workspace.pausedOffers(for: work.id, local: local))
        XCTAssertFalse(FocusWorkspace(owner: UUID()).pausedOffers(for: sleep.id, local: local))
        let end = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 7, to: now))
        XCTAssertTrue(workspace.pausedOffers(for: sleep.id, now: end.addingTimeInterval(-1), local: local))
        XCTAssertFalse(workspace.pausedOffers(for: sleep.id, now: end, local: local))
        XCTAssertEqual(store(local).load(), [])
        workspace.remove(from: local, shared: local)
        XCTAssertFalse(workspace.pausedOffers(for: sleep.id, local: local))
    }

    @MainActor func testSwitchingAccountsDropsTheOfferEvenWhenBothHaveTheSameModeID() throws {
        let (model, local) = try sample()
        let card = try XCTUnwrap(prompt(model, local))
        let offer = try XCTUnwrap(card.routine)
        let next = UUID()
        local.set(next.uuidString, forKey: FocusWorkspace.runtimeOwnerKey)
        model.selectHistoryOwner(next)
        model.modes = [sleep]
        model.selectedMode = sleep
        XCTAssertTrue(model.sessionHistory.isEmpty)
        var draft = card.draft
        draft.repeatWeekdays = [1]
        for id in [owner, next] {
            XCTAssertFalse(ScheduleEditorContext.routine(offer).save(
                draft, replacing: nil, owner: id, in: model
            ) { _, _ in XCTFail("Stale offer created a schedule") })
        }
        card.dismiss(in: model, local: local)
        XCTAssertFalse(FocusWorkspace(owner: owner).pausedOffers(for: sleep.id, local: local))
        XCTAssertFalse(FocusWorkspace(owner: next).pausedOffers(for: sleep.id, local: local))
        XCTAssertTrue(model.schedules.isEmpty)
        XCTAssertEqual(store(local).load(), [])
    }

    @MainActor func testTomorrowFallbackAndExclusionsAndFailedPersistence() throws {
        let (model, local) = try sample()
        model.sessionHistory.removeFirst()
        let card = try XCTUnwrap(prompt(model, local))
        XCTAssertNil(card.routine)
        XCTAssertTrue(Calendar.current.isDateInTomorrow(card.draft.date))
        XCTAssertEqual(Calendar.current.component(.hour, from: card.draft.date), 22)
        XCTAssertEqual(Calendar.current.component(.minute, from: card.draft.date), 30)
        XCTAssertNil(CompletionSchedulePrompt(model: model, candidate: nil, duration: duration,
                                              emergency: true, local: local))
        model.ready.remove(sleep.id)
        XCTAssertNil(prompt(model, local))
        model.ready.insert(sleep.id)
        let other = Schedule(name: "Work", modeId: work.id, date: Date(), repeatWeekdays: [1])
        var linked = Schedule(name: "Sleep", modeId: sleep.id, date: Date().addingTimeInterval(3600))
        model.schedules = [other, linked]
        XCTAssertNil(prompt(model, local))
        let context = ScheduleEditorContext.sessionComplete(sleep.id)
        XCTAssertFalse(context.allowsSave(modeID: sleep.id, weekdays: [], owner: owner,
                                          history: model.sessionHistory, schedules: model.schedules))
        XCTAssertTrue(context.allowsSave(modeID: work.id, weekdays: [], owner: owner,
                                         history: model.sessionHistory, schedules: model.schedules))
        linked.isEnabled = false
        model.schedules = [other, linked]
        XCTAssertNotNil(prompt(model, local))
        let key = FocusWorkspace(owner: owner).key(SharedKeys.allSchedulesKey)
        let damaged = Data("invalid".utf8)
        local.set(damaged, forKey: key)
        XCTAssertFalse(context.save(
            card.draft, replacing: nil, owner: owner, in: model
        ) { _, _ in XCTFail("No creation event for a failed write") })
        XCTAssertTrue(model.scheduleStorageUnavailable)
        XCTAssertNil(prompt(model, local))
        XCTAssertEqual(local.data(forKey: key), damaged)
    }

    #if targetEnvironment(simulator)
    @MainActor func testNativeScreens() async throws {
        let (model, local) = try sample()
        let prompt = try XCTUnwrap(prompt(model, local))
        let routine = try XCTUnwrap(prompt.routine)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func render(_ name: String, _ screen: some View, size: DynamicTypeSize = .large) async throws {
            let window = UIWindow(windowScene: scene)
            let root = screen.environmentObject(model as NFCViewModel).environment(\.dynamicTypeSize, size)
                .preferredColorScheme(.dark)
            let controller = UIHostingController(rootView: root)
            controller.overrideUserInterfaceStyle = .dark
            window.rootViewController = controller
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            window.isHidden = false
            defer { window.isHidden = true; window.rootViewController = nil }
            controller.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(850))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
            }
            let attachment = XCTAttachment(image: image, quality: .original)
            attachment.name = "schedule-flow-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertTrue(model.schedules.isEmpty)
        }
        let card = SessionCompleteCard(modeName: sleep.name, duration: duration, draft: prompt.draft,
                                       routine: routine, modeIndex: 1, onDone: {})
        func sheet(_ size: DynamicTypeSize) -> some View {
            MainTabs(selection: .constant(.home), settings: {}) {
                IdleZapHome(authorized: true, modes: model.modes.map {
                    .init(id: $0.id, name: $0.name, hasTargets: true)
                }, selectedID: self.sleep.id, selectMode: { _ in }, chooseMode: {}, createMode: {},
                scan: {}, startWithoutScan: {}, selectApps: { _ in })
            } schedule: { Color.clear } timeline: { Color.clear }
            .sheet(isPresented: .constant(true)) {
                card.environment(\.dynamicTypeSize, size)
                    .presentationDragIndicator(.visible).presentationBackground(Color(white: 0.11))
            }
        }
        try await render("repeat", sheet(.large))
        try await render("repeat-large", sheet(.accessibility2))
        let editor = NewScheduleView(initialDraft: prompt.draft, context: .routine(routine))
        try await render("days", editor)
        try await render("days-large", editor, size: .accessibility2)
        model.selectedMode = work
        try await render("mode", NewScheduleView(context: .mode(sleep.id)))
        let calendar = Calendar.current
        let soon = try XCTUnwrap(calendar.dateInterval(of: .minute, for: Date().addingTimeInterval(15))?.end)
        let close = Schedule(name: "Sleep", modeId: sleep.id, date: soon,
                             repeatWeekdays: [calendar.component(.weekday, from: soon)])
        try await render("close-repeat", NewScheduleView(initialDraft: close, context: .mode(sleep.id)))
        XCTAssertEqual(store(local).load(), [])
    }
    #endif
}
