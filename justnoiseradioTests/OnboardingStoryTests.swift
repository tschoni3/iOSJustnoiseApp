import FamilyControls
import SwiftUI
import XCTest
@testable import justnoiseradio

final class OnboardingStoryTests: XCTestCase {
    func testSharedExampleAndModeDefaults() throws {
        struct Example: Decodable {
            struct Refined: Decodable {
                struct Input: Decodable {
                    let hours, targetMinutes, phoneMonths, recoveredMonths: Int
                }
                let screens: [String]
                let examples: [Input]
            }
            let schemaVersion, years, wakingHoursPerDay, months: Int
            let iosRefined: Refined
            let initialMode: String
            let presets: [String]
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let example = try JSONDecoder().decode(Example.self, from: Data(contentsOf:
            root.appendingPathComponent("product/behavior/onboarding.v1.json")))
        XCTAssertEqual(example.schemaVersion, 1)
        XCTAssertEqual(JNStoryMath.years, example.years)
        XCTAssertEqual(JNStoryMath.wakingHours, example.wakingHoursPerDay)
        XCTAssertEqual(JNStoryMath.months, example.months)
        XCTAssertEqual(JNStoryMath.sleepingDots, 280)
        XCTAssertEqual(JNStoryPage.allCases.map(\.rawValue), example.iosRefined.screens)
        XCTAssertFalse(example.iosRefined.examples.isEmpty)
        for input in example.iosRefined.examples {
            let model = try XCTUnwrap(JNStoryMath(hours: input.hours))
            XCTAssertEqual(model.targetMinutes, input.targetMinutes)
            XCTAssertEqual(model.phoneDots, input.phoneMonths)
            XCTAssertEqual(model.recoveredDots, input.recoveredMonths)
        }
        XCTAssertEqual(JNOnboarding.initialMode, example.initialMode)
        XCTAssertEqual(JNOnboarding.presets, example.presets)
    }

    func testEveryDailyEstimateUsesTheSameCalendarMonthsAsTheGrid() throws {
        for invalid in [-1, 0, 17] { XCTAssertNil(JNStoryMath(hours: invalid)) }
        let phone = ["nearly 3 years", "nearly 6 years", "nearly 9 years", "about 12 years",
                     "about 15 years", "about 18 years", "about 20 years", "about 23 years",
                     "about 26 years", "about 29 years", "about 32 years", "35 years",
                     "nearly 38 years", "nearly 41 years", "nearly 44 years", "about 47 years"]
        for hours in 1...16 {
            let model = try XCTUnwrap(JNStoryMath(hours: hours))
            let saved = hours == 1 ? 30 : hours / 2 * 60
            XCTAssertEqual(model.extraMinutes, saved)
            XCTAssertEqual(model.targetMinutes + saved, hours * 60)
            XCTAssertEqual(model.phoneDots, hours * 35)
            XCTAssertEqual(model.recoveredDots, hours == 1 ? 18 : (hours / 2) * 35)
            XCTAssertEqual(JNStoryMath.estimate(months: model.phoneDots), phone[hours - 1])
            let recovered = hours == 1 ? "about 18 months" : phone[hours / 2 - 1]
            XCTAssertEqual(JNStoryMath.estimate(months: model.recoveredDots), recovered)
        }
    }

    func testGuideFollowsCommittedBlockingAndStaysClosedAfterEnding() throws {
        struct Example: Decodable {
            struct Step: Decodable {
                let phase, next: String
                let blocked: Bool
            }
            let firstSessionGuide: [Step]
        }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let example = try JSONDecoder().decode(Example.self, from: Data(contentsOf:
            root.appendingPathComponent("product/behavior/onboarding.v1.json")))
        XCTAssertEqual(example.firstSessionGuide.count, 6)
        for step in example.firstSessionGuide {
            let phase = try XCTUnwrap(FirstZapPhase(rawValue: step.phase))
            XCTAssertEqual(phase.updated(blocked: step.blocked).rawValue, step.next)
        }

        // Cancel start, start, cancel end, end immediately, then use Home for a new session.
        var phase = FirstZapPhase.ready
        let actual = [false, true, true, false, true, false].map { blocked in
            phase = phase.updated(blocked: blocked)
            return phase
        }
        XCTAssertEqual(actual, [.ready, .active, .active, .closed, .closed, .closed])
    }

    @MainActor
    func testFirstSessionClock() {
        XCTAssertEqual(FirstZapGuide.clock(0), "00:00")
        XCTAssertEqual(FirstZapGuide.clock(7.9), "00:07")
        XCTAssertEqual(FirstZapGuide.clock(61), "01:01")
        XCTAssertEqual(FirstZapGuide.clock(3599.8), "59:59")
        XCTAssertEqual(FirstZapGuide.clock(3600), "01:00:00")
    }

    func testTimeSlidesShareOneGridAndCarryColorsForward() throws {
        XCTAssertEqual(JNStoryPage.life.scene, JNStoryPage.reclaim.scene)
        XCTAssertNotEqual(JNStoryPage.reclaim.scene, JNStoryPage.ideas.scene)
        let model = try XCTUnwrap(JNStoryMath(hours: 5))
        var previous = JNTimeGrid(example: model, reclaim: false, elapsed: 0)
        for reclaim in [false, true] {
            XCTAssertEqual(previous, JNTimeGrid(example: model, reclaim: reclaim, elapsed: 0))
            for tick in 1...(reclaim ? 138 : 435) {
                let grid = JNTimeGrid(example: model, reclaim: reclaim, elapsed: Double(tick) / 60)
                XCTAssertGreaterThanOrEqual(grid.settling, previous.settling)
                XCTAssertGreaterThanOrEqual(grid.sleep, previous.sleep)
                XCTAssertGreaterThanOrEqual(grid.phone, previous.phone)
                XCTAssertGreaterThanOrEqual(grid.recovered, previous.recovered)
                XCTAssertLessThanOrEqual(grid.recovered, grid.phone)
                previous = grid
            }
            XCTAssertEqual(previous.phone, 175)
            XCTAssertEqual(previous.recovered, reclaim ? 70 : 0)
        }
    }

    func testSleepStaysReadableBeforeAnyPhoneDotsAppear() throws {
        let model = try XCTUnwrap(JNStoryMath(hours: 5))
        typealias Timing = JNTimeGrid.Timing
        let fullyDimmed = Timing.dimStart + Timing.dimDuration
        XCTAssertLessThan(Timing.sleepCaption, Timing.dimStart)
        XCTAssertGreaterThanOrEqual(Timing.sleepFade - fullyDimmed, 2.99)
        let sleep = JNTimeGrid(example: model, reclaim: false, elapsed: fullyDimmed)
        XCTAssertEqual(sleep.sleep, 1, accuracy: 0.0001)
        XCTAssertEqual(sleep.phone, 0)
        XCTAssertEqual(JNTimeGrid(example: model, reclaim: false, elapsed: Timing.phoneStart), sleep)
        XCTAssertEqual(JNTimeGrid(example: model, reclaim: false, elapsed: Timing.action).phone, model.phoneDots)
    }

    func testIntroBackAndForwardBoundaries() {
        var story = JNStoryProgress()
        XCTAssertNil(story.previous)
        story.advance()
        XCTAssertEqual(story.page, .hours)
        story.advance()
        XCTAssertEqual(story.page, .hours, "An empty estimate needs an explicit skip")
        story.hours = 5
        for expected in [JNStoryPage.life, .reclaim, .ideas, .meet, .meet] {
            story.advance()
            XCTAssertEqual(story.page, expected)
            XCTAssertFalse(story.returning)
        }
        for expected in [JNStoryPage.ideas, .reclaim, .life, .hours, .hook] {
            story.back()
            XCTAssertEqual(story.page, expected)
            XCTAssertTrue(story.returning)
            XCTAssertEqual(story.hours, 5)
        }
        story.advance()
        XCTAssertFalse(story.returning)
    }

    func testSkippingIntroAndSkippingHoursHaveDifferentBackPaths() {
        var story = JNStoryProgress()
        story.skip()
        XCTAssertEqual(story.page, .meet)
        story.back()
        XCTAssertEqual(story.page, .hook)
        story.advance()
        story.hours = 7
        story.skip()
        XCTAssertNil(story.example)
        XCTAssertEqual(story.page, .ideas)
        story.advance()
        XCTAssertEqual(story.page, .meet)
        story.back()
        XCTAssertEqual(story.page, .ideas)
        story.back()
        XCTAssertEqual(story.page, .hours)
    }

    @MainActor
    func testOnboardingMediaIsBundled() throws {
        XCTAssertNotNil(UIImage(named: "jn_intro_apps"))
        let wordmark = try XCTUnwrap(UIImage(named: "jn_intro_logo"))
        XCTAssertEqual(wordmark.renderingMode, .alwaysTemplate)
        XCTAssertEqual(wordmark.size.width / wordmark.size.height, 397.0 / 79.0, accuracy: 0.01)
        XCTAssertNotNil(UIImage(named: "jn_meet_still"))
        XCTAssertNotNil(Bundle.main.url(forResource: "jn_meet_loop", withExtension: "mp4"))
        XCTAssertNotNil(UIImage(named: "zap_button"))
        let meshURL = try XCTUnwrap(Bundle.main.url(forResource: "HomeZap", withExtension: "bin"))
        let mesh = try Data(contentsOf: meshURL)
        XCTAssertEqual(mesh.count, 4 + 3656 * 16 + 4262 * 6)
        XCTAssertEqual(mesh.prefix(4), Data([0x48, 0x0e, 0, 0])) // 3,656 packed vertices
    }

    private final class StoryPosition: ObservableObject {
        @Published var story = JNStoryProgress()
    }

    private struct StoryHost: View {
        @ObservedObject var position: StoryPosition
        var body: some View {
            JNStoryScreen(story: $position.story, setup: {})
                .preferredColorScheme(.dark)
                // This host is a secondary window; it must exercise the live timelines.
                .environment(\.scenePhase, .active)
        }
    }

    @MainActor
    @discardableResult
    private func capture(_ view: UIView, name: String) throws -> UIImage {
        view.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(view.bounds.width, 320)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            XCTAssertTrue(view.drawHierarchy(in: view.bounds, afterScreenUpdates: true), name)
        }
        let shot = XCTAttachment(image: image, quality: .original)
        shot.name = "onboarding-" + name
        shot.lifetime = .keepAlways
        add(shot)
        if name == "life" || name == "reclaim" {
            try checkGridColors(image, reclaim: name == "reclaim")
        }
        return image
    }

