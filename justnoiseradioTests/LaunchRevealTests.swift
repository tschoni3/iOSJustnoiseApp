import SwiftUI
import XCTest
@testable import justnoiseradio

final class LaunchRevealTests: XCTestCase {
    @MainActor func testStationaryChromeAndSingleRimReflection() throws {
        let chrome = try XCTUnwrap(UIImage(named: JustNoiseWordmark.launchAsset))
        let rim = try XCTUnwrap(UIImage(named: JustNoiseWordmark.launchRim))
        XCTAssertEqual(rim.size, chrome.size)
        XCTAssertNotEqual(chrome.pngData(), rim.pngData())
        var previous = LaunchSurface()
        XCTAssertNil(previous.reflectionX)
        XCTAssertEqual(previous.backdrop, 1)
        XCTAssertEqual(previous.wordmark, 1)
        var lastPosition = -CGFloat.infinity
        for i in 1...60 {
            let frame = LaunchSurface(progress: Double(i) / 60)
            if let x = frame.reflectionX {
                XCTAssertGreaterThan(x, lastPosition)
                lastPosition = x
            }
            XCTAssertLessThanOrEqual(frame.wordmark, previous.wordmark)
            XCTAssertLessThanOrEqual(frame.backdrop, previous.backdrop)
            XCTAssertLessThanOrEqual(frame.wordmark, frame.backdrop)
            previous = frame
        }
        XCTAssertGreaterThan(lastPosition, 63)
        XCTAssertEqual(previous.wordmark, 0)
        XCTAssertEqual(previous.backdrop, 0)
    }

    @MainActor func testReduceMotionOnlyFades() {
        for i in 0...60 {
            let frame = LaunchSurface(progress: Double(i) / 60, reduced: true)
            XCTAssertNil(frame.reflectionX)
            XCTAssertEqual(frame.backdrop, frame.wordmark)
        }
    }

    #if targetEnvironment(simulator)
    @MainActor private func host(_ view: some View) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: view)
        controller.overrideUserInterfaceStyle = .dark
        window.rootViewController = controller
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        window.isHidden = false
        controller.view.layoutIfNeeded()
        return window
    }

    @MainActor private func snapshot(_ window: UIWindow, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
        }
    }

    @Observable final class Route {
        var phase = LaunchReveal.Phase.waiting
        var scene = ScenePhase.active
    }

    private struct TestRoot: View {
        let route: Route
        var body: some View {
            ZStack {
                Color.green
                LaunchReveal(phase: route.phase)
            }.environment(\.scenePhase, route.scene)
        }
    }

    @MainActor func testLaunchClearsAndDoesNotReplayOnResumeOrAccountChange() async throws {
        let route = Route()
        let window = try host(TestRoot(route: route))
        defer { window.isHidden = true; window.rootViewController = nil }
        try await Task.sleep(for: .milliseconds(100))
        let clear = try XCTUnwrap(snapshot(window, scale: 1).pngData())
        route.phase = .ready
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertFalse(snapshot(window, scale: 1).pngData() == clear)
        try await Task.sleep(for: .milliseconds(1150))
        XCTAssertTrue(snapshot(window, scale: 1).pngData() == clear)
        route.scene = .background
        route.phase = .waiting
        try await Task.sleep(for: .milliseconds(100))
        route.scene = .active
        route.phase = .ready
        try await Task.sleep(for: .milliseconds(130))
        XCTAssertTrue(snapshot(window, scale: 1).pngData() == clear)
    }

    @MainActor func testRecoveryAndBackgroundInterruptTheRevealImmediately() async throws {
        for background in [true, false] {
            let route = Route()
            let window = try host(TestRoot(route: route))
            defer { window.isHidden = true; window.rootViewController = nil }
            try await Task.sleep(for: .milliseconds(100))
            let clear = try XCTUnwrap(snapshot(window, scale: 1).pngData())
            route.phase = .ready
            try await Task.sleep(for: .milliseconds(100))
            if background { route.scene = .background } else { route.phase = .bypass }
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertTrue(snapshot(window, scale: 1).pngData() == clear)
            route.scene = .active
            route.phase = .ready
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertTrue(snapshot(window, scale: 1).pngData() == clear)
        }
    }

    // Measure the rendered letters, so a change to either layer cannot reintroduce a zoom.
    private func checkFixedWordmark(_ image: UIImage, frame: Int) throws {
        let w = 393, h = 852
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        bitmap.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        var left = w, right = 0, bottom = h, top = 0
        for y in 0..<h {
            for x in 0..<w where pixels[y * w + x] > 28 {
                left = min(left, x)
                right = max(right, x)
                bottom = min(bottom, y)
                top = max(top, y)
            }
        }
        XCTAssertEqual(left, 134, accuracy: 2, "Left edge at frame \(frame)")
        XCTAssertEqual(right, 258, accuracy: 2, "Right edge at frame \(frame)")
        XCTAssertEqual(bottom, 414, accuracy: 2, "Bottom edge at frame \(frame)")
        XCTAssertEqual(top, 437, accuracy: 2, "Top edge at frame \(frame)")
    }

    // Sample the native reveal at exact intervals to inspect the handoff even on a busy simulator.
    @MainActor func testLaunchFramesOverHome() async throws {
        let focus = IdleZapHome.Selection(id: UUID(), name: "Focus", hasTargets: true)
        let sleep = IdleZapHome.Selection(id: UUID(), name: "Sleep", hasTargets: true)
        let home = MainTabs(selection: .constant(.home), settings: {}) {
            IdleZapHome(authorized: true, modes: [focus, sleep], selectedID: sleep.id,
                        selectMode: { _ in }, chooseMode: {}, createMode: {}, scan: {},
                        startWithoutScan: {}, selectApps: { _ in })
        } schedule: { Color.clear } timeline: { Color.clear }
        let window = try host(home)
        defer { window.isHidden = true; window.rootViewController = nil }
        try await Task.sleep(for: .milliseconds(600))
        let background = snapshot(window, scale: 2)
        for i in 0...60 {
            let view = ZStack {
                Image(uiImage: background)
                LaunchSurface(progress: Double(i) / 60)
            }.frame(width: 393, height: 852)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.uiImage)
            if i <= 42 { try checkFixedWordmark(image, frame: i) }
            let attachment = XCTAttachment(image: image, quality: .original)
            attachment.name = String(format: "launch-%02d", i)
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }
    #endif
}
