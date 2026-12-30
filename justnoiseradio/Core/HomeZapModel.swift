import MetalKit
import SwiftUI

struct HomeZapModel: View {
    let angle: Float
    let light: SIMD3<Float>
    @State private var renderer: HomeZapRenderer?

    var body: some View {
        Group {
            if let renderer {
                DiscView(renderer: renderer, angle: angle, light: light)
            } else {
                // Keep the tap target visible while the pipeline warms up, or if Metal is unavailable.
                Image("zap_button")
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(1 / HomeZapRenderer.canvasScale)
                    .rotation3DEffect(.radians(Double(angle)), axis: (x: 0, y: 1, z: 0))
            }
        }
        .task { renderer = await HomeZapRenderer.shared.value }
        .allowsHitTesting(false)
    }

    private struct DiscView: UIViewRepresentable {
        let renderer: HomeZapRenderer
        let angle: Float
        let light: SIMD3<Float>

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
            guard view.angle != angle || view.light != light else { return }
            view.angle = angle
            view.light = light
            view.setNeedsDisplay()
        }
    }

    final class Surface: MTKView {
        fileprivate var renderer: HomeZapRenderer?
        fileprivate var angle: Float = 0
        fileprivate var light: SIMD3<Float> = .zero

        override func draw(_ rect: CGRect) {
            guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
                  let command = renderer?.render(pass: pass, angle: angle, light: light) else { return }
            command.present(drawable)
            command.commit()
        }
    }
}
