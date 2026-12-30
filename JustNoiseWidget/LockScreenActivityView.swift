import SwiftUI

extension Text {
    // The Mac and Lock Screen may still display the last frame after dismissal.
    init(elapsedSince start: Date, finalDuration: String?) {
        if let finalDuration {
            self.init(verbatim: finalDuration)
        } else {
            self.init(timerInterval: start...Date.distantFuture, countsDown: false)
        }
    }
}

/// The system supplies the outer shape on the Lock Screen and in StandBy.
struct LockScreenActivityView: View {
    let modeName: String
    let startDate: Date
    let modeLight: SIMD3<Float>?
    var finalDuration: String? = nil
    var zap = Image("ActivityZap")

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isLuminanceReduced) private var dimmed

    private var light: Color {
        guard let rgb = modeLight else { return Color(white: 0.6) }
        return Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if typeSize < .xxLarge {
                HStack(spacing: 8) {
                    product.frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 3) {
                        title
                        hint
                    }
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    timer
                        .multilineTextAlignment(.trailing)
                        .frame(width: 108, alignment: .trailing)
                }
                .padding(.leading, 12)
                .padding(.trailing, 18)
                .frame(height: 108)
            }
            // Put the timer on its own line before sacrificing the mode or the hint.
            HStack(spacing: 12) {
                if typeSize < .xxLarge {
                    product.frame(width: 68, height: 68)
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                        .fixedSize(horizontal: false, vertical: true)
                    timer
                    hint
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, typeSize >= .xxLarge ? 22 : 14)
            .padding(.vertical, 8)
            .frame(minHeight: typeSize >= .xxLarge ? 144 : 108)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .foregroundStyle(.white)
        .background {
            ZStack {
                Color(white: 0.052)
                EllipticalGradient(stops: [
                    .init(color: light.mix(with: .white, by: 0.35), location: 0),
                    .init(color: light, location: 0.28),
                    .init(color: light.opacity(0.35), location: 0.62),
                    .init(color: light.opacity(0), location: 1)
                ], center: UnitPoint(x: 0.5, y: 1.24), startRadiusFraction: 0, endRadiusFraction: 0.74)
                .opacity(dimmed ? 0.28 : 1)
            }
        }
    }

    private var product: some View {
        // A still from the Home mesh keeps the widget independent of Metal.
        zap.renderingMode(.original).resizable().scaledToFit()
            .shadow(color: light.opacity(dimmed ? 0 : 0.45), radius: 11, y: 3)
            .accessibilityHidden(true)
    }

    private var title: some View {
        Text(verbatim: finalDuration == nil ? "\(modeName) is on" : modeName)
            .font(.headline)
            .lineLimit(2)
            .minimumScaleFactor(0.82)
            .accessibilityAddTraits(.isHeader)
    }

    private var hint: some View {
        Text(finalDuration == nil ? "Scan your Zap to end" : "Session Complete")
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.88))
    }

    private var timer: some View {
        Text(elapsedSince: startDate, finalDuration: finalDuration)
            .font(.custom("Doto-Black", fixedSize: typeSize >= .xxLarge ? 34 : 30))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}
