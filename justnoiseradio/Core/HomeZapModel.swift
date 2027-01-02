import MetalKit
import SwiftUI

struct HomeZapModel: View {
    let angle: Float
    let light: SIMD3<Float>
    var tilt: SIMD2<Float> = .zero
    // Reuse a warm pipeline on the first frame when Home or Echo remounts the disc.
    @MainActor private static var prepared: HomeZapRenderer?
    @State private var renderer: HomeZapRenderer? = HomeZapModel.prepared

    var body: some View {
        Group {
            if let renderer {
                DiscView(renderer: renderer, angle: angle, light: light, tilt: tilt)
            } else {
                // Keep the tap target visible while the pipeline warms up, or if Metal is unavailable.
                Image("zap_button")
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(1 / HomeZapRenderer.canvasScale)
                    .rotation3DEffect(.radians(Double(angle + tilt.x)), axis: (x: 0, y: 1, z: 0))
                    .rotation3DEffect(.radians(Double(-tilt.y)), axis: (x: 1, y: 0, z: 0))
            }
        }
        .task {
            guard renderer == nil else { return }
            let loaded = await HomeZapRenderer.shared.value
            Self.prepared = loaded
            renderer = loaded
        }
        .allowsHitTesting(false)
    }

    private struct DiscView: UIViewRepresentable {
        let renderer: HomeZapRenderer
        let angle: Float
        let light: SIMD3<Float>
        let tilt: SIMD2<Float>

        func makeUIView(context: Context) -> Surface {
            let view = Surface(frame: .zero, device: renderer.device)
            view.renderer = renderer
            view.isUserInteractionEnabled = false
            view.isOpaque = false
            view.backgroundColor = .clear
            view.clearColor = MTLClearColorMake(0, 0, 0, 0)
            view.depthStencilPixelFormat = .depth32Float
            view.sampleCount = renderer.sampleCount
            view.isPaused = true
            view.enableSetNeedsDisplay = true
            return view
        }

        func updateUIView(_ view: Surface, context: Context) {
            guard view.angle != angle || view.light != light || view.tilt != tilt else { return }
            view.angle = angle
            view.light = light
            view.tilt = tilt
            view.setNeedsDisplay()
        }
    }

    final class Surface: MTKView {
        fileprivate var renderer: HomeZapRenderer?
        fileprivate var angle: Float = 0
        fileprivate var light: SIMD3<Float> = .zero
        fileprivate var tilt: SIMD2<Float> = .zero

        override func draw(_ rect: CGRect) {
            guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
                  let command = renderer?.render(pass: pass, angle: angle, light: light, tilt: tilt) else { return }
            command.present(drawable)
            command.commit()
        }
    }
}
