import SwiftUI

/// The fractional position drives the labels, indicators and Zap. Only a settled
/// index can be sent to the app's selection model.
enum HomeModeSwipe {
    // Interpolate the unwrapped rotation and the labels together, including the
    // first sample after iOS resolves the touch as a drag.
    static var tracking: Animation {
        .interactiveSpring(response: 0.105, dampingFraction: 0.95, blendDuration: 0.06)
    }

    static func pointsPerTurn(width: CGFloat) -> CGFloat {
        min(150, max(100, width / 3))
    }

    static func offset(_ translation: CGSize, width: CGFloat, tracking: Bool = false) -> CGFloat? {
        // Establish direction once. A reversal should pass continuously through zero.
        guard tracking || (abs(translation.width) >= 10 && abs(translation.width) > abs(translation.height))
        else { return nil }
        return -translation.width / pointsPerTurn(width: width)
    }

    static func preview(from start: Int, by offset: CGFloat, count: Int) -> CGFloat {
        let value = CGFloat(start) + offset
        let bounded = min(max(0, value), CGFloat(max(0, count - 1)))
        return bounded + min(0.3, max(-0.3, (value - bounded) * 0.35))
    }

    static func destination(from start: Int, by offset: CGFloat, projected: CGFloat, count: Int) -> Int {
        let momentum = min(0.6, max(-0.6, projected - offset))
        let limit = max(1, Int(abs(offset).rounded()))
        let steps = min(limit, max(-limit, Int((offset + momentum).rounded())))
        return max(0, min(count - 1, start + steps))
    }
}

enum HomeLight {
    // Presentation only. Reuse the saved mode order, without changing its storage format.
    static let colors: [SIMD3<Float>] = [
        [1, 0.48, 0.12], [0.43, 0.42, 1], [0.18, 0.75, 0.5],
        [0.12, 0.66, 0.88], [0.94, 0.31, 0.54]
    ]

    static func rgb(_ index: Int) -> SIMD3<Float> { colors[index % colors.count] }

    static func color(_ index: Int) -> Color {
        let value = rgb(index)
        return Color(red: Double(value.x), green: Double(value.y), blue: Double(value.z))
    }
}

