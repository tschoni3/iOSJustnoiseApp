import SwiftUI

enum ZapTimerFont {
    static func font(size: CGFloat) -> Font {
        // Doto's default variable-font instance is Black. The reference uses Bold.
        guard let doto = UIFont(name: "Doto-Black", size: size) else {
            return .system(size: size, weight: .bold, design: .monospaced)
        }
        let descriptor = doto.fontDescriptor.addingAttributes([
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [0x77676874: 700]
        ])
        return Font(UIFont(descriptor: descriptor, size: size))
    }

    static func clock(_ elapsed: TimeInterval) -> String {
        let seconds = Int(max(0, elapsed))
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}

/// ContentView owns the session and decides when the disc can open Echo.
struct ActiveZapHome: View {
    let modeName: String?
    let modeIndex: Int
    let strict: Bool
    let elapsed: TimeInterval
    var hasSessionClock = true
    let history: [Session]
    let scan: () -> Void
    let hold: () -> Void
    let end: () -> Void
    #if ECHO_ENABLED
    @Environment(\.echoRubEntry) private var discovery
    #endif

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressing = false

    private var accent: Color { HomeLight.color(modeIndex) }
    private var canEnd: Bool { !hasSessionClock || AccidentalStopGuard.allowsStop(elapsedSeconds: elapsed) }
    private var panel: RoundedRectangle { RoundedRectangle(cornerRadius: 44, style: .continuous) }

    var body: some View {
        VStack(spacing: 16) {
            ViewThatFits(in: .vertical) {
                panelContents
                ScrollView { panelContents }
            }
            .background { lighting }
            .clipShape(panel)

            Button(action: end) {
                Text("Unzap Phone")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Color(white: 0.145), in: Capsule())
                    .overlay { Capsule().strokeBorder(.white.opacity(0.10)) }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canEnd)
            .opacity(canEnd ? 1 : 0.45)
            .padding(.horizontal, 12)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Color(white: 0.043).ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .principal) { JustNoiseWordmark.toolbar }
            ToolbarItem(placement: .navigationBarTrailing) { EmergencyUnzapButton() }
        }
        .toolbarTitleDisplayMode(.inline)
    }

    private var panelContents: some View {
        VStack(spacing: 12) {
            header.fixedSize(horizontal: false, vertical: true)
            GeometryReader { space in
                let diameter = max(44, min(220, space.size.width - 62, space.size.height - 20))
                disc(diameter: diameter, panelWidth: space.size.width + 32)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minHeight: 154, idealHeight: 154)
            ActiveSessionToday(history: history, elapsed: elapsed, accent: accent)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.top, typeSize.isAccessibilitySize ? 20 : 28)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                if strict {
                    Image(systemName: "lock.fill")
                        .accessibilityLabel("Strict Mode")
                }
                if let modeName {
                    Text("\(modeName) is on")
                } else {
                    Text("Phone Zapped")
                }
            }
            .font(.headline)
            .foregroundStyle(accent.mix(with: .white, by: 0.34))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            clock
            Text("Scan your Zap to end")
                .font(.subheadline)
                .foregroundStyle(Color(white: 0.76))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
    }

    private var clock: some View {
        let parts = ZapTimerFont.clock(elapsed).split(separator: ":")
        return GeometryReader { space in
            // Doto digits use 0.6 em each. Reserve space for two square-dot separators.
            let size = min(72, space.size.width / (0.6 * CGFloat(parts[0].count + 4) + 0.66))
            HStack(spacing: size * 0.095) {
                ForEach(parts.indices, id: \.self) { i in
                    if i != 0 {
                        VStack(spacing: size * 0.21) {
                            Rectangle().frame(width: size / 8, height: size / 8)
                            Rectangle().frame(width: size / 8, height: size / 8)
                        }
                    }
                    Text(verbatim: String(parts[i]))
                        .font(ZapTimerFont.font(size: size))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 76)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Elapsed time")
        .accessibilityValue(Text(verbatim: Duration.seconds(Int(max(0, elapsed)))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))))
    }

    @ViewBuilder private func disc(diameter: CGFloat, panelWidth: CGFloat) -> some View {
        #if ECHO_ENABLED
        if let discovery {
            EchoRubDisc(diameter: diameter, accent: accent, pointsPerTurn: HomeModeSwipe.pointsPerTurn(width: panelWidth),
                        discover: discovery.open) { spin in
                surface(diameter: diameter, spin: spin)
            }
            .id(discovery.identity)
        } else {
            surface(diameter: diameter)
        }
        #else
        surface(diameter: diameter)
        #endif
    }

    private func surface(diameter: CGFloat, spin: CGFloat = 0) -> some View {
        HomeZapArt(position: CGFloat(modeIndex), count: modeIndex + 1, diameter: diameter,
                   illuminated: true, reduceMotion: reduceMotion, spin: spin)
            .background {
                RadialGradient(colors: [accent.opacity(0.34), accent.opacity(0.15), .clear],
                               center: .center, startRadius: 0, endRadius: diameter * 0.95)
                    .frame(width: diameter * 1.9, height: diameter * 1.9)
                    .allowsHitTesting(false)
            }
            .scaleEffect(pressing && !reduceMotion ? 0.965 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: pressing)
            .contentShape(Circle())
            .onTapGesture { if canEnd { scan() } }
            .onLongPressGesture(pressing: { pressing = $0 }, perform: hold)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Unzap Phone")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if canEnd { scan() } }
            .disabled(!canEnd)
            .coachMarkTarget(id: "scan")
    }

    private var lighting: some View {
        ZStack {
            panel.fill(Color(white: 0.035)
                .shadow(.inner(color: accent.opacity(0.25), radius: 32))
                .shadow(.inner(color: accent.opacity(0.35), radius: 7, y: -2)))
                .overlay(accent.opacity(0.065))
            EllipticalGradient(stops: [
                .init(color: accent.mix(with: .white, by: 0.34), location: 0),
                .init(color: accent, location: 0.28),
                .init(color: accent.opacity(0.30), location: 0.62),
                .init(color: .clear, location: 1)
            ], center: UnitPoint(x: 0.5, y: 1.08), endRadiusFraction: 0.68)
            panel.strokeBorder(accent.mix(with: .white, by: 0.34).opacity(0.35), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

#Preview("Active session") {
    NavigationStack {
        ActiveZapHome(modeName: "Work", modeIndex: 0, strict: false, elapsed: 2721, history: [],
                      scan: {}, hold: {}, end: {})
    }
    .environmentObject(NFCViewModel())
    .preferredColorScheme(.dark)
}
