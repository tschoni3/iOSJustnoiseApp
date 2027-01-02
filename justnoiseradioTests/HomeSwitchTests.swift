#if targetEnvironment(simulator)
import SwiftUI
import XCTest
@testable import justnoiseradio

final class HomeSwitchTests: XCTestCase {
    @MainActor private final class Stage: ObservableObject {
        @Published var active = false
        @Published var interactive = false
        @Published var elapsed: TimeInterval = 0
        @Published var allowsTilt = true
        let motion = MeetZapMotion()
        let mode = IdleZapHome.Selection(id: UUID(), name: "Focus", hasTargets: true)
        #if ECHO_ENABLED
        let discovery = EchoRubEntry(identity: .init(accountID: UUID(), start: Date()), open: { _ in })
        #endif
    }

    private struct Host: View {
        @ObservedObject var stage: Stage
        var body: some View {
            HomeSessionSurface(active: stage.active) {
                NavigationStack {
                    ActiveZapHome(modeName: "Focus", modeIndex: 0, strict: false, elapsed: stage.elapsed,
                                  history: [], scan: {}, hold: {}, end: {})
                    #if ECHO_ENABLED
                    .environment(\.echoRubEntry, stage.interactive ? stage.discovery : nil)
                    #endif
                }
            } idle: {
                MainTabs(selection: .constant(.home), settings: {}) {
                    IdleZapHome(authorized: true, modes: [stage.mode], selectedID: stage.mode.id,
                                selectMode: { _ in }, chooseMode: {}, createMode: {}, scan: {},
                                startWithoutScan: {}, selectApps: { _ in },
                                allowsTilt: stage.allowsTilt, motion: stage.motion)
                } schedule: { Color.clear } timeline: { Color.clear }
            }
            .environment(\.scenePhase, .active)
            .preferredColorScheme(.dark)
        }
    }

    private final class Measurements {
        var scan: CGRect?
        var hasModeSelector = false
        var frames: [CGRect] = []
    }

    @MainActor
    func testHomeTiltIsSubtleAndSeparateFromSwipesAndEcho() {
        let pose = CGSize(width: 0.8, height: -0.6)
        let home = HomeZapArt(position: 1, count: 2, diameter: 220, illuminated: true,
                              reduceMotion: false, tilt: pose)
        XCTAssertEqual(home.modelAngle, 0)
        XCTAssertEqual(home.modelTilt.x, 2.4 * .pi / 180, accuracy: 0.00001)
        XCTAssertEqual(home.modelTilt.y, -1.8 * .pi / 180, accuracy: 0.00001)
        let reduced = HomeZapArt(position: 0, count: 2, diameter: 220, illuminated: true,
                                 reduceMotion: true, tilt: pose)
        XCTAssertEqual(reduced.modelTilt, .zero)
        let echo = HomeZapArt(position: 0, count: 1, diameter: 220, illuminated: true,
                              reduceMotion: false, spin: 0.5)
        XCTAssertEqual(echo.modelTilt, .zero)
        XCTAssertEqual(echo.modelAngle, 0.5)
    }

    @MainActor
    func testHomeTiltKeepsScanAreaFixedAndRecentersWhenCovered() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let stage = Stage()
        let measurements = Measurements()
        let root = Host(stage: stage)
            .onPreferenceChange(CoachMarkFramesKey.self) { measurements.scan = $0["scan"] }
        let host = UIHostingController(rootView: root)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        try await Task.sleep(for: .milliseconds(750))
        let target = try XCTUnwrap(measurements.scan)
        for (name, x) in [("left", -0.8), ("center", 0.0), ("right", 0.8)] {
            stage.motion.tilt = CGSize(width: x, height: x * 0.75)
            try await Task.sleep(for: .milliseconds(180))
            XCTAssertEqual(measurements.scan, target)
            let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
                XCTAssertTrue(host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true))
            }
            let attachment = XCTAttachment(image: image, quality: .original)
            attachment.name = "home-tilt-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        stage.allowsTilt = false
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(stage.motion.tilt, .zero)
        XCTAssertEqual(measurements.scan, target)
    }

    @MainActor
    func testZapStaysInPlaceWhenSessionStartsAndEchoBecomesAvailable() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let stage = Stage()
        let measurements = Measurements()
        let root = UIHostingController(rootView: Host(stage: stage)
            .environmentObject(NFCViewModel())
            .environment(\.dynamicTypeSize, .large)
            .onPreferenceChange(CoachMarkFramesKey.self) { targets in
                measurements.hasModeSelector = targets["mode"] != nil
                measurements.scan = targets["scan"]
                if let frame = targets["scan"] { measurements.frames.append(frame) }
            })
        let window = UIWindow(windowScene: scene)
        window.rootViewController = root
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }

        try await Task.sleep(for: .milliseconds(850))
        let idle = try XCTUnwrap(measurements.scan)
        XCTAssertTrue(measurements.hasModeSelector)
        XCTAssertGreaterThan(idle.width, 200)
        measurements.frames.removeAll()
        stage.active = true
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertFalse(measurements.hasModeSelector)

        // Ignore the navigation stack's offscreen sizing pass. During the fade
        // a full-screen scale transition used to shrink the disc by 4.4 points.
        for frame in measurements.frames where window.bounds.contains(frame) && !frame.isEmpty {
            XCTAssertEqual(frame.width, idle.width, accuracy: 0.5)
        }

        func checkDisc() throws {
            let frame = try XCTUnwrap(measurements.scan)
            XCTAssertEqual(frame.midX, idle.midX, accuracy: 0.5)
            XCTAssertEqual(frame.midY, idle.midY, accuracy: 0.5)
            XCTAssertEqual(frame.width, idle.width, accuracy: 0.5)
        }
        try checkDisc()
        stage.interactive = true
        try await Task.sleep(for: .milliseconds(150))
        try checkDisc()
        stage.elapsed = 1
        try await Task.sleep(for: .milliseconds(150))
        try checkDisc()
        stage.active = false
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(measurements.hasModeSelector)
        try checkDisc()
    }
}
#endif
