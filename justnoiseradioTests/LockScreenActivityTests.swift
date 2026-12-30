import ActivityKit
import SwiftUI
import XCTest
@testable import justnoiseradio

final class LockScreenActivityTests: XCTestCase {
    func testExistingActivityStillDecodesAndNewLightRoundTrips() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(SessionAttributes.self, from: Data(#"{"modeName":"Sleep"}"#.utf8))
        XCTAssertEqual(old.modeName, "Sleep")
        XCTAssertNil(old.modeLight)
        let attributes = SessionAttributes(modeName: "Work", modeLight: HomeLight.rgb(2))
        let encoded = try JSONEncoder().encode(attributes)
        XCTAssertEqual(try decoder.decode(SessionAttributes.self, from: encoded).modeLight, HomeLight.rgb(2))
    }

    func testEndingLegacyTimerFreezesElapsedTimeAndPreservesOriginalStart() throws {
        let decoder = JSONDecoder()
        let active = try decoder.decode(SessionAttributes.ContentState.self, from: Data(#"{"startDate":100}"#.utf8))
        XCTAssertNil(active.finalDuration)
        let end = active.startDate.addingTimeInterval(2775.9)
        let final = active.ending(at: end)
        XCTAssertEqual(final.startDate, active.startDate)
        XCTAssertEqual(final.endedAt, end)
        XCTAssertEqual(final.finalDuration, "46:15")
        XCTAssertEqual(final.ending(at: end.addingTimeInterval(30)), final)
        XCTAssertEqual(try decoder.decode(SessionAttributes.ContentState.self, from: JSONEncoder().encode(final)), final)
        XCTAssertEqual(active.ending(at: active.startDate.addingTimeInterval(-1)).endedAt, active.startDate)
        XCTAssertEqual(active.ending(at: active.startDate.addingTimeInterval(3661)).finalDuration, "1:01:01")
    }

    private final class TestModel: NFCViewModel {
        // Same name, different IDs. Never write the sample selection to shared storage.
        let sample = [Mode(name: "Read"), Mode(name: "Work"), Mode(name: "Read")]
        override var modes: [Mode] { get { sample } set {} }
        override var selectedMode: Mode? { get { sample.last } set {} }
    }

    @MainActor
    func testImmediateRestartDoesNotAdoptTheActivityBeingDismissed() async {
        let ended = expectation(description: "Previous activity dismissed once")
        let requested = expectation(description: "New session gets its own activity")
        let session = Session(startDate: Date().addingTimeInterval(-2775), duration: 2775)
        let old = SessionLiveActivityHandle(id: "old", activity: nil, state: .init(startDate: session.startDate)) { final in
            XCTAssertEqual(final?.startDate, session.startDate)
            XCTAssertEqual(final?.endedAt, session.startDate.addingTimeInterval(session.duration))
            XCTAssertEqual(final?.finalDuration, "46:15")
            ended.fulfill()
        }
        let model = TestModel(
            installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
            liveActivityClient: .init(
                areActivitiesEnabled: { true },
                existingActivities: { [old] },
                request: { _, content in
                    requested.fulfill()
                    return SessionLiveActivityHandle(id: "new", activity: nil, state: content.state, endImmediately: { _ in })
                }
            )
        )
        model.startLiveActivity()
        XCTAssertEqual(model.currentLiveActivityHandleID, "old")
        model.endLiveActivity(completedSession: session)
        // ActivityKit can still enumerate the old activity until async end returns.
        model.startLiveActivity()
        await fulfillment(of: [ended, requested], timeout: 2)
        XCTAssertEqual(model.currentLiveActivityHandleID, "new")
    }

    @MainActor
    func testRestorationRejectsOldEndedAndDuplicateActivities() async throws {
        let suite = "ActivityRestore-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let start = Date().addingTimeInterval(-600)
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(start, forKey: SharedKeys.sessionStartKey)
        let old = expectation(description: "Previous session removed")
        let ended = expectation(description: "Finished activity dismissed")
        let duplicate = expectation(description: "Duplicate dismissed")
        let active = SessionAttributes.ContentState(startDate: start)
        let existing: [SessionLiveActivityHandle] = [
            .init(id: "old", activity: nil, state: .init(startDate: start.addingTimeInterval(-60)),
                  endImmediately: { final in XCTAssertNil(final); old.fulfill() }),
            .init(id: "ended", activity: nil, state: active.ending(at: Date()),
                  endImmediately: { final in XCTAssertNil(final); ended.fulfill() }),
            .init(id: "active", activity: nil, state: active,
                  endImmediately: { _ in XCTFail("Dismissed active session") }),
            .init(id: "duplicate", activity: nil, state: active,
                  endImmediately: { final in XCTAssertNil(final); duplicate.fulfill() })
        ]
        let model = TestModel(
            installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
            liveActivityClient: .init(areActivitiesEnabled: { true }, existingActivities: { existing },
                                      request: { _, _ in throw CancellationError() })
        )
        model.restoreBlockingState(from: defaults)
        model.startLiveActivity()
        XCTAssertEqual(model.currentLiveActivityHandleID, "active")
        await fulfillment(of: [old, ended, duplicate], timeout: 2)
    }

    @MainActor
    func testNewActivityUsesHomeColorBySelectedID() async {
        let requested = expectation(description: "Requested one Live Activity")
        let client = SessionLiveActivityClient(
            areActivitiesEnabled: { true }, existingActivities: { [] },
            request: { attributes, content in
                XCTAssertEqual(attributes.modeName, "Read")
                XCTAssertEqual(attributes.modeLight, HomeLight.rgb(2))
                requested.fulfill()
                return SessionLiveActivityHandle(id: "test", activity: nil, state: content.state, endImmediately: { _ in })
            }
        )
        let model = TestModel(
            installationStateProvider: .init(isActivated: { true }, emergencyUnzapCount: { 3 }),
            liveActivityClient: client
        )
        model.startLiveActivity()
        await fulfillment(of: [requested], timeout: 2)
        model.endLiveActivity()
    }

    @MainActor
    func testWidgetResourcesAndLayouts() async throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url: plugins.appendingPathComponent("JustNoiseWidget.appex")))
        let fonts = try XCTUnwrap(widget.object(forInfoDictionaryKey: "UIAppFonts") as? [String])
        for font in ["Doto.ttf", "Technology-Bold.ttf"] {
            XCTAssertTrue(fonts.contains(font))
            XCTAssertNotNil(widget.url(forResource: font, withExtension: nil))
        }
        let zap = try XCTUnwrap(UIImage(named: "ActivityZap", in: widget, compatibleWith: nil))
        XCTAssertNotNil(UIImage(named: "zap_button", in: widget, compatibleWith: nil))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let cases: [(String, String, Int?, CGFloat, TimeInterval, DynamicTypeSize)] = [
            ("work", "Work", 0, 374, 2721, .large),
            ("sleep", "Sleep", 1, 359, 7361, .large),
            ("compact", "Morning reading before the first meeting", 2, 310, 38401, .large),
            ("large", "Deep study and creative writing", 3, 340, 4456, .accessibility2),
            ("legacy", "Focus", nil, 341, 67, .large),
            ("ended", "Focus", 0, 359, 2775, .large)
        ]
        for (name, mode, index, width, time, size) in cases {
            let now = Date()
            let state = SessionAttributes.ContentState(startDate: now.addingTimeInterval(-time),
                                                       endedAt: name == "ended" ? now : nil)
            let root = LockScreenActivityView(modeName: mode, startDate: state.startDate,
                                              modeLight: index.map(HomeLight.rgb), finalDuration: state.finalDuration,
                                              zap: Image(uiImage: zap))
                .environment(\.dynamicTypeSize, size)
                .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                .background(Color(white: 0.18))
            let window = UIWindow(windowScene: scene)
            let controller = UIHostingController(rootView: root)
            controller.safeAreaRegions = []
            let bounds = controller.sizeThatFits(in: CGSize(width: width, height: 160))
            XCTAssertEqual(bounds.width, width, accuracy: 1)
            XCTAssertLessThanOrEqual(bounds.height, 160)
            window.rootViewController = controller
            window.frame = CGRect(origin: .zero, size: bounds)
            window.isHidden = false
            defer { window.isHidden = true; window.rootViewController = nil }
            controller.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(350))
            let shot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
            }
            let attachment = XCTAttachment(image: shot, quality: .original)
            attachment.name = "lock-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
}
