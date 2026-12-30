#if ECHO_ENABLED
import XCTest
@testable import justnoiseradio

final class EchoRubTests: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    func testSubpointSamplesTurnContinuouslyButJitterDoesNotBuildCharge() {
        let origin = CGPoint(x: 55, y: 110)
        var rub = EchoRub()
        for sample in 1...120 {
            let x = CGFloat(sample) / 2
            rub.move(from: origin, to: CGPoint(x: origin.x + x, y: origin.y),
                     diameter: 220, at: start.addingTimeInterval(Double(sample) / 120))
            XCTAssertEqual(rub.spin, 2 * .pi * x / 125, accuracy: 0.0001)
        }
        XCTAssertGreaterThan(rub.progress, 0)
        let before = rub.progress
        for sample in 1...60 {
            let x: CGFloat = sample.isMultiple(of: 2) ? 115 : 114.5
            rub.move(from: origin, to: CGPoint(x: x, y: 110), diameter: 220,
                     at: start.addingTimeInterval(1 + Double(sample) / 120))
        }
        XCTAssertEqual(rub.progress, before)
    }

    func testGlideIsDirectionalBoundedAndNeverChargesEcho() throws {
        let origin = CGPoint(x: 55, y: 110)
        for velocity: CGFloat in [-4000, -180, 180, 4000] {
            var rub = EchoRub()
            let end = CGPoint(x: origin.x + (velocity > 0 ? 45 : -45), y: 110)
            rub.move(from: origin, to: end, diameter: 220, at: start)
            let before = rub
            let release = start.addingTimeInterval(0.01)
            rub.lift(velocity: velocity, at: release)
            let coast = try XCTUnwrap(rub.coast)
            let delta = rub.spin - before.spin
            XCTAssertGreaterThan(delta * velocity, 0)
            XCTAssertLessThan(abs(delta), 13 * 2 * .pi)
            XCTAssertEqual(rub.spin(at: release), before.spin)
            XCTAssertEqual(rub.spin, rub.settledSpin, accuracy: 0.0001)
            var last = before.spin
            for frame in 1...120 {
                let t = coast.duration * Double(frame) / 120
                let angle = rub.spin(at: release.addingTimeInterval(t))
                XCTAssertGreaterThan((angle - last) * velocity, 0)
                last = angle
            }
            XCTAssertEqual(last, rub.spin, accuracy: 0.0001)
            XCTAssertEqual(rub.progress, before.progress)
            XCTAssertEqual(rub.lastMovement, before.lastMovement)
            let target = rub.spin
            rub.lift(velocity: velocity, at: start.addingTimeInterval(0.02))
            XCTAssertEqual(rub.spin, target)
            // A new contact picks up the visible pose, not the coast destination.
            let grab = start.addingTimeInterval(0.16)
            let pose = rub.spin(at: grab)
            rub.move(from: origin, to: CGPoint(x: 56, y: 110), diameter: 220, at: grab)
            XCTAssertNil(rub.coast)
            XCTAssertEqual(rub.spin, pose + 2 * .pi / 125, accuracy: 0.0001)
            XCTAssertEqual(rub.progress, before.progress)
        }
    }

    func testFasterSwipesAlwaysCoastLongerAtAnyReleaseAngle() {
        var previous: TimeInterval = 0
        for rate: CGFloat in [0.24, 0.5, 1, 1.5, 2, 3, 5, 8, 12, 24] {
            let duration = EchoRub.Coast(from: 0, turnsPerSecond: rate, at: start).duration
            XCTAssertGreaterThan(duration, previous)
            XCTAssertLessThanOrEqual(duration, 3.8)
            if rate <= 0.5 { XCTAssertLessThan(duration, 1.1) }
            if rate >= 5 { XCTAssertGreaterThan(duration, 2.8) }
            for direction: CGFloat in [-1, 1] {
                for angle: CGFloat in [-7.2, -0.01, 0, 0.01, 2.1, 6.28, 12.9] {
                    let coast = EchoRub.Coast(from: angle, turnsPerSecond: direction * rate, at: start)
                    XCTAssertEqual(coast.duration, duration)
                    XCTAssertGreaterThan((coast.target - angle) * direction, 0)
                    XCTAssertEqual(coast.target.remainder(dividingBy: 2 * .pi), 0, accuracy: 1e-10)
                    var last = angle
                    var step = CGFloat.infinity
                    for frame in 1...120 {
                        let time = start.addingTimeInterval(duration * Double(frame) / 120)
                        let pose = coast.angle(at: time)
                        let distance = (pose - last) * direction
                        XCTAssertGreaterThan(distance, 0)
                        XCTAssertLessThan(distance, step)
                        last = pose
                        step = distance
                    }
                    XCTAssertLessThan(step, abs(coast.target - angle) * 0.000002)
                    XCTAssertEqual(coast.angle(at: start.addingTimeInterval(duration + 0.1)), coast.target)
                }
            }
            previous = duration
        }
    }

    func testEqualDistanceSwipesKeepTheirSpeedOrderingAcrossInputRates() throws {
        let origin = CGPoint(x: 30, y: 110)
        for fps in [30, 60, 120] {
            var previous: TimeInterval = 0
            var previousTarget: CGFloat = 0
            for speed in [80, 160, 320, 640, 960] {
                let frames = 160 * fps / speed
                var rub = EchoRub()
                for i in 1...frames {
                    let point = CGPoint(x: 30 + 160 * CGFloat(i) / CGFloat(frames), y: 110)
                    rub.move(from: origin, to: point, diameter: 220,
                             at: start.addingTimeInterval(Double(i) / Double(fps)))
                }
                XCTAssertEqual(rub.spin, 2 * .pi * 160 / 125, accuracy: 1e-10)
                rub.lift(velocity: 0.6 * CGFloat(speed), at: start.addingTimeInterval(160 / Double(speed)))
                let coast = try XCTUnwrap(rub.coast)
                XCTAssertGreaterThan(coast.duration, previous)
                XCTAssertGreaterThanOrEqual(coast.target, previousTarget)
                previous = coast.duration
                previousTarget = coast.target
            }
        }
    }

    func testFastFlickStillSpinsLongerWhenIOSReportsASlowerLift() throws {
        let origin = CGPoint(x: 20, y: 110)
        func coastDuration(_ speed: CGFloat, native: CGFloat) throws -> TimeInterval {
            var rub = EchoRub()
            // Same 180-point stroke. The faster stroke had a much lower final
            // iOS velocity in the simulator, despite travelling faster throughout.
            for i in 1...12 {
                let x = CGFloat(i * 15)
                rub.move(from: origin, to: CGPoint(x: origin.x + x, y: 110), diameter: 220,
                         at: start.addingTimeInterval(x / speed))
            }
            rub.lift(velocity: native, at: start.addingTimeInterval(180 / speed))
            return try XCTUnwrap(rub.coast).duration
        }

        let fast = try coastDuration(583, native: 374)
        let brisk = try coastDuration(918, native: 120)
        XCTAssertGreaterThan(brisk, fast + 0.3)
        XCTAssertEqual(brisk, try coastDuration(918, native: 0), accuracy: 0.001)
    }

    func testInputIntervalsAreIndependentOfDisplayTimeAndDeliveryDelay() throws {
        var rub = EchoRub()
        let origin = CGPoint(x: 25, y: 110)
        let touchClock = Date(timeIntervalSinceReferenceDate: 345_678)
        for i in 1...8 {
            rub.move(from: origin, to: CGPoint(x: 25 + i * 10, y: 110), diameter: 220,
                     at: start.addingTimeInterval(Double(i) * 0.03),
                     sampleTime: touchClock.addingTimeInterval(Double(i) * 0.02))
        }
        let lift = start.addingTimeInterval(0.25)
        let angle = rub.spin
        rub.lift(velocity: 90, at: lift)
        let coast = try XCTUnwrap(rub.coast)
        let reference = EchoRub.Coast(from: angle, turnsPerSecond: 500.0 / 125, at: lift)
        XCTAssertEqual(coast.duration, reference.duration, accuracy: 0.00001)
        XCTAssertEqual(coast.start, lift)
        XCTAssertEqual(rub.spin(at: lift), angle)
        XCTAssertGreaterThan(rub.intensity(at: lift), 0)
    }

    func testCoolingMidCoastDoesNotInterruptMotionAndStaleReleaseUsesLastDirection() throws {
        let origin = CGPoint(x: 55, y: 110)
        for stale: CGFloat in [0, 620] {
            var rub = EchoRub()
            rub.move(from: origin, to: CGPoint(x: 100, y: 110), diameter: 220, at: start)
            rub.move(from: origin, to: CGPoint(x: 90, y: 110), diameter: 220, at: start.addingTimeInterval(0.05))
            let end = rub.spin
            let release = start.addingTimeInterval(0.06)
            rub.lift(velocity: stale, at: release)
            let coast = try XCTUnwrap(rub.coast)
            XCTAssertLessThan(coast.target, end)
            XCTAssertGreaterThan(coast.duration, EchoRub.cooldown)
            let time = release.addingTimeInterval(EchoRub.cooldown)
            let midway = rub.spin(at: time)
            rub.cool()
            XCTAssertEqual(rub.spin(at: time), midway)
            XCTAssertLessThan(rub.spin(at: time.addingTimeInterval(0.02)), midway)
            XCTAssertEqual(rub.intensity(at: time), 0)
            rub.finishCoast()
            XCTAssertEqual(rub.spin, coast.target)
        }
    }

    func testTinyLiftJitterCannotReverseAThrowButDeliberateReversalCan() {
        let origin = CGPoint(x: 55, y: 110)
        var rub = EchoRub()
        rub.move(from: origin, to: CGPoint(x: 115, y: 110), diameter: 220, at: start)
        for i in 1...8 {
            let time = start.addingTimeInterval(Double(i) / 120)
            rub.move(from: origin, to: CGPoint(x: 115 - Double(i) / 2, y: 110), diameter: 220, at: time)
            var released = rub
            released.lift(velocity: 600, at: time)
            if i < 4 { XCTAssertGreaterThan(released.spin, rub.spin) }
            if i > 5 { XCTAssertLessThan(released.spin, rub.spin) }
        }
    }

    func testPausingStopsMomentumAndMotionOutsideTheDiscCannotCharge() {
        let origin = CGPoint(x: 55, y: 110)
        var rub = EchoRub()
        rub.move(from: origin, to: CGPoint(x: 130, y: 110), diameter: 220, at: start)
        let before = rub
        rub.lift(velocity: 800, at: start.addingTimeInterval(0.2))
        XCTAssertEqual(rub.spin, before.spin)
        XCTAssertNil(rub.coast)
        rub = before
        rub.move(from: origin, to: CGPoint(x: 240, y: 110), diameter: 220, at: start.addingTimeInterval(0.01))
        let edge = rub.spin
        rub.lift(velocity: 800, at: start.addingTimeInterval(0.02))
        XCTAssertGreaterThan(rub.spin, edge)
        XCTAssertEqual(rub.progress, before.progress)
    }

    func testGlowAndChargeRespondToSpeedAndDimDuringASlowerStroke() {
        let left = CGPoint(x: 22, y: 110)
        var rub = EchoRub()
        var slow = EchoRub()
        for i in 1...24 {
            let point = CGPoint(x: 22 + i * 7, y: 110)
            rub.move(from: left, to: point, diameter: 220, at: start.addingTimeInterval(Double(i) / 60))
            slow.move(from: left, to: point, diameter: 220, at: start.addingTimeInterval(Double(i) / 12))
        }
        let peak = rub.intensity(at: start.addingTimeInterval(0.4))
        XCTAssertGreaterThan(peak, slow.intensity(at: start.addingTimeInterval(2)) * 2)
        let charge = rub.progress
        XCTAssertGreaterThan(charge, slow.progress)
        for i in 1...10 {
            rub.move(from: left, to: CGPoint(x: 190 - i * 7, y: 110), diameter: 220,
                     at: start.addingTimeInterval(0.4 + Double(i) / 12))
        }
        let stop = start.addingTimeInterval(0.4 + 10.0 / 12)
        XCTAssertLessThan(rub.intensity(at: stop), peak / 2)
        XCTAssertLessThan(rub.progress, charge)
        let dim = rub.intensity(at: stop)
        XCTAssertGreaterThan(dim, 0)
        rub.lift(velocity: -80, at: stop)
        let middle = rub.intensity(at: stop.addingTimeInterval(0.32))
        XCTAssertLessThan(middle, dim)
        XCTAssertGreaterThan(middle, 0)
        XCTAssertEqual(rub.intensity(at: stop.addingTimeInterval(0.76)), 0)
        XCTAssertFalse(rub.unlocked)
    }

    func testSlowTravelAloneCannotAccumulateAnUnlock() {
        var rub = EchoRub()
        let origin = CGPoint(x: 30, y: 110)
        for i in 1...1200 {
            let x = 30 + abs(i % 64 - 32) * 5
            rub.move(from: origin, to: CGPoint(x: x, y: 110), diameter: 220,
                     at: start.addingTimeInterval(Double(i) / 20))
        }
        XCTAssertLessThan(rub.progress, 0.03)
        XCTAssertFalse(rub.unlocked)
    }

    func testOneSwipeAndAStationaryFingerCannotUnlock() {
        var rub = EchoRub()
        let left = CGPoint(x: 2, y: 110)
        for i in 0...36 {
            let point = CGPoint(x: min(218, 2 + i * 6), y: 110 + i % 3)
            rub.move(from: left, to: point, diameter: 220, at: start.addingTimeInterval(Double(i) / 60))
        }
        // A single sweep, including a few points of sideways jitter, stays below a third.
        XCTAssertLessThan(rub.progress, 1.0 / 3)
        XCTAssertGreaterThan(rub.progress, 0.15)
        let afterSwipe = rub.progress
        for i in 37...180 {
            rub.move(from: left, to: CGPoint(x: 218, y: 110 + i % 3), diameter: 220,
                     at: start.addingTimeInterval(Double(i) / 60))
        }
        XCTAssertEqual(rub.progress, afterSwipe)
        XCTAssertFalse(rub.unlocked)
    }

    func testRepeatedRubbingRotatesPulsesAndOpensOnceAtDifferentSizes() {
        for diameter: CGFloat in [100, 134, 220] {
            var rub = EchoRub()
            let left = CGPoint(x: diameter * 0.14, y: diameter / 2)
            var seen = Set<Int>()
            var reveals = 0
            for i in 0...180 {
                let fraction = CGFloat(abs(i % 40 - 20)) / 20
                let point = CGPoint(x: diameter * (0.86 - 0.72 * fraction), y: diameter / 2)
                let before = rub
                rub.move(from: left, to: point, diameter: diameter, at: start.addingTimeInterval(Double(i) / 60))
                seen.insert(rub.pulse)
                if i == 20 { XCTAssertGreaterThan(rub.spin, .pi) }
                if i == 40 { XCTAssertEqual(rub.spin, 0, accuracy: 0.001) }
                if !before.unlocked && rub.unlocked {
                    XCTAssertGreaterThan(i, 60)
                    reveals += 1
                }
            }
            XCTAssertEqual(reveals, 1)
            XCTAssertGreaterThan(seen.count, 5)
            XCTAssertEqual(sin(rub.settledSpin), 0, accuracy: 0.001)
        }
    }

    func testCirclesTurnBothWaysAndUnlock() {
        for direction: CGFloat in [-1, 1] {
            var rub = EchoRub()
            let top = CGPoint(x: 110, y: 40)
            for i in 0...160 {
                let angle = direction * CGFloat(i) * .pi / 24
                let point = CGPoint(x: 110 + 70 * sin(angle), y: 110 - 70 * cos(angle))
                rub.move(from: top, to: point, diameter: 220, at: start.addingTimeInterval(Double(i) / 60))
                if i == 12 { XCTAssertGreaterThan(rub.spin * direction, 0) }
                if i == 36 { XCTAssertLessThan(rub.spin * direction, 0) }
            }
            XCTAssertTrue(rub.unlocked)
        }
    }

    @MainActor func testActiveRubAndIdleModeSwipeUseTheSame3DAngle() throws {
        for width: CGFloat in [304, 374, 460] {
            for travel: CGFloat in [-58, -31, 31, 58] {
                var rub = EchoRub()
                let offset = try XCTUnwrap(HomeModeSwipe.offset(CGSize(width: travel, height: 0), width: width))
                let idle = HomeZapArt(position: 1 + offset, count: 3, diameter: 220, illuminated: true, reduceMotion: false)
                rub.move(from: CGPoint(x: 110, y: 110), to: CGPoint(x: 110 + travel, y: 110), diameter: 220,
                         pointsPerTurn: HomeModeSwipe.pointsPerTurn(width: width), at: start)
                let active = HomeZapArt(position: 1, count: 3, diameter: 220, illuminated: true,
                                        reduceMotion: false, spin: rub.spin)
                XCTAssertEqual(sin(active.modelAngle), sin(idle.modelAngle), accuracy: 0.0001)
                XCTAssertEqual(cos(active.modelAngle), cos(idle.modelAngle), accuracy: 0.0001)
                XCTAssertEqual(active.position, 1)
                let reduced = HomeZapArt(position: 1, count: 3, diameter: 220, illuminated: true,
                                         reduceMotion: true, spin: rub.spin)
                XCTAssertEqual(reduced.modelAngle, 0)
            }
        }
    }

    func testLeavingDiscOrLiftingDoesNotCountAsTravelAndPauseResets() {
        var rub = EchoRub()
        let left = CGPoint(x: 22, y: 110)
        let right = CGPoint(x: 198, y: 110)
        for i in 0...50 {
            rub.move(from: left, to: CGPoint(x: 112, y: -4), diameter: 220, at: start)
            rub.move(from: left, to: right, diameter: 220, at: start)
            rub.lift()
            rub.move(from: left, to: left, diameter: 220, at: start.addingTimeInterval(Double(i) / 60))
        }
        XCTAssertEqual(rub.progress, 0)
        for i in 1...4 {
            rub.move(from: left, to: CGPoint(x: 22 + 35 * i, y: 110), diameter: 220,
                     at: start.addingTimeInterval(1 + Double(i) / 10))
        }
        let prior = rub.progress
        XCTAssertGreaterThan(prior, 0.1)
        rub.lift()
        rub.move(from: left, to: CGPoint(x: 33, y: 110), diameter: 220, at: start.addingTimeInterval(2.4))
        XCTAssertLessThan(rub.progress, 0.02)
        rub.cool()
        XCTAssertEqual(rub.progress, 0)
        XCTAssertEqual(rub.pulse, 0)
        // Use the nearest whole turn on either side of the wrap boundary.
        XCTAssertEqual(rub.spin.remainder(dividingBy: 2 * .pi), 0, accuracy: 0.001)
    }
}
#endif
