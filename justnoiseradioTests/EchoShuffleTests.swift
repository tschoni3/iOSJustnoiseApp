#if ECHO_ENABLED
import CoreGraphics
import XCTest
@testable import justnoiseradio

final class EchoShuffleTests: XCTestCase {
    func testOpeningFadesInFromTheBackWithStaggeredLayers() {
        // Sampled from echo-twenty-cards.html at 150 ms (135 ms on its 0.9 tempo clock).
        let backToFront = [0.86269, 0.80105, 0.70692, 0.56053, 0.34485, 0.07549]
        for count in [6, 5] {
            let mix = EchoDeckMotion(layers: count, opening: true, side: -1)
            let time = mix.start.addingTimeInterval(0.150)
            for id in 0..<count {
                XCTAssertEqual(mix.pose(id, at: time).opacity, backToFront[count - 1 - id], accuracy: 0.002)
            }
        }
    }

    func testManualGatherUsesThePrototypeCurve() {
        for count in [6, 5] {
            let mix = EchoDeckMotion(layers: count, opening: false, side: 1)
            // At 100 ms the cubic has covered 71.19% of the way from fan to square.
            let pose = mix.pose(3, at: mix.start.addingTimeInterval(0.100))
            XCTAssertEqual(pose.x, 0.05033, accuracy: 0.001)
            XCTAssertEqual(pose.scale, 0.91315, accuracy: 0.001)
        }
    }

    func testLastCutHoldsOvershootsThenSettlesByRank() throws {
        for count in [6, 5] {
            for opening in [true, false] {
                let mix = EchoDeckMotion(layers: count, opening: opening, side: -1)
                let tail = opening ? 0.310 : 0.270
                let end = mix.start.addingTimeInterval(mix.duration)
                let lastCut = end.addingTimeInterval(-tail / 0.9)
                // Follow the physical back that landed third behind the top, even after a random cut.
                let id = try XCTUnwrap((0..<count).first { mix.pose($0, at: end).rank == 3 })
                let held = mix.pose(id, at: lastCut.addingTimeInterval(0.050))
                XCTAssertEqual(held.x, 0.0038, accuracy: 0.0001)
                let spreading = mix.pose(id, at: lastCut.addingTimeInterval(0.100))
                XCTAssertEqual(spreading.x, opening ? 0.11336 : 0.13009, accuracy: 0.001)
                let peak = mix.pose(id, at: end.addingTimeInterval(-0.075 / 0.9))
                XCTAssertEqual(peak.x, 0.1653 * 1.045, accuracy: 0.001)
                XCTAssertEqual(peak.y, 0.043, accuracy: 0.001)
                let rest = mix.pose(id, at: end)
                XCTAssertEqual(rest.x, 0.1653, accuracy: 0.001)
                XCTAssertEqual(rest.y, 0.057, accuracy: 0.001)
            }
        }
    }

    func testEveryCutKeepsACompleteStackAndChangesTheTop() {
        for count in [6, 5] {
            for opening in [true, false] {
                for direction in [-1.0, 1.0] {
                    let mix = EchoDeckMotion(layers: count, opening: opening, side: direction)
                    var order = Array(0..<count)
                    var cuts = 0
                    for frame in 0...200 {
                        let time = mix.start.addingTimeInterval(mix.duration * Double(frame) / 200)
                        let poses = (0..<count).map { mix.pose($0, at: time) }
                        let next = poses.map(\.rank)
                        XCTAssertEqual(next.sorted(), Array(0..<count))
                        if next != order { cuts += 1 }
                        order = next
                        XCTAssertTrue(poses.allSatisfy {
                            $0.x.isFinite && $0.y.isFinite && $0.scale > 0 && $0.roll.isFinite
                        })
                    }
                    XCTAssertEqual(cuts, opening ? 4 : 2)
                    XCTAssertNotEqual(order.first, 0)
                    for (id, rank) in order.enumerated() {
                        let end = mix.pose(id, at: mix.start.addingTimeInterval(mix.duration))
                        XCTAssertEqual(end.roll, EchoDeckPose.fan(rank).roll, accuracy: 0.001)
                    }
                }
            }
        }
    }

