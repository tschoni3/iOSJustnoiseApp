import SwiftUI
import UIKit

/// Core NFC can leave the scene inactive and suspend SwiftUI's animation timeline.
/// Submit the drift to Core Animation once, before the system sheet takes focus.
struct ZapScanLights: UIViewRepresentable {
    func makeUIView(context: Context) -> ZapScanLightView { ZapScanLightView(frame: .zero) }
    func updateUIView(_ uiView: ZapScanLightView, context: Context) {}
}

final class ZapScanLightView: UIView {
    private static let bands = 6

    override func didMoveToWindow() {
        super.didMoveToWindow()
        layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        guard window != nil else { return }
        isUserInteractionEnabled = false
        isOpaque = false
        addHalo()

        // Snapshot the existing field by orbital speed. Six transparent textures
        // keep the depth of the swarm without running 620 animations per scan.
        let now = Date.timeIntervalSinceReferenceDate
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 410, height: 410), format: format)
        let count = Self.bands
        for band in 0..<count {
            let orbit = CALayer()
            orbit.contents = renderer.image { context in
                context.cgContext.translateBy(x: 205, y: 205)
                for (index, seed) in StoryLights.field.enumerated() {
                    guard min(count - 1, Int(seed.y * Double(count))) == band else { continue }
                    let light = ZapSwarm.Light(seed, time: now, pull: 0)
                    let sprite = ZapSwarm.spriteImages[ZapSwarm.Light.sprite(seed, index: index)]
                    sprite.draw(in: light.rect, blendMode: .plusLighter, alpha: light.opacity)
                }
            }.cgImage
            layer.addSublayer(orbit)
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = 2 * Double.pi
            turn.duration = 2 * .pi / ZapSwarm.Light.speed((Double(band) + 0.5) / Double(count))
            turn.timingFunction = CAMediaTimingFunction(name: .linear)
            turn.repeatCount = .infinity
            orbit.add(turn, forKey: "orbit")
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for item in layer.sublayers ?? [] {
            item.bounds = bounds
            item.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        CATransaction.commit()
    }

    private func addHalo() {
        let halo = CAGradientLayer()
        halo.type = .radial
        halo.startPoint = CGPoint(x: 0.5, y: 0.49)
        halo.endPoint = CGPoint(x: 0.89, y: 0.88)
        let tint = UIColor(ZapSwarm.tint)
        halo.colors = [0.18, 0.16, 0.0].map { tint.withAlphaComponent($0).cgColor }
        halo.locations = [0, 0.58, 1]
        layer.addSublayer(halo)

        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 0
        breath.toValue = 0.85
        breath.duration = 1.3
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        halo.add(breath, forKey: "breath")
    }
}
