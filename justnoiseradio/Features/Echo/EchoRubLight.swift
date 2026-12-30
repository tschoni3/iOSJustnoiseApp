#if ECHO_ENABLED
import SwiftUI

/// The light has no independent clock. Both the orbit and the glow follow the finger.
struct EchoRubLight: View, Animatable {
    let accent: Color
    var progress: CGFloat
    var spin: CGFloat
    let burst: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(progress, spin) }
        set { progress = newValue.first; spin = newValue.second }
    }

    var body: some View {
        GeometryReader { proxy in
            let side = proxy.size.width
            let power = min(1, max(0, progress))
            let light = accent.mix(with: EchoPalette.orange, by: 0.62 * power * power)
            ZStack {
                RadialGradient(stops: [
                    .init(color: light.mix(with: .white, by: 0.68), location: 0.48),
                    .init(color: light.opacity(0.95), location: 0.60),
                    .init(color: light.opacity(0.32), location: 0.77),
                    .init(color: .clear, location: 1)
                ], center: .center, startRadius: 0, endRadius: side * 0.91)
                .opacity(power)
                if !reduced && power > 0 {
                    Circle()
                        .stroke(AngularGradient(colors: [.white, .clear, .clear, light, .white, .clear, .clear, light, .white],
                                                center: .center), lineWidth: 1.5)
                        .frame(width: side * 1.085, height: side * 1.085)
                        .rotationEffect(.radians(spin))
                        .opacity(power)
                    Canvas { context, size in
                        context.translateBy(x: size.width / 2, y: size.height / 2)
                        let glint = GraphicsContext.Shading.color(light.mix(with: .white, by: 0.82))
                        for i in 0..<38 {
                            let seed = CGFloat((i * 13) % 37) / 37
                            let angle = CGFloat(i) * 2.4 + spin * (0.50 + 0.30 * seed)
                            let radius = side * (0.52 + power * (0.035 + seed * 0.22))
                            let dot = (i.isMultiple(of: 5) ? 3.2 : 1.65) * min(1, side / 190)
                            let rect = CGRect(x: cos(angle) * radius - dot / 2, y: sin(angle) * radius - dot / 2,
                                              width: dot, height: dot)
                            context.opacity = power * (1 - 0.65 * seed)
                            context.fill(Path(ellipseIn: rect), with: glint)
                        }
                    }
                }
            }
            .frame(width: side * 1.84, height: side * 1.84)
            .scaleEffect(burst ? 1.32 : 1)
            .position(x: side * 0.5, y: side * 0.5)
        }
    }
}

extension AnyTransition {
    static func echoReveal(from origin: CGPoint) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: EchoAperture(origin: origin, progress: 0),
                                         identity: EchoAperture(origin: origin, progress: 1)),
                    removal: .identity)
    }
}

/// Expand the actual deck from the disc's screen position, including on compact layouts.
private struct EchoAperture: ViewModifier, Animatable {
    let origin: CGPoint
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { proxy in
                let bounds = proxy.frame(in: .global)
                let x = origin.x - bounds.minX
                let y = origin.y - bounds.minY
                let radius = hypot(max(x, bounds.width - x), max(y, bounds.height - y)) * progress
                Circle().frame(width: 2 * radius, height: 2 * radius).position(x: x, y: y)
            }
            .ignoresSafeArea()
        }
    }
}
#endif
