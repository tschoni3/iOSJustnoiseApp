import CoreHaptics
import SwiftUI
import simd
import XCTest
@testable import justnoiseradio

final class OnboardingStoryTests: XCTestCase {
    func testMeetZapCalibratesToTheCurrentGripAndIgnoresTwistAndTremor() {
        let upright = simd_quatd(angle: .pi / 2, axis: [1, 0, 0])
        var pose = MeetZapTilt()
        pose.update(upright)
        for _ in 0..<30 {
            pose.update(upright * simd_quatd(angle: 0.3, axis: [0, 0, 1]))
            pose.update(upright * simd_quatd(angle: 0.004, axis: [1, 0, 0]))
        }
        XCTAssertEqual(pose.offset, .zero)
        let turn = upright * simd_quatd(angle: 0.25, axis: [0, 1, 0])
        pose.update(turn)
        let first = pose.offset.width
        XCTAssertGreaterThan(first, 0)
        for _ in 0..<30 { pose.update(turn) }
        XCTAssertGreaterThan(pose.offset.width, first)
        XCTAssertEqual(pose.offset.height, 0, accuracy: 0.001)
        for _ in 0..<30 { pose.update(upright) }
        XCTAssertEqual(pose.offset, .zero)
        var resumed = MeetZapTilt()
        resumed.update(turn)
        XCTAssertEqual(resumed.offset, .zero)
    }

    func testMeetZapBoundsDiagonalTravelAndReversesBothAxes() {
        var pose = MeetZapTilt()
        pose.update(simd_quatd(angle: 0, axis: [1, 0, 0]))
        for sign in [1.0, -1.0] {
            let tilt = simd_quatd(angle: sign, axis: simd_normalize(SIMD3<Double>(1, 1, 0)))
            for _ in 0..<35 {
                pose.update(tilt)
                XCTAssertLessThanOrEqual(hypot(pose.offset.width, pose.offset.height), 1.00001)
            }
            XCTAssertEqual(pose.offset.width, sign / sqrt(2), accuracy: 0.005)
            XCTAssertEqual(pose.offset.height, sign / sqrt(2), accuracy: 0.005)
        }
    }

