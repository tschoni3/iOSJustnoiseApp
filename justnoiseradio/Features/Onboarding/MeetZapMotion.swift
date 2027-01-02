import CoreMotion
import simd
import SwiftUI

/// Use the screen normal relative to the initial grip. Measuring gravity
/// alone misses side-to-side turns when the phone is held upright.
struct MeetZapTilt {
    private var reference: simd_quatd?
    private var filtered = SIMD2<Double>.zero
    private(set) var offset = CGSize.zero

    mutating func update(_ attitude: simd_quatd) {
        guard let reference else {
            self.reference = attitude
            return
        }
        let normal = (reference.inverse * attitude).act([0, 0, 1])
        let direction = SIMD2(normal.x, -normal.y)
        let length = simd_length(direction)
        // Ignore small tremors. Reach full travel at about 18° in any direction.
        let travel = min(1, max(0, (length - 0.006) / 0.30))
        let target = direction * (travel / max(length, 0.0001))
        filtered += (target - filtered) * 0.23
        let previous = SIMD2(Double(offset.width), Double(offset.height))
        if simd_length(filtered) < 0.003 {
            offset = .zero
        } else if simd_distance(previous, filtered) >= 0.003 {
            offset = CGSize(width: filtered.x, height: filtered.y)
        }
    }
}

@MainActor @Observable
final class MeetZapMotion {
    var tilt: CGSize = .zero

    /// The page task owns the sensor. Cancellation discards the reference
    /// pose, so coming back from the scanner starts at the new grip.
    func followPhone() async {
        let manager = CMMotionManager()
        guard manager.isDeviceMotionAvailable, !Task.isCancelled else { return }
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let (samples, output) = AsyncStream<simd_quatd>.makeStream(bufferingPolicy: .bufferingNewest(1))
        manager.deviceMotionUpdateInterval = 1.0 / 60
        manager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { @Sendable sample, error in
            if error != nil {
                output.finish()
                return
            }
            guard let q = sample?.attitude.quaternion else { return }
            output.yield(simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w))
        }
        defer { manager.stopDeviceMotionUpdates() }
        var pose = MeetZapTilt()
        for await attitude in samples {
            guard !Task.isCancelled else { return }
            pose.update(attitude)
            if pose.offset != tilt { tilt = pose.offset }
        }
        if !Task.isCancelled { tilt = .zero }
    }
}
