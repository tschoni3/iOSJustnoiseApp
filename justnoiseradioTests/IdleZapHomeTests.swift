import Metal
import SwiftUI
import XCTest
@testable import justnoiseradio

final class IdleZapHomeTests: XCTestCase {
    @MainActor
    func testHomeStartRoutesOnlyAReadyModeToTheScanner() {
        let empty = IdleZapHome.Selection(id: UUID(), name: "Study", hasTargets: false)
        let ready = IdleZapHome.Selection(id: UUID(), name: "Work", hasTargets: true)
        enum Outcome: Equatable { case scan, hold, create, choose, repair(UUID) }
        func outcomes(_ modes: [IdleZapHome.Selection], _ selected: UUID?, access: Bool = true) -> [Outcome] {
            var events: [Outcome] = []
            let home = IdleZapHome(
                authorized: access, modes: modes, selectedID: selected, selectMode: { _ in XCTFail() },
                chooseMode: { events.append(.choose) }, createMode: { events.append(.create) },
                scan: { events.append(.scan) }, startWithoutScan: { events.append(.hold) },
                selectApps: { events.append(.repair($0)) }
            )
            home.performStart()
            home.performStart(manual: true)
            return events
        }
        XCTAssertEqual(outcomes([], nil), [.create, .create])
        XCTAssertEqual(outcomes([ready], nil), [.choose, .choose])
        XCTAssertEqual(outcomes([ready], UUID()), [.choose, .choose])
        XCTAssertEqual(outcomes([empty, ready], empty.id), [.repair(empty.id), .repair(empty.id)])
        XCTAssertEqual(outcomes([empty, ready], ready.id), [.scan, .hold])
        // Without authorization, the existing scan callback requests access.
        XCTAssertEqual(outcomes([empty], empty.id, access: false), [.scan, .scan])
        XCTAssertEqual(outcomes([ready], ready.id, access: false), [.scan, .hold])
    }

