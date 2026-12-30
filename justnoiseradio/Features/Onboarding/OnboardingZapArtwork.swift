import SwiftUI

/// Keep the Metal surface stationary. Only the light around it needs a clock.
struct JNStoryZapArtwork: View {
    let tint: Color
    @Environment(\.self) private var environment

    var body: some View {
        GeometryReader { area in
            let side = min(area.size.width, area.size.height)
            let canvas = side * (190 / 342) * HomeZapRenderer.canvasScale
            let rgb = tint.resolve(in: environment)
            ZStack {
                RadialGradient(stops: [
                    .init(color: tint.opacity(0.94), location: 0),
                    .init(color: tint.opacity(0.78), location: 0.20),
                    .init(color: tint.opacity(0.45), location: 0.45),
                    .init(color: .clear, location: 1)
                ], center: UnitPoint(x: 0.5, y: 0.488),
                   startRadius: side * 0.24, endRadius: side * 0.45)
                JNWovenHalo(tint: tint)
                HomeZapModel(angle: 0, light: SIMD3<Float>(rgb.red, rgb.green, rgb.blue))
                    .frame(width: canvas, height: canvas)
            }
            .frame(width: side, height: side)
            .position(x: area.size.width / 2, y: area.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private struct JNWovenHalo: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30,
                                paused: reduced || phase != .active)) { frame in
            let time = reduced ? 0 : frame.date.timeIntervalSince(start)
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                let scale = min(size.width, size.height) / 342
                context.scaleBy(x: scale, y: scale)

                // Ten strands of 62 dots. Batch by brightness so the glow
                // needs only one blur pass across the whole ring.
                var bands = Array(repeating: Path(), count: 16)
                for step in 0..<62 {
                    let angle = Double(step) * (2 * .pi / 62) + time * 0.1
                    let x = cos(angle), y = sin(angle)
                    for strand in 0..<10 {
                        let j = Double(strand)
                        let wave = 3 * angle - time * 0.45 + j * 0.34
                        let depth = 0.5 + 0.5 * cos(wave)
                        let radius = 145 + 20 * sin(wave) + (j - 4.5) * 1.1
                        let r = 0.9 + 1.1 * depth
                        let rect = CGRect(x: x * radius - r, y: y * radius - r,
                                          width: 2 * r, height: 2 * r)
                        bands[Int((15 * depth).rounded())].addEllipse(in: rect)
                    }
                }

                func drawDots(_ layer: inout GraphicsContext) {
                    for (index, path) in bands.enumerated() {
                        let depth = Double(index) / 15
                        let color = depth > 0.86 ? Color.white : tint
                        layer.fill(path, with: .color(color.opacity(0.18 + 0.75 * depth)))
                    }
                }
                context.blendMode = .plusLighter
                context.drawLayer { glow in
                    glow.addFilter(.blur(radius: 2.5 * scale))
                    drawDots(&glow)
                }
                drawDots(&context)
            }
        }
    }
}

#Preview("Meet Zap") {
    JNStoryZapArtwork(tint: Color(red: 1, green: 0.54, blue: 0.28))
        .frame(width: 342, height: 342)
        .background(.black)
}
