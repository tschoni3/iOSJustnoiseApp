import SwiftUI
import XCTest
import ImageIO
import UniformTypeIdentifiers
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
            ("Sleep 🌙", .rest), ("Rest", .rest), ("BEDTIME", .rest), ("Nap", .rest),
            ("Sleepwalking", .personal),
            ("Gym", .movement), ("Workout", .movement),
            ("Family", .family), ("Family time", .family),
            ("Forest", .personal), ("Workshop", .personal), ("読書", .personal), ("", .personal)
        ]
        for (name, expected) in cases {
            XCTAssertEqual(SessionCompletionStyle(modeName: name, wasEmergency: false), expected, name)
            let emergency = SessionCompletionStyle(modeName: name, wasEmergency: true)
            XCTAssertEqual(emergency, expected == .rest ? .emergencyRest : .emergency, name)
            XCTAssertEqual(emergency.title, "Session ended")
        }
    }

    @MainActor
    func testEmergencySleepKeepsTheSameMoonAndANeutralTitle() throws {
        let regular = SessionCompletionStyle(modeName: "Sleep", wasEmergency: false)
        let emergency = SessionCompletionStyle(modeName: "Sleep", wasEmergency: true)
        func artwork(_ style: SessionCompletionStyle) throws -> Data {
            let view = SessionCompleteArtwork(style: style, light: HomeLight.color(1), reduceMotion: true)
            return try XCTUnwrap(ImageRenderer(content: view).uiImage?.pngData())
        }
        XCTAssertEqual(regular.title, "Room to rest")
        XCTAssertEqual(emergency.title, "Session ended")
        XCTAssertEqual(try artwork(emergency), try artwork(regular))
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
            ("done-largest-type", .tomorrow, "Creative writing and deep study", 3, 375, 667, .accessibility5),
            ("emergency", .emergency, "Study", 1, 390, 844, .large),
            ("emergency-sleep", .emergency, "Sleep", 1, 393, 852, .large),
            ("emergency-sleep-large", .emergency, "Sleep", 1, 375, 667, .accessibility2)
        ]
        for (name, screen, mode, index, width, height, size) in cases {
            let finished = screen != .running
            let emergencySleep = screen == .emergency && mode == "Sleep"
            let duration: TimeInterval = emergencySleep ? 34_620 : (screen == .tomorrow ? 7695 : 2721)
            @Bindable var presentation = Presentation()
            let ready = expectation(description: name + " is ready")
            ready.assertForOverFulfill = false
            let draft = Schedule(name: mode ?? "Focus", modeId: UUID(), date: Date().addingTimeInterval(86400))
            let root = Group {
                if finished {
                    let idle = IdleZapHome.Selection(id: draft.modeId, name: draft.name, hasTargets: true)
                    let preceding = [emergencySleep ? "Focus" : "Work", "Sleep", "Gym", "Study"].prefix(index).map {
                        IdleZapHome.Selection(id: UUID(), name: $0, hasTargets: true)
                    }
                    MainTabs(selection: .constant(.home), settings: {}) {
                        IdleZapHome(authorized: true, modes: preceding + [idle], selectedID: idle.id,
                                    selectMode: { _ in }, chooseMode: {}, createMode: {}, scan: {},
                                    startWithoutScan: {}, selectApps: { _ in })
                    } schedule: { Color.clear } timeline: { Color.clear }
                    .sheet(isPresented: $presentation.showing) {
                        SessionCompleteCard(modeName: draft.name, duration: duration,
                                            draft: screen == .tomorrow ? draft : nil, modeIndex: index,
                                            onDone: {}, wasEmergency: screen == .emergency,
                                            requestsReview: emergencySleep,
                                            onReviewRequested: { XCTFail("No reviews after Emergency Unzap") })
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
            #if targetEnvironment(simulator)
            if emergencySleep && !size.isAccessibilitySize {
                try await captureMoonEntrance(window)
            }
            #endif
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
            if screen == .tomorrow {
                try checkVisibleActions(shot)
            } else if screen == .emergency {
                try checkEmergencyMoon(in: shot, expected: emergencySleep)
            }
            if finished { presentation.showing = false }
        }
    }

    // Both emergency fixtures use the same purple light. Only Sleep should have
    // bright purple dots above the title, even on a compact screen at large type.
    private func checkEmergencyMoon(in image: UIImage, expected: Bool) throws {
        let w = Int(image.size.width), h = Int(image.size.height)
        let context = try XCTUnwrap(CGContext(data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var dots = 0
        for y in h / 3 ..< h * 4 / 5 {
            for x in w / 3 ..< w * 2 / 3 {
                let i = (w * y + x) * 4
                let red = Int(pixels[i]), blue = Int(pixels[i + 2])
                if blue > 175 && blue - red > 55 { dots += 1 }
            }
        }
        XCTAssertEqual(dots > 40, expected, "Unexpected emergency artwork (\(dots) purple pixels)")
    }

    #if targetEnvironment(simulator)
    /// Sample the actual SwiftUI entrance, including the sheet transition and star glints.
    @MainActor private func captureMoonEntrance(_ window: UIWindow) async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        let start = CACurrentMediaTime()
        var frames: [(time: TimeInterval, image: CGImage)] = []
        while CACurrentMediaTime() - start < 1.15 {
            let image = renderer.image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            frames.append((CACurrentMediaTime() - start, try XCTUnwrap(image.cgImage)))
            try await Task.sleep(for: .milliseconds(32))
        }
        let data = NSMutableData()
        let gif = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString,
                                                                  frames.count, nil))
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary:
            [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for (i, frame) in frames.enumerated() {
            let delay = i + 1 < frames.count ? frames[i + 1].time - frame.time : 1.2
            CGImageDestinationAddImage(gif, frame.image, [kCGImagePropertyGIFDictionary:
                [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(gif))
        let attachment = XCTAttachment(data: data as Data, uniformTypeIdentifier: UTType.gif.identifier)
        attachment.name = "session-emergency-sleep-motion"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    #endif

    // At large sizes the old sheet clipped the white CTA and hid Done below the fold.
    // Inspect the actual first frame after presentation without scrolling.
    private func checkVisibleActions(_ shot: UIImage) throws {
        let w = Int(shot.size.width), h = Int(shot.size.height)
        let context = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.draw(try XCTUnwrap(shot.cgImage), in: CGRect(x: 0, y: 0, width: w, height: h))
        let data = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        // Core Graphics bitmap rows start at the top. A wide white row identifies
        // the capsule; a smaller cluster beneath it is the separate Done label.
        let rows = (h / 2..<h).map { y in
            (0..<w).count { x in data[y * w + x] > 225 }
        }
        let bottom = try XCTUnwrap(rows.lastIndex { $0 > w * 3 / 5 })
        XCTAssertGreaterThanOrEqual(rows.count - bottom, 44, "No room for Done")
        let below = rows.dropFirst(bottom + 12)
        XCTAssertGreaterThan(below.reduce(0, +), 30, "Done is offscreen")
    }
}