    func testTapAndDragBothEndEdgeOnBeforeRevealing() {
        let drag = EchoDeckPose.pulled(CGSize(width: -15, height: -80), width: 200)
        let tapRun = EchoDeckMotion(drawFrom: nil)
        let dragRun = EchoDeckMotion(drawFrom: drag)
        XCTAssertNotEqual(tapRun.id, dragRun.id)
        XCTAssertEqual(dragRun.pose(0, at: dragRun.start).y, drag.y, accuracy: 0.001)
        for run in [tapRun, dragRun] {
            let end = run.start.addingTimeInterval(run.duration)
            XCTAssertEqual(run.pose(0, at: end).yaw, 89, accuracy: 0.001)
            XCTAssertEqual(run.pose(1, at: end).opacity, 0, accuracy: 0.001)
        }
    }

    func testDrawEasesThroughLiftAndPreservesExitHint() {
        let line = "One more draw for this Zap."
        let tap = EchoDeckMotion(drawFrom: nil, layers: 5, hint: line)
        XCTAssertEqual(tap.exitHint, line)
        XCTAssertEqual(tap.duration, 0.389)
        // The 43% lift keyframe falls at ~229 ms after easing the full run.
        let early = tap.pose(0, at: tap.start.addingTimeInterval(0.168))
        XCTAssertEqual(early.y, -0.05414, accuracy: 0.001)
        let lift = tap.pose(0, at: tap.start.addingTimeInterval(0.229))
        XCTAssertEqual(lift.scale, 1.07, accuracy: 0.001)
        let turning = tap.pose(0, at: tap.start.addingTimeInterval(0.300))
        XCTAssertEqual(turning.yaw, 40.954, accuracy: 0.03)
        let drag = EchoDeckPose.pulled(CGSize(width: 24, height: -70), width: 200)
        let pull = EchoDeckMotion(drawFrom: drag, layers: 5, hint: "Release to reveal")
        XCTAssertEqual(pull.duration, 0.278)
        XCTAssertEqual(pull.pose(0, at: pull.start).scale, drag.scale)
        XCTAssertEqual(pull.exitHint, "Release to reveal")
    }

    func testExitStaggersFromBackForBothDecks() {
        for count in [5, 6] {
            let tap = EchoDeckMotion(drawFrom: nil, layers: count)
            let early = tap.start.addingTimeInterval(0.012)
            XCTAssertLessThan(tap.pose(count - 1, at: early).opacity, 1)
            XCTAssertEqual(tap.pose(count - 2, at: early).opacity, 1)
            let middle = tap.start.addingTimeInterval(0.12)
            for id in 2..<count {
                XCTAssertLessThan(tap.pose(id, at: middle).opacity, tap.pose(id - 1, at: middle).opacity)
            }
        }
    }

    func testFrontUnfoldsPastFlatThenSettles() {
        let edge = EchoRevealFrame(elapsed: 0).paper
        XCTAssertEqual(edge.yaw, -89, accuracy: 0.001)
        XCTAssertEqual(edge.roll, 3, accuracy: 0.001)
        XCTAssertEqual(edge.scale, 0.92, accuracy: 0.001)
        XCTAssertEqual(EchoRevealFrame(elapsed: 0.030).paper.yaw, -58.425, accuracy: 0.04)
        XCTAssertEqual(EchoRevealFrame(elapsed: 0.080).paper.yaw, -18.280, accuracy: 0.04)
        let overshoot = EchoRevealFrame(elapsed: 0.128).paper
        XCTAssertEqual(overshoot.yaw, 7, accuracy: 0.03)
        XCTAssertEqual(overshoot.roll, -1.5, accuracy: 0.01)
        XCTAssertEqual(overshoot.scale, 1.025, accuracy: 0.001)
        let settled = EchoRevealFrame(elapsed: 0.511).paper
        XCTAssertEqual(settled.yaw, 0)
        XCTAssertEqual(settled.roll, 0)
        XCTAssertEqual(settled.scale, 1)
    }

    func testRevealControlsAreStaggered() {
        XCTAssertEqual(EchoRevealFrame(elapsed: -0.1).buttons, 0)
        XCTAssertEqual(EchoRevealFrame(elapsed: 0).buttons, 0)
        let early = EchoRevealFrame(elapsed: 0.09)
        XCTAssertGreaterThan(early.buttons, 0)
        XCTAssertLessThan(early.buttons, 1)
        XCTAssertEqual(early.note, 0)
        XCTAssertEqual(EchoRevealFrame(elapsed: 0.206).note, 0)
        let later = EchoRevealFrame(elapsed: 0.322)
        XCTAssertEqual(later.buttons, 1)
        XCTAssertGreaterThan(later.note, 0)
        XCTAssertLessThan(later.note, 1)
        XCTAssertEqual(EchoRevealFrame(elapsed: 0.525).note, 1)
    }
}
#endif
