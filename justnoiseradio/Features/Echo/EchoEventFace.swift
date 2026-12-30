#if ECHO_ENABLED
import SwiftUI

/// The live event and its Gem use the same face, including the contributor's ink.
struct EchoEventFace: View {
    let event: EchoEvent
    let pick: String
    let ending: String
    let sketch: EchoSketch?
    let mark: String?
    let flipped: Bool
    let readOnly: Bool
    var composing = false
    let onAction: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    private var pine: Color { EchoPalette.rgb(0x203C34) }
    private var drawn: Bool { sketch?.isEmpty == false }
    private var answered: Bool { !pick.isEmpty || !ending.isEmpty }
    private var simple: Bool { !answered && (event.type == .pause || event.type == .social) }
    private var interactive: Bool { !readOnly || simple }
    // Keep the paper, corners and sticker stable. Only a new contribution
    // changes the content's identity, never a flip, edit, or reaction.
    private var response: [String] { readOnly || reduced ? [] : [pick, ending] }

    static var sky: Image { Image("EchoSky") }

    static func wash(event: EchoEvent) -> Color { EchoPalette.rgb(event.wash) }

    static func art(event: EchoEvent, pick: String) -> Image {
        switch event.title {
        case "Cold Call": return Image("EchoFridge")
        case "Shoe Tunes": return Image("EchoDisco")
        case "Open Late": return Image("EchoFirefly")
        case "Cat for Mayor": return Image("EchoNightCat")
        case "Night Shift" where !pick.isEmpty:
            let subject = pick.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            if subject.contains(#/gluhwurm|gluehwuerm|firefl|glow.?worm/#) { return Image("EchoFirefly") }
            if subject.contains(#/kuhlschrank|kuehlschrank|fridge|refrigerator/#) { return Image("EchoFridge") }
            if subject.contains(#/dis[ck]okugel|disco.?ball/#) { return Image("EchoDisco") }
            if subject.contains(#/katze|kater|mieze|\bcat\b|kitten|kitty/#) { return Image("EchoNightCat") }
        default: break
        }
        return Image(event.art.asset)
    }

    var body: some View {
        GeometryReader { proxy in
            EchoPaperTurn(degrees: flipped ? 180 : 0) { back in
                paper(size: proxy.size, back: back)
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.49), value: flipped)
        }
    }

    private func paper(size: CGSize, back: Bool) -> some View {
        let edge = RoundedRectangle(cornerRadius: 24, style: .circular)
        return edge
            .fill(Self.wash(event: event))
            .shadow(color: .black.opacity(0.10), radius: 11, y: 8)
            .overlay(edge.strokeBorder(pine.opacity(0.06)))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .circular)
                    .strokeBorder(pine.opacity(0.33)).padding(9)
            }
            .overlay(alignment: .topLeading) { corner }
            .overlay(alignment: .bottomTrailing) { corner }
            .overlay {
                ZStack {
                    ViewThatFits(in: .vertical) {
                        page(size: size, back: back, compact: false)
                        page(size: size, back: back, compact: true)
                        // Long live replies and accessibility sizes must remain readable.
                        ScrollView {
                            page(size: size, back: back, compact: true)
                        }
                    }
                    .id(response)
                    .transition(EchoReplyTransition(enabled: !readOnly && !reduced))
                }
                .animation(readOnly || reduced ? nil : .easeOut(duration: 0.18), value: response)
                .clipShape(edge)
            }
            .overlay(alignment: .topTrailing) { sticker }
            .foregroundStyle(pine)
    }

    private var corner: some View {
        Image("EchoFaceShine").resizable().frame(width: 13, height: 13)
            .padding(19).accessibilityHidden(true)
    }

    private var sticker: some View {
        ZStack {
            if let mark, !mark.isEmpty {
                Text(verbatim: mark).font(.system(size: 25)).frame(width: 44, height: 44)
                    .background(EchoPalette.rgb(0xFFFAF0), in: Circle())
                    .overlay(Circle().strokeBorder(pine.opacity(0.06)))
                    .shadow(color: pine.opacity(0.18), radius: 4, y: 3)
                    .rotationEffect(.degrees(10))
                    .id(mark)
                    .transition(reduced ? .opacity : .scale(scale: 0.25).combined(with: .offset(x: -56, y: 56)))
            }
        }
        .animation(reduced ? nil : .spring(duration: 0.4, bounce: 0.28), value: mark)
        .offset(x: 14, y: 15)
        .allowsHitTesting(false)
    }

    private func actionTitle(back: Bool) -> String {
        if answered { return "React to your card" }
        if event.type == .play { return "Play along" }
        if event.type == .draw {
            if drawn { return "Edit sketch" }
            return event.title == "Sky Doodle" ? "Draw in the sky" : "Start drawing"
        }
        if back { return "Turn back" }
        return event.title == "Color Hunt" || event.title == "Sound Check" ? "Found three" : "Flip card"
    }

    private func action(back: Bool) -> some View {
        let light = simple || (drawn && event.type == .draw)
        let icon = simple ? "EchoFaceTurn" : event.type == .draw ? "EchoFaceDoodle" : "EchoFacePen"
        return HStack(spacing: 7) {
            Image(icon).resizable().frame(width: 18, height: 18)
            Text(verbatim: actionTitle(back: back)).tracking(-0.4)
        }
        .font(.system(size: light ? 14 : 16, weight: .semibold))
        .foregroundStyle(light ? pine : EchoPalette.rgb(0xFFFDF3))
        .padding(.horizontal, light ? 17 : 21)
        .frame(minHeight: 44)
        .background(light ? pine.opacity(0.06) : pine, in: Capsule())
        .accessibilityHidden(true)
    }

    private var rule: some View {
        HStack(spacing: 10) {
            Rectangle().frame(width: 36, height: 1).opacity(0.37)
            Image("EchoFaceShine").resizable().frame(width: 14, height: 14)
            Rectangle().frame(width: 36, height: 1).opacity(0.37)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var illustration: some View {
        if let sketch, !sketch.isEmpty {
            EchoEventSketch(event: event, pick: pick, sketch: sketch)
        } else {
            Self.art(event: event, pick: pick).resizable().scaledToFit().accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func page(size: CGSize, back: Bool, compact: Bool) -> some View {
        let result = answered && !back
        let caption = result && !(drawn && event.type == .draw) ? event.front : ""
        let quote = result && !ending.isEmpty && !pick.isEmpty ? "“\(pick)”" : ""
        let line = result ? (ending.isEmpty ? pick : ending)
            : ((back && !answered) || (drawn && event.type == .draw) ? event.back : event.front)
        let fullSize = min(result ? 20.5 : 23, max(19, size.width * 0.066))
        let typeSize = min(fullSize, line.count > 88 ? 16 : compact || line.count > 69 ? 17 : 23)
        let fraction: CGFloat = drawn ? (result ? 0.40 : 0.49) : result ? 0.36 : 0.45
        let artHeight = max(28, (size.height - 58) * (compact ? 0.2 : fraction))
        let content = VStack(spacing: compact ? 6 : result ? 10 : 12) {
            illustration.frame(height: artHeight)
            if !caption.isEmpty {
                Text(verbatim: caption).font(.subheadline).tracking(-0.35)
            }
            rule
            if !quote.isEmpty {
                Text(verbatim: quote).font(.custom("Georgia-Italic", size: compact ? 16 : 18, relativeTo: .body))
                    .tracking(-0.25)
            }
            Text(verbatim: line).font(.custom("Georgia", size: typeSize, relativeTo: .body))
                .tracking(-0.5)
                .modifier(EchoReplyLine())
            if interactive && !composing && !answered { action(back: back).padding(.top, 3) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, size.width * 0.09)
        .padding(.vertical, compact ? 22 : 29)
        .frame(maxWidth: .infinity, minHeight: size.height)
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        if composing {
            content.accessibilityElement(children: .combine)
                .onTapGesture(perform: onAction)
        } else if interactive {
            Button(action: onAction) { content }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: actionTitle(back: back)))
                .accessibilityValue(Text(verbatim: [caption, quote, line, drawn ? "Your drawing" : ""]
                    .filter { !$0.isEmpty }.joined(separator: " ")))
        } else {
            content.accessibilityElement(children: .combine)
        }
    }
}

private extension EnvironmentValues {
    @Entry var echoReplyArriving = false
}

/// The previous contents soften away before the illustration and quote rise.
/// The transition is driven by the live answer, not by opening a view.
private struct EchoReplyTransition: Transition {
    let enabled: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let incoming = enabled && phase == .willAppear
        let outgoing = enabled && phase == .didDisappear
        content
            .environment(\.echoReplyArriving, incoming)
            .opacity(incoming || outgoing ? 0 : 1)
            .scaleEffect(outgoing ? 0.97 : 1)
            .offset(y: incoming ? 8 : outgoing ? -4 : 0)
            .animation(outgoing ? .easeOut(duration: 0.18)
                       : .timingCurve(0.2, 0.8, 0.24, 1, duration: 0.32).delay(0.15), value: phase)
    }
}

private struct EchoReplyLine: ViewModifier {
    @Environment(\.echoReplyArriving) private var arriving

    func body(content: Content) -> some View {
        content.opacity(arriving ? 0 : 1)
            .offset(y: arriving ? 12 : 0)
            .animation(.timingCurve(0.2, 0.8, 0.24, 1, duration: 0.45).delay(0.31), value: arriving)
    }
}

/// Switch sides at the edge, so neither the text nor the artwork ever appears mirrored.
private struct EchoPaperTurn<Face: View>: View, Animatable {
    var degrees: Double
    let content: (Bool) -> Face
    var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    var body: some View {
        let back = degrees >= 90
        content(back)
            .scaleEffect(1 - 0.04 * sin(degrees * .pi / 180))
            .rotation3DEffect(.degrees(back ? degrees - 180 : degrees), axis: (x: 0, y: 1, z: 0))
    }
}

/// One 250 × 200 coordinate space for the editor, finished card and saved Gem.
struct EchoEventSketch: View {
    let event: EchoEvent
    let pick: String
    let sketch: EchoSketch
    var pending: EchoSketch.Stroke? = nil

    static func ink(_ pen: EchoSketch.Ink) -> Color {
        switch pen {
        case .green: EchoPalette.rgb(0x213C35)
        case .orange: EchoPalette.rgb(0xD45728)
        case .blue: EchoPalette.rgb(0x6051AD)
        }
    }

    var body: some View {
        Canvas { context, size in
            for stroke in sketch.strokes { Self.trace(stroke, in: &context, size: size) }
            if let pending { Self.trace(pending, in: &context, size: size) }
        }
        .background(alignment: .bottomTrailing) {
            if event.type == .draw {
                EchoEventFace.sky.resizable().scaledToFit()
            } else if event.type == .play, !pick.isEmpty {
                GeometryReader { proxy in
                    EchoEventFace.art(event: event, pick: pick).resizable().scaledToFit()
                        .frame(width: proxy.size.width * 0.416)
                        .position(x: proxy.size.width * 0.8, y: proxy.size.height * 0.825)
                }
            }
        }
        .aspectRatio(1.25, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Your drawing").accessibilityAddTraits(.isImage)
    }

    private static func trace(_ stroke: EchoSketch.Stroke, in context: inout GraphicsContext, size: CGSize) {
        guard let first = stroke.points.first else { return }
        let width = size.width * 3.2 / 250
        let radius = width / 2
        // Keep the round caps inside the canvas, including taps on its edges.
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(size.width - radius, max(radius, p.x * size.width)),
                    y: min(size.height - radius, max(radius, p.y * size.height)))
        }
        let start = point(first)
        if stroke.points.count == 1 {
            let dot = CGRect(x: start.x - radius, y: start.y - radius, width: width, height: width)
            context.fill(Path(ellipseIn: dot), with: .color(ink(stroke.ink)))
            return
        }
        var path = Path()
        path.move(to: start)
        for p in stroke.points.dropFirst() { path.addLine(to: point(p)) }
        context.stroke(path, with: .color(ink(stroke.ink)),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

#Preview("Echo · Event and saved Gem") {
    ScrollView {
        VStack(spacing: 28) {
            EchoEventFace(event: EchoEvent.all[0], pick: "", ending: "", sketch: nil,
                          mark: nil, flipped: false, readOnly: false, onAction: {})
                .frame(width: 330, height: 456)
            EchoEventFace(event: EchoEvent.all[0], pick: "The light in the fridge",
                          ending: "The door shuts. Instant new moon.", sketch: nil,
                          mark: "🧡", flipped: false, readOnly: true, onAction: {})
                .frame(width: 310, height: 330)
        }.padding()
    }
}
#endif