    // Sample an empty patch below the grid while the dots and caption are still.
    // Neither a static tile nor a one-off transition should pass this check.
    private func grainSamples(_ image: UIImage) throws -> [UInt8] {
        let cg = try XCTUnwrap(image.cgImage)
        let patch = try XCTUnwrap(cg.cropping(to: CGRect(x: 24, y: cg.height * 3 / 4, width: 80, height: 80)))
        let context = try XCTUnwrap(CGContext(data: nil, width: 80, height: 80, bitsPerComponent: 8,
            bytesPerRow: 80, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
        context.draw(patch, in: CGRect(x: 0, y: 0, width: 80, height: 80))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: pixels, count: 80 * 80))
    }

    // Sample the outer columns of the grid, away from the colored headlines.
    // A successful hierarchy capture alone can miss an empty Canvas.
    private func checkGridColors(_ image: UIImage, reclaim: Bool) throws {
        let width = 196, height = 422
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        var red = 0, green = 0
        for y in (height / 4)..<(3 * height / 4) {
            for x in 0..<width where x < width / 4 || x >= 3 * width / 4 {
                let i = (width * y + x) * 4
                let r = Int(pixels[i]), g = Int(pixels[i + 1])
                if r > 115 && r - g > 40 { red += 1 }
                if g > 115 && g - r > 40 { green += 1 }
            }
        }
        XCTAssertGreaterThan(red, 35, "Missing phone dots")
        if reclaim { XCTAssertGreaterThan(green, 25, "Missing recovered dots") }
        else { XCTAssertEqual(green, 0) }
    }

