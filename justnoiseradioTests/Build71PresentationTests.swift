import SwiftUI
import XCTest
@testable import justnoiseradio

final class Build71PresentationTests: XCTestCase {
    private struct ModeSheetPreview: View {
        let choices: [ModeChoice]
        @State private var show = false

        var body: some View {
            MainTabs(selection: .constant(.home), settings: {}) {
                IdleZapHome(authorized: true, modes: choices.map {
                    .init(id: $0.id, name: $0.name, hasTargets: $0.primaryAction == .select($0.id))
                }, selectedID: choices[1].id, selectMode: { _ in }, chooseMode: {}, createMode: {},
                            scan: {}, startWithoutScan: {}, selectApps: { _ in })
            } schedule: { Color.clear } timeline: { Color.clear }
            .onAppear { show = true }
            .sheet(isPresented: $show) {
                NavigationStack {
                    ModeChooser(modes: choices, selectedID: choices[1].id, perform: { _ in }, create: {})
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Close", systemImage: "xmark") {}.labelStyle(.iconOnly).tint(.white)
                            }
                        }
                }.modeChooserSheet(count: choices.count)
            }
        }
    }

    // Keep sample selections in memory. The app setters normally persist to the app group.
    private final class PreviewModel: NFCViewModel {
        private var samples = [Mode(name: "Work"), Mode(name: "Study"), Mode(name: "Sleep")]
        private var selection: Mode?
        override var modes: [Mode] {
            get { samples }
            set { samples = newValue }
        }
        override var selectedMode: Mode? {
            get { selection ?? samples.dropFirst().first }
            set { selection = newValue }
        }
    }

    func testWeekdayDescriptionsUseCalendarWeekdayValues() {
        XCTAssertEqual(ScheduleDays.order, [2, 3, 4, 5, 6, 7, 1])
        XCTAssertEqual(ScheduleDays.label([]), "Once")
        XCTAssertEqual(ScheduleDays.label([1, 7]), "Weekends")
        XCTAssertEqual(ScheduleDays.label([2, 3, 4, 5, 6]), "Weekdays")
        XCTAssertEqual(ScheduleDays.label(Set(1...7)), "Every day")
        XCTAssertEqual(ScheduleDays.label([1, 3, 2]), "Mon, Tue, Sun")
    }

    @MainActor
    func testScreens() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let model: NFCViewModel = PreviewModel()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let modes = model.modes
        let start = try XCTUnwrap(calendar.date(byAdding: .hour, value: 32, to: today))
        let work = Schedule(name: "Deep work", modeId: modes[0].id, date: start, repeatWeekdays: [2,3,4,5,6])
        let study = Schedule(name: "Study", modeId: modes[1].id, date: start.addingTimeInterval(7200), isEnabled: false)
        let sleep = Schedule(name: "Wind down", modeId: modes[2].id, date: start.addingTimeInterval(50400),
                             repeatWeekdays: [7,1])
        let missingMode = Schedule(name: "Morning reading before the first meeting of the day",
                                   modeId: UUID(), date: start, repeatWeekdays: [1, 2, 4, 6],
                                   lastFireDate: today.addingTimeInterval(-3600))
        func schedule(_ entries: [Schedule], access: Bool, availableModes: [Mode]? = nil) -> some View {
            MainTabs(selection: .constant(.schedule), settings: {}) { Color.clear } schedule: {
                ScheduleListContent(schedules: entries, modes: availableModes ?? modes, authorized: access,
                                    next: access && entries.contains(work) ? (work.id, start) : nil, edit: { _ in },
                                    setEnabled: { _, _ in }, delete: { _ in }, add: {})
            } timeline: { Color.clear }
        }
        func render(_ name: String, _ screen: some View, size: DynamicTypeSize = .large,
                    compact: Bool = false) async throws {
            let root = screen.environmentObject(model).environment(\.dynamicTypeSize, size).preferredColorScheme(.dark)
            let window = UIWindow(windowScene: scene)
            let controller = UIHostingController(rootView: root)
            controller.overrideUserInterfaceStyle = .dark
            window.rootViewController = controller
            window.frame = CGRect(x: 0, y: 0, width: compact ? 375 : 393, height: compact ? 667 : 852)
            window.isHidden = false
            defer { window.isHidden = true; window.rootViewController = nil }
            controller.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(name == "modes-preview" ? 1200 : 700))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let shot = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
            }
            let attachment = XCTAttachment(image: shot, quality: .original)
            attachment.name = "build71-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let history = MainTabs(selection: .constant(.timeline), settings: {}) {
            Color.clear
        } schedule: { Color.clear } timeline: {
            SessionHistoryView()
        }
        try await render("empty", history)
        model.sessionHistory = (0..<90).compactMap { offset -> Session? in
            guard offset % 5 != 2, let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return Session(startDate: date.addingTimeInterval(28800), duration: [2700, 8700, 0, 23400, 5400][offset % 5],
                           modeName: modes[offset % modes.count].name)
        }
        model.sessionHistory.append(Session(startDate: today.addingTimeInterval(36000), duration: 6000, modeName: "Study"))
        try await render("month", history)
        try await render("year", NavigationStack { TimelineYearView(month: today) })
        try await render("timeline-large", history, size: .accessibility2, compact: true)
        try await render("modes", ModesView())
        try await render("modes-preview", ModeSheetPreview(choices: [
            ModeChoice(id: modes[0].id, name: "Focus", isReady: true),
            ModeChoice(id: modes[1].id, name: "Sleep", isReady: true),
            ModeChoice(id: modes[2].id, name: "Study", isReady: true)
        ]))
        try await render("modes-large", ModesView(), size: .accessibility2, compact: true)
        try await render("editor", ModeEditor(title: "Edit mode", modeIndex: 2, name: .constant("Sleep"),
                                             selection: .constant(.init()), cancel: {}, save: {}, delete: {}))
        try await render("schedule", schedule([work, study, sleep], access: true))
        try await render("schedule-large", schedule([work, study], access: true), size: .accessibility2, compact: true)
        try await render("schedule-empty", schedule([], access: false), compact: true)
        try await render("schedule-missing-mode", schedule([missingMode, work], access: true), compact: true)
        try await render("schedule-no-access", schedule([work, study, sleep], access: false))
        try await render("schedule-no-modes", schedule([], access: true, availableModes: []), compact: true)
        try await render("schedule-editor", NewScheduleView(editingSchedule: work))
        try await render("schedule-editor-large", NewScheduleView(editingSchedule: work), size: .accessibility2, compact: true)
        try await render("schedule-disabled", NewScheduleView(editingSchedule: study))
        try await render("schedule-missing-editor", NewScheduleView(editingSchedule: missingMode))
        try await render("schedule-once", NewScheduleView(), compact: true)
        try await render("settings", SettingsView_Previews.preview())
        try await render("settings-large", SettingsView_Previews.preview(), size: .accessibility2, compact: true)
        try await render("account", SettingsView_Previews.preview(path: [.account]))
        try await render("help", SettingsView_Previews.preview(path: [.help]))
        try await render("help-large", SettingsView_Previews.preview(path: [.help]), size: .accessibility2, compact: true)
        try await render("emergency", SettingsView_Previews.preview(path: [.emergency]))
        try await render("strict", SettingsView_Previews.preview(path: [.strictMode]))
        try await render("strict-guide", SettingsView_Previews.preview(path: [.strictMode, .guide]))
    }
}