    func testBundledZapLoads() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "HomeZap", withExtension: "bin"))
        let mesh = try Data(contentsOf: url)
        // 3,656 packed vertices and 4,262 indexed triangles in the production OBJ.
        XCTAssertEqual(mesh.count, 4 + 3656 * 16 + 4262 * 6)
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "Static artwork on hosts without Metal")
        let renderer = await HomeZapRenderer.shared.value
        XCTAssertNotNil(renderer, "The Home Zap mesh and Metal pipeline must load in the app bundle")
    }

    func testHorizontalModeGesture() {
        XCTAssertNil(HomeModeSwipe.offset(.init(width: 8, height: 0), width: 375))
        XCTAssertNil(HomeModeSwipe.offset(.init(width: 45, height: 67), width: 375))
        XCTAssertEqual(HomeModeSwipe.offset(.init(width: -125, height: 4), width: 375), 1)
        XCTAssertEqual(HomeModeSwipe.offset(.init(width: 125, height: 4), width: 375), -1)
        XCTAssertEqual(HomeModeSwipe.preview(from: 0, by: -3, count: 4), -0.3)
        XCTAssertEqual(HomeModeSwipe.preview(from: 3, by: 3, count: 4), 3.3)
    }

    func testSwipeEndRespectsBoundsAndFlickMomentum() {
        func end(_ start: Int, _ delta: CGFloat, _ predicted: CGFloat) -> Int {
            HomeModeSwipe.destination(from: start, by: delta, projected: predicted, count: 5)
        }
        XCTAssertEqual(end(0, -0.8, -4), 0)
        XCTAssertEqual(end(4, 0.9, 3), 4)
        XCTAssertEqual(end(1, 0.2, 0.3), 1)
        XCTAssertEqual(end(1, 0.2, 5), 2)
        XCTAssertEqual(end(3, -0.2, -3), 2)
        XCTAssertEqual(end(0, 2.2, 5), 2)
    }

    func testReversingAnEstablishedSwipeTracksContinuouslyThroughTheCenter() throws {
        for x in -12...12 {
            let value = try XCTUnwrap(HomeModeSwipe.offset(.init(width: CGFloat(x), height: 7),
                                                          width: 375, tracking: true))
            XCTAssertEqual(HomeModeSwipe.preview(from: 1, by: value, count: 3),
                           1 - CGFloat(x) / 125, accuracy: 0.0001)
        }
        XCTAssertNil(HomeModeSwipe.offset(.init(width: 5, height: 7), width: 375))
    }

    func testVibrationIsSofterForModesAndBuildsWithSpeedAndCharge() {
        let idle = ZapHaptics.intensity(turnsPerSecond: 2, charge: nil)
        let slow = ZapHaptics.intensity(turnsPerSecond: 2, charge: 0)
        let fast = ZapHaptics.intensity(turnsPerSecond: 5, charge: 0)
        let full = ZapHaptics.intensity(turnsPerSecond: -5, charge: 1)
        XCTAssertLessThan(idle, slow)
        XCTAssertLessThan(slow, fast)
        XCTAssertLessThan(fast, full)
        XCTAssertEqual(full, ZapHaptics.intensity(turnsPerSecond: 50, charge: 1.1))
        XCTAssertLessThanOrEqual(full, 1)
    }

    @MainActor
    func testIdleHomePresentation() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let work = IdleZapHome.Selection(id: UUID(), name: "Work", hasTargets: true)
        let violet = IdleZapHome.Selection(id: UUID(), name: "Hidrô", hasTargets: true)
        let study = IdleZapHome.Selection(id: UUID(), name: "Deep study and creative writing", hasTargets: true)
        let extras = ["Sleep", "Gym", "Family", "Study"].map {
            IdleZapHome.Selection(id: UUID(), name: $0, hasTargets: true)
        }
        let empty = IdleZapHome.Selection(id: UUID(), name: "Empty", hasTargets: false)
        let cases: [(String, CGFloat, CGFloat, Bool, IdleZapHome.Selection?, DynamicTypeSize)] = [
            ("work", 390, 844, true, work, .large),
            ("violet", 393, 852, true, violet, .large),
            ("center", 393, 852, true, extras[1], .large),
            ("last", 393, 852, true, extras[3], .large),
            ("single", 390, 844, true, work, .large),
            ("compact", 375, 667, true, study, .large),
            ("large-type", 390, 844, true, study, .accessibility2),
            ("empty", 390, 844, true, empty, .large),
            ("no-mode", 390, 844, true, nil, .large),
            ("access", 390, 844, false, work, .large)
        ]
        for (name, width, height, authorized, selection, typeSize) in cases {
            let targets = expectation(description: "Home controls stay reachable in " + name)
            targets.assertForOverFulfill = false
            let modes: [IdleZapHome.Selection]
            switch name {
            case "violet": modes = [.init(id: UUID(), name: "Focus", hasTargets: true), violet]
            case "no-mode": modes = []
            case "single": modes = [work]
            case "empty": modes = [empty]
            case "compact", "large-type": modes = [study] + extras
            default: modes = [work] + extras
            }
            let root = MainTabs(selection: .constant(.home), settings: {}) {
                IdleZapHome(authorized: authorized, modes: modes, selectedID: selection?.id,
                            selectMode: { _ in }, chooseMode: {}, createMode: {}, scan: {},
                            startWithoutScan: {}, selectApps: { _ in })
            } schedule: { Color.clear } timeline: { Color.clear }
            .environment(\.dynamicTypeSize, typeSize)
            .onPreferenceChange(CoachMarkFramesKey.self) { frames in
                guard let disc = frames["scan"], let shortcut = frames["schedule"],
                      disc.width >= 100, shortcut.width >= 44, disc.maxY < shortcut.minY else { return }
                if authorized {
                    guard let mode = frames["mode"], mode.height >= 44, mode.maxY < disc.minY else { return }
                } else if frames["mode"] != nil {
                    return
                }
                XCTAssertLessThanOrEqual(disc.width, 220.5)
                if name == "work" { XCTAssertEqual(disc.width, 220, accuracy: 0.5) }
                targets.fulfill()
            }
            let window = UIWindow(windowScene: scene)
            let controller = UIHostingController(rootView: root)
            controller.overrideUserInterfaceStyle = .dark
            window.rootViewController = controller
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            window.isHidden = false
            defer { window.isHidden = true; window.rootViewController = nil }
            controller.view.layoutIfNeeded()
            await fulfillment(of: [targets], timeout: 2)
            try await Task.sleep(for: .milliseconds(350))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let bounds = controller.view.bounds
            let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
                XCTAssertTrue(controller.view.drawHierarchy(in: bounds, afterScreenUpdates: true))
            }
            let shot = XCTAttachment(image: image, quality: .original)
            shot.name = "home-" + name
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