    @MainActor
    func testFirstRunPresentation() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let nfc = NFCViewModel()
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        defer { window.isHidden = true; window.rootViewController = nil }
        let position = StoryPosition()
        let story = UIHostingController(rootView: StoryHost(position: position))
        story.overrideUserInterfaceStyle = .dark
        window.rootViewController = story
        window.isHidden = false
        let steps: [(JNStoryPage, Double)] = [
            (.hook, 3.2), (.hours, 1.5), (.life, JNTimeGrid.Timing.action + 0.6),
            (.reclaim, 2.3), (.ideas, 2), (.meet, 1.8)
        ]
        for (page, delay) in steps {
            if page != .hook { position.story.advance() }
            XCTAssertEqual(position.story.page, page)
            if page == .hours { position.story.hours = 5 }
            var elapsed = 0.0
            if page == .life && !UIAccessibility.isReduceMotionEnabled && !UIAccessibility.isVoiceOverRunning {
                try await Task.sleep(for: .seconds(2.8))
                let first = try grainSamples(capture(story.view, name: "sleep"))
                try await Task.sleep(for: .seconds(1.3))
                let next = try grainSamples(capture(story.view, name: "sleep-held"))
                let changes = zip(first, next).map { abs(Int($0) - Int($1)) }
                let meanChange = Double(changes.reduce(0, +)) / Double(changes.count)
                XCTAssertGreaterThan(meanChange, 0.1, "The background grain should keep moving")
                XCTAssertLessThan(meanChange, 2.4, "Keep grain changes subtle behind the grid")
                elapsed = 4.1
            } else if page == .reclaim {
                try await Task.sleep(for: .milliseconds(300))
                try capture(story.view, name: "life-to-reclaim")
                elapsed = 0.3
            }
            try await Task.sleep(for: .seconds(delay + 0.15 - elapsed))
            try capture(story.view, name: page.rawValue)
            if page == .ideas && !UIAccessibility.isReduceMotionEnabled && !UIAccessibility.isVoiceOverRunning {
                try await Task.sleep(for: .seconds(2.6))
                XCTAssertEqual(position.story.idea, 1)
                try capture(story.view, name: "next-idea")
            }
        }

        let screens: [(String, AnyView)] = [
            ("mode", AnyView(FirstModeSetupView())),
            ("apps", AnyView(FirstModeAppsPage(selection: .constant(FamilyActivitySelection()),
                                              blocked: false, back: {}, choose: {}, save: {}) { EmptyView() })),
            ("pair", AnyView(NFCActivationView())),
            ("account", AnyView(SignInView(isInitialSetup: true).environmentObject(SupabaseManager.shared))),
            ("ready", AnyView(FirstZapGuide(phase: .ready, scan: {}, close: {}))),
            ("active", AnyView(FirstZapGuide(phase: .active, elapsed: 7, scan: {}, close: {})))
        ]
        for (name, screen) in screens {
            let root = screen.environmentObject(nfc)
                .environment(\.colorScheme, .dark)
            let controller = UIHostingController(rootView: root)
            controller.overrideUserInterfaceStyle = .dark
            window.rootViewController = controller
            window.isHidden = false
            try await Task.sleep(for: .seconds(1.65))
            try capture(controller.view, name: name)
        }
    }
}
