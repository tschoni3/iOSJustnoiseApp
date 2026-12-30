import SwiftUI
import XCTest
@testable import justnoiseradio

final class ActiveZapHomeTests: XCTestCase {
    @Observable final class Presentation {
        var showing = false
        var scanFrame: CGRect?
    }

    @MainActor
    func testTimerAndFont() {
        XCTAssertNotNil(UIFont(name: "Doto-Black", size: 72))
        XCTAssertEqual(ZapTimerFont.clock(0), "0:00:00")
        XCTAssertEqual(ZapTimerFont.clock(59.9), "0:00:59")
        XCTAssertEqual(ZapTimerFont.clock(60), "0:01:00")
        XCTAssertEqual(ZapTimerFont.clock(3600), "1:00:00")
        XCTAssertEqual(ZapTimerFont.clock(25 * 3600 + 1), "25:00:01")
    }

    func testCompletionUsesRecognizableNamesOnly() {
        let cases: [(String, SessionCompletionStyle)] = [
            ("Work", .focus), ("Study", .focus), ("  DEEP work  ", .focus), ("Focus", .focus),
            ("Sleep 🌙", .rest), ("Rest", .rest),
            ("Gym", .movement), ("Workout", .movement),
            ("Family", .family), ("Family time", .family),
            ("Forest", .personal), ("Workshop", .personal), ("読書", .personal), ("", .personal)
        ]
        for (name, expected) in cases {
            XCTAssertEqual(SessionCompletionStyle(modeName: name, wasEmergency: false), expected, name)
            let emergency = SessionCompletionStyle(modeName: name, wasEmergency: true)
            XCTAssertEqual(emergency, .emergency, name)
            XCTAssertEqual(emergency.title, "Session ended")
        }
    }

    @MainActor
    func testReducedMotionShowsDistinctArtworkImmediately() throws {
        let styles: [SessionCompletionStyle] = [.focus, .rest, .movement, .family, .personal]
        var drawings = Set<Data>()
        for style in styles {
            let view = SessionCompleteArtwork(style: style, light: .orange, reduceMotion: true)
            let image = try XCTUnwrap(ImageRenderer(content: view).uiImage)
            XCTAssertEqual(image.size, CGSize(width: 156, height: 108))
            let png = try XCTUnwrap(image.pngData())
            XCTAssertTrue(drawings.insert(png).inserted)
        }
    }

    private enum Screen { case running, complete, tomorrow, emergency }

    @MainActor
    func testSessionScreens() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let model = NFCViewModel()
        #if ECHO_ENABLED
        let discovery = EchoRubEntry(identity: .init(accountID: UUID(), start: Date().addingTimeInterval(-1361)),
                                      open: { _ in XCTFail("Waiting must not open Echo") })
        #endif
        let cases: [(String, Screen, String?, Int, CGFloat, CGFloat, DynamicTypeSize)] = [
            ("active", .running, "Work", 0, 390, 844, .large),
            ("strict", .running, "Sleep", 1, 393, 852, .large),
            ("compact", .running, "Creative writing and deep study", 2, 375, 667, .large),
            ("large-type", .running, "Creative writing and deep study", 3, 390, 844, .accessibility2),
            ("restored", .running, nil, 0, 390, 844, .large),
            ("done", .complete, "Work", 0, 390, 844, .large),
            ("tomorrow", .tomorrow, "Sleep", 1, 390, 844, .large),
            ("gym", .complete, "Gym", 2, 375, 667, .large),
            ("family", .complete, "Family", 4, 390, 844, .large),
            ("custom", .complete, "Painting", 3, 390, 844, .large),
            ("done-large-type", .tomorrow, "Creative writing and deep study", 3, 375, 667, .accessibility2),
            ("emergency", .emergency, "Study", 1, 390, 844, .large)
        ]
        for (name, screen, mode, index, width, height, size) in cases {
            let finished = screen != .running
            @Bindable var presentation = Presentation()
            let ready = expectation(description: name + " is ready")
            ready.assertForOverFulfill = false
            let draft = Schedule(name: mode ?? "Focus", modeId: UUID(), date: Date().addingTimeInterval(86400))
            let root = Group {
                if finished {
                    let idle = IdleZapHome.Selection(id: draft.modeId, name: draft.name, hasTargets: true)
                    let preceding = ["Work", "Sleep", "Gym", "Study"].prefix(index).map {
                        IdleZapHome.Selection(id: UUID(), name: $0, hasTargets: true)
                    }
                    MainTabs(selection: .constant(.home), settings: {}) {
                        IdleZapHome(authorized: true, modes: preceding + [idle], selectedID: idle.id,
                                    selectMode: { _ in }, chooseMode: {}, createMode: {}, scan: {},
                                    startWithoutScan: {}, selectApps: { _ in })
                    } schedule: { Color.clear } timeline: { Color.clear }
                    .sheet(isPresented: $presentation.showing) {
                        SessionCompleteCard(modeName: draft.name, duration: screen == .tomorrow ? 7695 : 2721,
                                            draft: screen == .tomorrow ? draft : nil, modeIndex: index,
                                            onDone: {}, wasEmergency: screen == .emergency)
                            .environmentObject(model)
                            .environment(\.dynamicTypeSize, size)
                            .presentationDragIndicator(.visible)
                            .presentationBackground(Color(white: 0.11))
                            .onAppear { ready.fulfill() }
                    }
                } else {
                    NavigationStack {
                        ActiveZapHome(modeName: mode, modeIndex: index, strict: name == "strict",
                                      elapsed: name == "compact" ? 91_012 : 1361, history: [],
                                      scan: {}, hold: {}, end: {})
                        #if ECHO_ENABLED
                        .environment(\.echoRubEntry, name == "restored" ? nil : discovery)
                        #endif
                        .onPreferenceChange(CoachMarkFramesKey.self) { frames in
                            guard let frame = frames["scan"], frame.width > 0 else { return }
                            presentation.scanFrame = frame
                            ready.fulfill()
                        }
                    }
                }
            }
            .environmentObject(model)
            .environment(\.dynamicTypeSize, size)
            let window = UIWindow(windowScene: scene)
            let controller = UIHostingController(rootView: root)
            controller.overrideUserInterfaceStyle = .dark
            window.rootViewController = controller
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            window.isHidden = false
            defer { window.isHidden = true; window.rootViewController = nil }
            controller.view.layoutIfNeeded()
            if finished { presentation.showing = true }
            await fulfillment(of: [ready], timeout: 4)
            try await Task.sleep(for: .milliseconds(finished ? 1400 : 500))
            if !finished {
                // ViewThatFits probes smaller sizes before the window reaches its final layout.
                let frame = try XCTUnwrap(presentation.scanFrame)
                XCTAssertLessThanOrEqual(frame.width, 220.5)
                XCTAssertGreaterThanOrEqual(frame.width, 100)
                if name == "active" { XCTAssertEqual(frame.width, 220, accuracy: 0.5) }
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let shot = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
            }
            let attachment = XCTAttachment(image: shot, quality: .original)
            attachment.name = "session-" + name
            attachment.lifetime = .keepAlways
            add(attachment)
            if finished { presentation.showing = false }
        }
    }
}