    @MainActor
    func testMeetZapRendersSimulatedTiltsAndNeutralPose() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let tint = ZapSwarm.tint
        let motion = MeetZapMotion()
        let view = ZStack {
            JNStoryAtmosphere(page: .meet, tint: tint, motion: motion)
            MeetZapDisc(tint: tint, motion: motion, isPaired: false, activate: {
                XCTFail("Tilting Zap must never start the scanner")
            })
            .frame(width: 342, height: 342)
        }
        .environment(\.scenePhase, .inactive) // Hold the dot pattern still between samples.
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        try await Task.sleep(for: .milliseconds(500))
        for (name, x) in [("left", -0.8), ("right", 0.8), ("center", 0.0)] {
            motion.tilt = CGSize(width: x, height: x * 0.75)
            try await Task.sleep(for: .milliseconds(165))
            try capture(host.view, name: "tilt-" + name)
        }
    }

    func testSharedExampleAndModeDefaults() throws {
        struct Example: Decodable {
            struct Refined: Decodable {
                struct Input: Decodable {
                    let hours, targetMinutes, phoneMonths, recoveredMonths: Int
                }
                let screens: [String]
                let afterMeet: [String]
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
        XCTAssertEqual(example.iosRefined.afterMeet, [
            "screenTime", "pair", "connected", "signInIfNeeded", "chooseApps", "startWithZap", "activeGuide",
            "endWithZap", "home"
        ])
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

        XCTAssertEqual(FirstZapPhase.ready.updated(blocked: true, manual: false), .closed)
        XCTAssertEqual(FirstZapPhase.ready.updated(blocked: true, manual: true), .active)
        // Cancel start, start, cancel end, end immediately, then use Home for a new session.
        var phase = FirstZapPhase.ready
        let actual = [false, true, true, false, true, false].map { blocked in
            phase = phase.updated(blocked: blocked)
            return phase
        }
        XCTAssertEqual(actual, [.ready, .active, .active, .closed, .closed, .closed])
    }

    // Exercise the post-read transition without touching a device's actual Screen Time shields.
    private final class SimulatedStopModel: NFCViewModel {
        @MainActor override func unblockApplications() {
            isAppsBlocked = false
        }
    }

    @MainActor
    func testGuidedStopPresentation() async throws {
        let suite = "FirstZapUI.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID().uuidString
        let guide = FirstZapSession(defaults: defaults)
        defaults.set(true, forKey: JNOnboarding.pendingKey)
        defaults.set(true, forKey: "hasCompletedCoachMarks")
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(id, forKey: SharedKeys.activeSessionIdKey)
        defaults.set(Date().addingTimeInterval(-1_801), forKey: SharedKeys.sessionStartKey)
        guide.started(id: id)
        let model = SimulatedStopModel()
        model.restoreBlockingState(from: defaults)
        model.lastLocalModeChangeAt = .distantFuture // Do not mirror the real app group in this fixture.
        let auth = AuthSessionStore(source: .init(events: AsyncStream { $0.finish() }))
        let root = ContentView(firstZapSession: guide)
            .environmentObject(model as NFCViewModel).environmentObject(auth)
            .defaultAppStorage(defaults).preferredColorScheme(.dark)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let host = UIHostingController(rootView: root)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil; model.quiesceForAccountDeletion() }
        try await Task.sleep(for: .seconds(1.35))
        func tabs(in parent: UIViewController) -> UITabBarController? {
            if let tabs = parent as? UITabBarController { return tabs }
            for child in parent.children {
                if let found = tabs(in: child) { return found }
            }
            return nil
        }
        let home = tabs(in: host)
        try capture(window, name: "exit-before")
        model.toggleAppBlocking()
        // Never block the transition on PNG attachment encoding.
        var frames: [(Int, UIImage)] = []
        let start = Date()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        for ms in [0, 60, 140, 240, 380, 600] {
            let delay = start.addingTimeInterval(Double(ms) / 1000).timeIntervalSinceNow
            try await Task.sleep(for: .seconds(max(delay, 0.016)))
            let image = renderer.image { _ in
                XCTAssertTrue(window.drawHierarchy(in: window.bounds, afterScreenUpdates: true))
            }
            frames.append((ms, image))
        }
        for (ms, image) in frames {
            let shot = XCTAttachment(image: image, quality: .original)
            shot.name = "onboarding-exit-\(ms)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertNotNil(home, "Idle Home should be ready underneath the timer")
        XCTAssertTrue(home === tabs(in: host), "Ending the guide must not replace the Home tab hierarchy")
        XCTAssertFalse(defaults.bool(forKey: JNOnboarding.pendingKey))
        XCTAssertNil(host.presentedViewController)
    }

    @MainActor
    func testGuidedSessionResumesThroughCanceledScanAndFinishesExactlyOnce() throws {
        let suite = "FirstZap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID().uuidString
        defaults.set(true, forKey: JNOnboarding.pendingKey)
        defaults.set(true, forKey: SharedKeys.isAppsBlockedKey)
        defaults.set(id, forKey: SharedKeys.activeSessionIdKey)
        defaults.set(Date().addingTimeInterval(-1_800), forKey: SharedKeys.sessionStartKey)
        FirstZapSession(defaults: defaults).started(id: id)
        XCTAssertTrue(defaults.bool(forKey: JNOnboarding.pendingKey))

        let restored = SimulatedStopModel()
        restored.restoreBlockingState(from: defaults)
        defer { restored.quiesceForAccountDeletion() }
        let guide = FirstZapSession(defaults: defaults)
        XCTAssertTrue(guide.resume(runningID: restored.currentSessionId))
        XCTAssertEqual(FirstZapPhase.active.updated(blocked: restored.isAppsBlocked), .active)
        XCTAssertNil(restored.consumeScannedStopID())
        XCTAssertTrue(defaults.bool(forKey: JNOnboarding.pendingKey))

        restored.toggleAppBlocking()
        XCTAssertFalse(restored.isAppsBlocked)
        let scannedID = try XCTUnwrap(restored.consumeScannedStopID())
        XCTAssertEqual(scannedID, id)
        XCTAssertNil(restored.consumeScannedStopID())
        XCTAssertTrue(guide.ended(scannedID: scannedID, review: false))
        XCTAssertFalse(defaults.bool(forKey: JNOnboarding.pendingKey))
        XCTAssertFalse(guide.resume(runningID: id))
        XCTAssertFalse(guide.ended(scannedID: id, review: false))
        XCTAssertFalse(guide.ended(scannedID: UUID().uuidString, review: false))
    }

    func testHomeStartAfterClosingReadyGuideCanFinishOnlyTheSavedMode() throws {
        let suite = "FirstZap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: JNOnboarding.pendingKey)
        let focus = Mode(name: "Focus")
        let guide = FirstZapSession(defaults: defaults)
        guide.ready(mode: focus)
        XCTAssertTrue(LocalAccountDataCleaner.accountOwnedStandardDefaultsKeys.contains(FirstZapSession.modeKey))

        let phase = FirstZapPhase.closed.updated(blocked: true, manual: true)
        XCTAssertEqual(phase, .closed)
        guide.observeStart(id: nil, mode: focus, phase: phase)
        XCTAssertFalse(guide.ended(scannedID: nil, review: false))
        guide.observeStart(id: "other", mode: Mode(name: "Focus"), phase: phase)
        XCTAssertFalse(guide.ended(scannedID: "other", review: false))
        guide.observeStart(id: "emergency", mode: focus, phase: phase)
        XCTAssertFalse(guide.ended(scannedID: nil, review: false))

        let review = try XCTUnwrap(FirstFocusSetup(modes: [focus], selected: focus, review: true)).draft
        guide.ready(mode: review)
        guide.observeStart(id: "replay", mode: review, phase: .active)
        XCTAssertTrue(guide.ended(scannedID: "replay", review: true))
        XCTAssertEqual(guide.pendingModeID, focus.id)

        let reopened = FirstZapSession(defaults: defaults)
        reopened.observeStart(id: "manual", mode: focus, phase: phase)
        let resumed = FirstZapSession(defaults: defaults)
        XCTAssertTrue(resumed.resume(runningID: "manual"))
        XCTAssertTrue(resumed.ended(scannedID: "manual", review: false))
        XCTAssertFalse(defaults.bool(forKey: JNOnboarding.pendingKey))
        XCTAssertNil(defaults.object(forKey: FirstZapSession.modeKey))
        resumed.observeStart(id: "later", mode: focus, phase: .closed)
        XCTAssertFalse(resumed.ended(scannedID: "later", review: false))
    }

    func testGuideEndActionWaitsForAccidentalStopGuard() {
        XCTAssertTrue(FirstZapPhase.ready.allowsScan(elapsed: 0))
        XCTAssertFalse(FirstZapPhase.active.allowsScan(elapsed: 0))
        XCTAssertTrue(FirstZapPhase.active.allowsScan(elapsed: 0, hasSessionClock: false))
        XCTAssertFalse(FirstZapPhase.active.allowsScan(elapsed: 2.99))
        XCTAssertTrue(FirstZapPhase.active.allowsScan(elapsed: 3))
        XCTAssertFalse(FirstZapPhase.closed.allowsScan(elapsed: 3))
    }

    func testUnrelatedAndInterruptedSessionsCannotFinishSetup() throws {
        let suite = "FirstZap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: JNOnboarding.pendingKey)
        let guide = FirstZapSession(defaults: defaults)
        XCTAssertTrue(LocalAccountDataCleaner.accountOwnedStandardDefaultsKeys.contains(FirstZapSession.key))
        for otherID: String? in [nil, "later-session"] {
            guide.started(id: "first")
            XCTAssertFalse(guide.resume(runningID: otherID))
            XCTAssertFalse(guide.resume(runningID: "first"))
            guide.started(id: "first")
            XCTAssertFalse(guide.ended(scannedID: otherID, review: false))
            XCTAssertFalse(guide.ended(scannedID: "first", review: false))
            XCTAssertTrue(defaults.bool(forKey: JNOnboarding.pendingKey))
        }
    }

    func testReviewEndReturnsHomeWithoutChangingSetupPreferences() throws {
        let suite = "FirstZap.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let guide = FirstZapSession(defaults: defaults)
        let focus = Mode(name: "Focus")
        let preview = try XCTUnwrap(FirstFocusSetup(modes: [focus], selected: focus, review: true)).draft
        let real = try XCTUnwrap(FirstFocusSetup(modes: [focus, preview], selected: preview))
        XCTAssertEqual(real.draft.id, focus.id)
        XCTAssertFalse(FirstFocusSetup.isReviewMode(Mode(name: preview.name)))
        for pending: Bool? in [nil, false, true] {
            defaults.set(pending, forKey: JNOnboarding.pendingKey)
            guide.started(id: "review")
            XCTAssertTrue(guide.resume(runningID: "review"))
            XCTAssertTrue(guide.ended(scannedID: "review", review: FirstFocusSetup.isReviewMode(preview)))
            XCTAssertEqual(defaults.object(forKey: JNOnboarding.pendingKey) as? Bool, pending)
            XCTAssertNil(defaults.object(forKey: FirstZapSession.key))
        }
    }

    @MainActor
    func testFirstSessionUsesCompactClockAndDottedFont() {
        XCTAssertNotNil(UIFont(name: "Doto-Black", size: 104))
        XCTAssertEqual(FirstZapGuide.clock(-1), "00:00")
        XCTAssertEqual(FirstZapGuide.clock(7.9), "00:07")
        XCTAssertEqual(FirstZapGuide.clock(61), "01:01")
        XCTAssertEqual(FirstZapGuide.clock(3599.8), "59:59")
        XCTAssertEqual(FirstZapGuide.clock(3600), "01:00:00")
    }

    func testConnectionPulseOnlyRunsOnceAfterFreshPairing() {
        let now = Date(timeIntervalSinceReferenceDate: 100)
        var timing = ZapConnectionTiming()
        timing.begin(freshScan: false, at: now)
        timing.pulse(at: now.addingTimeInterval(1), reduced: false)
        XCTAssertNil(timing.start)
        XCTAssertFalse(timing.didPulse)

        timing.begin(freshScan: true, at: now)
        timing.pulse(at: now.addingTimeInterval(0.3), reduced: false)
        XCTAssertFalse(timing.didPulse)
        XCTAssertEqual(ZapConnectionTiming.glow(at: 0.3), 0)
        XCTAssertTrue(timing.pulse(at: now.addingTimeInterval(0.8), reduced: false))
        XCTAssertFalse(timing.pulse(at: now.addingTimeInterval(0.83), reduced: false))
        XCTAssertTrue(timing.didPulse)
        XCTAssertGreaterThan(ZapConnectionTiming.glow(at: 0.8), 0)
        XCTAssertEqual(ZapConnectionTiming.glow(at: 0.80), 1, accuracy: 0.001)
        timing.begin(freshScan: true, at: now.addingTimeInterval(1.2))
        XCTAssertEqual(timing.start, now, "Foregrounding must not restart the pulse")
        XCTAssertTrue(timing.didPulse)
        XCTAssertEqual(ZapConnectionTiming.glow(at: ZapConnectionTiming.duration), 0)
    }

    func testInterruptedPairingDoesNotVibrateLater() {
        var timing = ZapConnectionTiming()
        let now = Date()
        timing.begin(freshScan: true, at: now)
        XCTAssertFalse(timing.pulse(at: now.addingTimeInterval(1.3), reduced: false))
        timing.pulse(at: now.addingTimeInterval(15), reduced: false)
        XCTAssertFalse(timing.didPulse)
    }

    @MainActor
    func testConnectionVibrationTracksTheGlowUntilItFades() throws {
        let curve = ZapGlowHaptic.intensityCurve(elapsed: 0)
        XCTAssertEqual(curve.parameterID, .hapticIntensityControl)
        let points = curve.controlPoints
        XCTAssertEqual(points.first?.value, 0)
        XCTAssertEqual(points.last?.value, 0)
        XCTAssertEqual(try XCTUnwrap(points.last).relativeTime, 1.02, accuracy: 0.0001)
        for (time, intensity) in [(0.04, 0.5), (0.08, 1.0), (0.55, 0.5)] {
            let point = try XCTUnwrap(points.first { abs($0.relativeTime - time) < 0.0001 })
            XCTAssertEqual(Double(point.value), intensity, accuracy: 0.0001)
        }
        let pattern = try ZapGlowHaptic.pattern(elapsed: 0)
        XCTAssertEqual(pattern.duration, 1.02, accuracy: 0.0001)
    }

    @MainActor
    func testLateVibrationStartsAtCurrentBrightnessAndEndsOnTime() throws {
        for elapsed in [0.002, 0.04, 0.085, 0.17] {
            let points = ZapGlowHaptic.intensityCurve(elapsed: elapsed).controlPoints
            XCTAssertEqual(points.first?.relativeTime, 0)
            for (a, b) in zip(points, points.dropFirst()) { XCTAssertLessThan(a.relativeTime, b.relativeTime) }
            for point in points {
                let t = ZapConnectionTiming.burst + elapsed + point.relativeTime
                XCTAssertEqual(Double(point.value), ZapConnectionTiming.glow(at: t), accuracy: 0.0001)
            }
            let pattern = try ZapGlowHaptic.pattern(elapsed: elapsed)
            XCTAssertEqual(pattern.duration + elapsed, 1.02, accuracy: 0.0001)
        }
    }

    func testZapParticlesDriftIndependentlyAndClearTheRimBeforeTheGlow() {
        let start = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let atScan = ZapPulse(date: start, start: start)
        let atHit = ZapPulse(date: start.addingTimeInterval(ZapConnectionTiming.burst), start: start)
        XCTAssertEqual(atScan.drawIn, 0)
        XCTAssertEqual(atHit.drawIn, 1)
        XCTAssertEqual(StoryLights.field.count, 620)

        var speeds = Set<Int>()
        for seed in StoryLights.field {
            let time = start.timeIntervalSinceReferenceDate
            let idle = ZapSwarm.Light(seed, time: time, pull: 0)
            let first = ZapSwarm.Light(seed, time: time, pull: atScan.drawIn)
            XCTAssertEqual(idle.center, first.center)
            XCTAssertEqual(idle.opacity, first.opacity)
            let radius = hypot(idle.center.x, idle.center.y)
            XCTAssertGreaterThan(radius, 95)
            XCTAssertLessThan(radius + idle.diameter / 2, 205)
            let next = ZapSwarm.Light(seed, time: time + 1, pull: 0)
            let turn = atan2(next.center.y, next.center.x) - atan2(idle.center.y, idle.center.x)
            speeds.insert(Int(100 * atan2(sin(turn), cos(turn))))
            let quiet = ZapSwarm.Light(seed, time: time + ZapConnectionTiming.burst, pull: atHit.drawIn)
            XCTAssertLessThan(hypot(quiet.center.x, quiet.center.y) + quiet.diameter / 2, 95)
            XCTAssertEqual(quiet.opacity, 0)
        }
        XCTAssertGreaterThan(speeds.count, 20)
        XCTAssertEqual(ZapPulse(date: start.addingTimeInterval(2), start: start).drawIn, 1)
    }

    func testOnePairingPulseSettlesBeforeSignIn() {
        let start = Date(timeIntervalSinceReferenceDate: 103)
        func frame(_ time: Double) -> ZapPulse {
            ZapPulse(date: start.addingTimeInterval(time), start: start)
        }
        XCTAssertEqual(frame(0).halo, 1)
        XCTAssertGreaterThan(frame(0.66).ambient, 0)
        XCTAssertEqual(frame(0.66).halo, 1)
        XCTAssertEqual(frame(0.8).glow, 1, accuracy: 0.001)
        XCTAssertGreaterThan(frame(0.91).waveOpacity, 0)
        XCTAssertEqual(frame(1.95).glow, 0)
        XCTAssertEqual(frame(1.95).waveOpacity, 0)
        XCTAssertEqual(frame(1.95).title, 1)
        XCTAssertEqual(frame(2.4).handoff, 0)
        XCTAssertGreaterThan(frame(2.4).halo, frame(3.0).halo)
        XCTAssertEqual(frame(3.4).handoff, 1, accuracy: 0.001)
        XCTAssertEqual(frame(3.4).halo, 0, accuracy: 0.001)
        var previous = frame(0)
        for tick in 1...540 {
            let current = frame(Double(tick) / 120)
            XCTAssertLessThanOrEqual(current.halo, previous.halo)
            if previous.time >= 1.95 {
                XCTAssertLessThanOrEqual(current.title, previous.title)
            }
            previous = current
        }
        XCTAssertEqual(previous.title, 0)
    }

    func testPairingUsesHapticsWithoutBundlingAConnectionSound() {
        XCTAssertNil(Bundle.main.url(forResource: "Zap-connected", withExtension: "wav"))
        var timing = ZapConnectionTiming()
        let start = Date(timeIntervalSinceReferenceDate: 103)
        timing.begin(freshScan: true, at: start)
        XCTAssertTrue(timing.pulse(at: start, reduced: true))
        XCTAssertFalse(timing.pulse(at: start.addingTimeInterval(ZapConnectionTiming.burst), reduced: false))
    }

    @MainActor
    func testActivationRequestsAccessBeforePairingAndWaitsForForeground() async {
        let action = ZapAccessRequest()
        var approved = false
        var requests = 0
        XCTAssertFalse(action.ready)
        XCTAssertFalse(action.requesting)
        await action.activateTapped(approved: { approved }, request: {
            XCTAssertTrue(action.requesting)
            requests += 1
            await action.activateTapped(approved: { false }, request: { XCTFail("Duplicate request") })
            XCTAssertFalse(action.consumeApproval(active: true, approved: false))
            approved = true
        })
        XCTAssertEqual(requests, 1)
        XCTAssertFalse(action.requesting)
        XCTAssertTrue(action.ready)
        XCTAssertFalse(action.consumeApproval(active: false, approved: true))
        XCTAssertTrue(action.consumeApproval(active: true, approved: true))
        XCTAssertFalse(action.consumeApproval(active: true, approved: true), "Do not scan twice")
    }

    @MainActor
    func testAccessDenialRetryCancellationAndExistingApproval() async {
        let action = ZapAccessRequest()
        var approved = false
        await action.activateTapped(approved: { approved }, request: { throw CancellationError() })
        XCTAssertTrue(action.needsHelp)
        XCTAssertFalse(action.consumeApproval(active: true, approved: false))
        await action.activateTapped(approved: { approved }, request: { approved = true })
        XCTAssertFalse(action.needsHelp)
        XCTAssertTrue(action.ready)
        action.cancel()
        XCTAssertFalse(action.consumeApproval(active: true, approved: true))
        await action.activateTapped(approved: { true }, request: { XCTFail("Already granted") })
        XCTAssertTrue(action.consumeApproval(active: true, approved: true))
        await action.activateTapped(approved: { true }, request: { XCTFail() })
        XCTAssertFalse(action.consumeApproval(active: true, approved: false), "Revoked before resuming")
        XCTAssertTrue(action.needsHelp)
    }

    @MainActor
    func testLeavingActivationDuringPromptCannotStartLateScan() async {
        let action = ZapAccessRequest()
        let task = Task { @MainActor in
            var approved = false
            await action.activateTapped(approved: { approved }, request: {
                withUnsafeCurrentTask { $0?.cancel() }
                approved = true
            })
        }
        await task.value
        XCTAssertFalse(action.requesting)
        XCTAssertFalse(action.ready)
        XCTAssertFalse(action.needsHelp)
    }

    @MainActor
    func testFirstSessionUsesHomeClock() {
        XCTAssertEqual(ZapTimerFont.clock(0), "0:00:00")
        XCTAssertEqual(ZapTimerFont.clock(7.9), "0:00:07")
        XCTAssertEqual(ZapTimerFont.clock(61), "0:01:01")
        XCTAssertEqual(ZapTimerFont.clock(3599.8), "0:59:59")
        XCTAssertEqual(ZapTimerFont.clock(3600), "1:00:00")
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
    func testLiveScanKeepsDriftingWhenInactiveAndStopsOnCancelOrBackground() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; window.rootViewController = nil }
        func page(scanning: Bool, phase: ScenePhase) -> some View {
            JNStoryScreen(story: .constant(.init(page: .meet)), isScanning: scanning, setup: {})
                .disabled(true) // The scanner and the help video both disable touches.
                .environment(\.scenePhase, phase)
        }
        func scanView(in view: UIView) -> ZapScanLightView? {
            if let scan = view as? ZapScanLightView { return scan }
            for child in view.subviews {
                if let scan = scanView(in: child) { return scan }
            }
            return nil
        }
        let host = UIHostingController(rootView: page(scanning: false, phase: .active))
        window.rootViewController = host
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        window.isHidden = false
        try await Task.sleep(for: .milliseconds(650))
        XCTAssertNil(scanView(in: host.view))
        host.rootView = page(scanning: true, phase: .active)
        try await Task.sleep(for: .milliseconds(350))
        let scan = try XCTUnwrap(scanView(in: host.view))
        host.rootView = page(scanning: true, phase: .inactive)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(scanView(in: host.view) === scan)
        let layers = try XCTUnwrap(scan.layer.sublayers)
        let orbits = layers.filter { $0.animation(forKey: "orbit") != nil }
        XCTAssertGreaterThan(Set(orbits.compactMap { $0.animation(forKey: "orbit")?.duration }).count, 1)
        XCTAssertTrue(layers.contains { $0.animation(forKey: "breath") != nil })
        let orbit = try XCTUnwrap(orbits.last)
        XCTAssertNotNil(orbit.contents)
        XCTAssertGreaterThan(orbit.bounds.width, 200)
        let before = try XCTUnwrap(orbit.presentation()?.transform.m12)
        try capture(host.view, name: "scan-inactive")
        try await Task.sleep(for: .milliseconds(400))
        let after = try XCTUnwrap(orbit.presentation()?.transform.m12)
        XCTAssertGreaterThan(abs(after - before), 0.01)
        try capture(host.view, name: "scan-inactive-later")
        host.rootView = page(scanning: false, phase: .inactive)
        try await Task.sleep(for: .milliseconds(450))
        XCTAssertNil(scanView(in: host.view))
        host.rootView = page(scanning: true, phase: .inactive)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertNotNil(scanView(in: host.view))
        host.rootView = page(scanning: true, phase: .background)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(scanView(in: host.view))
    }

    @MainActor
    func testOnboardingMediaIsBundled() throws {
        for retiredImage in ["jn_intro_apps", "jn_meet_still", "Justnoise_logo"] {
            XCTAssertNil(UIImage(named: retiredImage), retiredImage)
        }
        let wordmark = try XCTUnwrap(UIImage(named: "jn_intro_logo"))
        XCTAssertEqual(wordmark.renderingMode, .alwaysTemplate)
        XCTAssertEqual(wordmark.size.width / wordmark.size.height, 397.0 / 79.0, accuracy: 0.01)
        for guide in ["JN_onboarding_intro", "StrictModeTutorial", "StrictModeTutorial27"] {
            XCTAssertNotNil(Bundle.main.url(forResource: guide, withExtension: "mp4"), guide)
        }
        for retiredClip in ["JN_video1", "JN_video2", "JN_video3", "jn_meet_loop"] {
            XCTAssertNil(Bundle.main.url(forResource: retiredClip, withExtension: "mp4"), retiredClip)
        }
        XCTAssertNotNil(UIImage(named: "zap_button"))
        let meshURL = try XCTUnwrap(Bundle.main.url(forResource: "HomeZap", withExtension: "bin"))
        let mesh = try Data(contentsOf: meshURL)
        XCTAssertEqual(mesh.count, 4 + 3656 * 16 + 4262 * 6)
        XCTAssertEqual(mesh.prefix(4), Data([0x48, 0x0e, 0, 0])) // 3,656 packed vertices
    }

    private final class ListProbe: ObservableObject {
        @Published var selected: Set<String> = []
        var iconRenders = 0
    }

    // Test-only stand-ins for the system icons. iOS does not vend real app
    // tokens to this simulator, so count evaluations at the icon boundary.
    private struct SampleIcon: View, Equatable {
        let name: String
        var probe: ListProbe?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.name == rhs.name && lhs.probe === rhs.probe
        }

        var body: some View {
            let _ = probe?.iconRenders += 1
            let (symbol, tint): (String, Color) = switch name {
            case "Instagram": ("camera", .pink)
            case "YouTube": ("play.fill", .red)
            case "TikTok": ("music.note", .indigo)
            case "WhatsApp": ("phone.fill", .green)
            default: ("person.2.fill", .blue)
            }
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(tint)
        }
    }

    private struct ListProbePage: View {
        @ObservedObject var probe: ListProbe
        let apps: [SuggestedApp<String>]

        var body: some View {
            FirstModeAppsPage(suggestions: apps, selected: $probe.selected, categories: 0, sites: 0,
                              warning: .constant(nil), back: {}, choose: {}, save: {},
                              icon: { SampleIcon(name: $0, probe: probe) })
        }
    }

    @MainActor
    func testListSelectionChangesDoNotRebuildIcons() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let probe = ListProbe()
        let apps = ["Instagram", "YouTube", "TikTok"].map { SuggestedApp(id: $0, name: $0) }
        window.rootViewController = UIHostingController(rootView: ListProbePage(probe: probe, apps: apps))
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        try await Task.sleep(for: .seconds(1))
        let initialCount = probe.iconRenders
        XCTAssertGreaterThanOrEqual(initialCount, apps.count)
        for index in [0, 1, 0, 2] {
            apps[index].toggle(in: &probe.selected)
            try await Task.sleep(for: .milliseconds(95))
        }
        XCTAssertEqual(probe.selected, ["YouTube", "TikTok"])
        XCTAssertEqual(probe.iconRenders, initialCount)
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
    func testLifetimeQuestionAndMeetZapLayouts() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; window.rootViewController = nil }
        let cases: [(String, CGFloat, CGFloat, DynamicTypeSize)] = [
            ("compact", 375, 667, .large), ("standard", 393, 852, .large),
            ("larger-type", 390, 844, .accessibility2)
        ]
        for (name, width, height, size) in cases {
            let story = JNStoryScreen(story: .constant(.init(page: .life, hours: 5)), setup: {})
                .environment(\.dynamicTypeSize, size)
                .environment(\.scenePhase, .active)
            let controller = UIHostingController(rootView: story)
            controller.overrideUserInterfaceStyle = .dark
            window.rootViewController = controller
            window.frame = CGRect(x: 0, y: 0, width: width, height: height)
            window.isHidden = false
            try await Task.sleep(for: .milliseconds(850))
            try capture(controller.view, name: "question-" + name)
            controller.rootView = JNStoryScreen(story: .constant(.init(page: .meet)), setup: {})
                .environment(\.dynamicTypeSize, size)
                .environment(\.scenePhase, .active)
            try await Task.sleep(for: .seconds(1.3))
            try capture(controller.view, name: "meet-" + name)
        }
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

        // A successful scan now advances to sign-in without another permission step.
        let advanced = expectation(description: "Confirmation advances to sign-in")
        advanced.assertForOverFulfill = true
        let connected = ZapConnectionView(tint: JNStoryIllustrations.tint(for: position.story.idea),
                                          freshScan: true, hasAccess: { true }) {
            advanced.fulfill()
        }
        let connection = UIHostingController(rootView: connected.environment(\.scenePhase, .active))
        connection.overrideUserInterfaceStyle = .dark
        window.rootViewController = connection
        try await Task.sleep(for: .seconds(0.91))
        try capture(connection.view, name: "activation-glow")
        try await Task.sleep(for: .seconds(1.13))
        try capture(connection.view, name: "connected")
        await fulfillment(of: [advanced], timeout: 4)

        // The simulator cannot return installed apps under Family Controls.
        // Exercise the same list with local IDs and keep the real fallback too.
        let apps = ["Facebook", "Instagram", "YouTube", "TikTok", "WhatsApp"].map {
            SuggestedApp(id: $0, name: $0)
        }
        let screens: [(String, AnyView)] = [
            ("pair", AnyView(NFCActivationView())),
            ("access-recovery", AnyView(ZapConnectionView(hasAccess: { false }, initial: .access) {
                XCTFail("Recovery requires a tap")
            })),
            ("account", AnyView(SignInView(isInitialSetup: true).environmentObject(SupabaseManager.shared))),
            ("apps", AnyView(FirstModeAppsPage(suggestions: apps, selected: .constant(["Instagram", "TikTok"]),
                                               categories: 0, sites: 0, warning: .constant(nil),
                                               back: {}, choose: {}, save: {},
                                               icon: { SampleIcon(name: $0) }))),
            ("apps-picker", AnyView(FirstFocusAppsView(mode: Mode(name: "Focus"), authorized: true, close: {},
                                               save: { _ in true }, requestAccess: {}))),
            ("ready", AnyView(FirstZapGuide(phase: .ready, scan: {}, close: {}))),
            ("ready-scanning", AnyView(FirstZapGuide(phase: .ready, scanning: true, scan: {}, close: {}))),
            ("active-wait", AnyView(FirstZapGuide(phase: .active, elapsed: 1, scan: {}, close: {}))),
            ("active", AnyView(FirstZapGuide(phase: .active, elapsed: 7, scan: {}, close: {}))),
            ("active-scanning", AnyView(FirstZapGuide(phase: .active, scanning: true, elapsed: 7, scan: {}, close: {})))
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