struct HomeModeCarousel: View, Animatable {
    let modes: [IdleZapHome.Selection]
    var position: CGFloat
    let pick: (Int) -> Void
    let create: () -> Void

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        VStack(spacing: 6) {
            ModeNameLayout(position: position) {
                ForEach(Array(modes.enumerated()), id: \.element.id) { index, mode in
                    let proximity = max(0, 1 - abs(position - CGFloat(index)))
                    Button { pick(index) } label: {
                        Text(mode.name)
                            .foregroundStyle(Color(white: 0.61 + 0.39 * proximity))
                            .scaleEffect(0.714 + 0.286 * proximity)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
                Button(action: create) {
                    Text("+ New mode")
                        .foregroundStyle(Color(white: 0.61))
                        .scaleEffect(0.714)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .font(.title.bold())
            .tracking(-0.4)
            .lineLimit(2)
            .minimumScaleFactor(0.72)
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0), .init(color: .white, location: 0.1),
                .init(color: .white, location: 0.9), .init(color: .clear, location: 1)
            ], startPoint: .leading, endPoint: .trailing))
            .contentShape(Rectangle())

            let start = min(max(0, Int(position.rounded()) - 5), max(0, modes.count - 11))
            HStack(spacing: 8) {
                ForEach(start..<min(start + 11, modes.count), id: \.self) { index in
                    let proximity = max(0, 1 - abs(position - CGFloat(index)))
                    Capsule()
                        .fill(.white.opacity(0.42))
                        .overlay {
                            Capsule().fill(HomeLight.color(index))
                                .shadow(color: HomeLight.color(index).opacity(0.8), radius: 5)
                                .opacity(min(1, proximity * 2))
                        }
                        .frame(width: 6 + 16 * proximity, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// Place titles by their intrinsic widths so the selected title stays centered
/// even between two very different length names.
private struct ModeNameLayout: Layout {
    let position: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 375
        let labelSize = ProposedViewSize(width: width * 0.64, height: nil)
        let height = subviews.map { $0.sizeThatFits(labelSize).height }.max() ?? 0
        return CGSize(width: width, height: max(44, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count > 1 else { return }
        let widths = subviews.map { min(bounds.width * 0.64, max(62, $0.sizeThatFits(.unspecified).width)) }
        var edge: CGFloat = 0
        let centers = widths.indices.map { i -> CGFloat in
            let proximity = max(0, 1 - abs(position - CGFloat(i)))
            let width = widths[i] * (0.714 + 0.286 * proximity)
            defer { edge += width + 30 }
            return edge + width / 2
        }
        let left = min(max(0, Int(position)), centers.count - 2)
        let center = centers[left] + (centers[left + 1] - centers[left]) * (position - CGFloat(left))
        for i in subviews.indices {
            subviews[i].place(at: CGPoint(x: bounds.midX + centers[i] - center, y: bounds.midY),
                              anchor: .center, proposal: .init(width: widths[i], height: bounds.height))
        }
    }
}

/// One turn per mode leaves the real engraved face upright at every stop.
struct HomeZapArt: View, Animatable {
    var position: CGFloat
    let count: Int
    let diameter: CGFloat
    let illuminated: Bool
    let reduceMotion: Bool
    /// Additional rotation on the same vertical axis, independent of mode selection.
    var spin: CGFloat = 0
    /// Only idle Home supplies a pose. The surrounding controls and light stay fixed.
    var tilt: CGSize = .zero
    var softHalo = false

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGSize.AnimatableData> {
        get { .init(.init(position, spin), tilt.animatableData) }
        set {
            position = newValue.first.first
            spin = newValue.first.second
            tilt.animatableData = newValue.second
        }
    }

    var modelTilt: SIMD2<Float> {
        guard !reduceMotion else { return .zero }
        return SIMD2<Float>(Float(tilt.width), Float(tilt.height)) * (3 * .pi / 180)
    }

    var modelAngle: Float {
        guard !reduceMotion else { return 0 }
        let bounded = min(max(0, position), CGFloat(max(0, count - 1)))
        let fraction = Float(bounded - floor(bounded))
        // Ease the tilt at either end of the carousel where no mode can be selected.
        return Float(spin) - 2 * .pi * (fraction + Float(position - bounded) * 0.18)
    }

    private func halo(_ light: Color) -> some View {
        let radius = diameter * (softHalo ? 0.79 : 0.74)
        let gradient = softHalo ? Gradient(stops: [
            .init(color: light.opacity(0.26), location: 0),
            .init(color: light.opacity(0.115), location: 0.46),
            .init(color: light.opacity(0.032), location: 0.75),
            .init(color: light.opacity(0.006), location: 0.91),
            .init(color: light.opacity(0), location: 1)
        ]) : Gradient(colors: [light.opacity(0.31), light.opacity(0.13), .clear])
        return RadialGradient(gradient: gradient, center: .center,
                              startRadius: diameter * 0.32, endRadius: radius)
            .frame(width: radius * 2, height: radius * 2)
    }

    var body: some View {
        let bounded = min(max(0, position), CGFloat(max(0, count - 1)))
        let lower = Int(bounded)
        let fraction = Float(bounded - CGFloat(lower))
        let start = HomeLight.rgb(lower)
        let light = start + (HomeLight.rgb(lower + 1) - start) * fraction
        let angle = modelAngle
        let canvas = diameter * HomeZapRenderer.canvasScale
        ZStack {
            if illuminated {
                ForEach(lower..<min(count, lower + 2), id: \.self) { index in
                    let distance = CGFloat(index) - position
                    let proximity = max(0, 1 - abs(distance))
                    halo(HomeLight.color(index))
                        .opacity(min(1, 2 * proximity))
                        .scaleEffect(1 + 0.12 * CGFloat(abs(sin(angle))))
                        .offset(x: distance * diameter * 0.65, y: -diameter * 0.06)
                }
            }
            HomeZapModel(angle: angle, light: illuminated ? light : .zero, tilt: modelTilt)
                .frame(width: canvas, height: canvas)
        }
        .frame(width: diameter, height: diameter)
    }
}
