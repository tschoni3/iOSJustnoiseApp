import AVFoundation
import SwiftUI

/// Renders the video directly, without transport, scrubbing, or fullscreen controls.
struct InlineVideoSurface: UIViewRepresentable {
    let player: AVPlayer
    var onLayerReady: ((AVPlayerLayer) -> Void)?

    func makeUIView(context: Context) -> PlayerSurface {
        let view = PlayerSurface()
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        onLayerReady?(view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerSurface, context: Context) {
        uiView.playerLayer.player = player
    }

    static func dismantleUIView(_ uiView: PlayerSurface, coordinator: ()) {
        uiView.playerLayer.player = nil
    }

    final class PlayerSurface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
