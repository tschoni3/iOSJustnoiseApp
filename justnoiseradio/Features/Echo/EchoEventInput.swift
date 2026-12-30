#if ECHO_ENABLED
import SwiftUI

struct EchoEventInput: View {
    @Bindable var session: EchoSession
    let game: EchoEventRound
    let focused: FocusState<Bool>.Binding
    let cancel: () -> Void
    private var voice: EchoDictation { session.voice }
    private var playing: Bool { game.event?.type == .play }
    private var disabled: Bool { !session.canSend || session.eventWordsTooLong }

    var body: some View {
        HStack(spacing: 7) {
            Button(action: cancel) {
                Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Cancel input")
            HStack(spacing: 1) {
                TextField(playing ? "Your pick…" : "Your thought…", text: Binding(
                    get: { session.visibleDraft },
                    set: session.editEventWords), axis: .vertical)
                    .focused(focused)
                    .font(.system(size: 16)).lineLimit(1...3)
                    .accessibilityLabel("Your idea").accessibilityIdentifier("echo.idea")
                    .padding(.leading, 11)
                    .disabled(voice.isActive || session.busy)
                Button {
                    focused.wrappedValue = false
                    game.error = nil
                    if voice.isListening { voice.stop() }
                    else { session.dictate() }
                } label: {
                    Group {
                        if voice.isListening {
                            Label("Stop", systemImage: "stop.fill").font(.footnote.weight(.semibold))
                                .foregroundStyle(EchoPalette.inkOrange)
                        } else if voice.isActive {
                            ProgressView()
                        } else { Image(systemName: "mic").font(.system(size: 19, weight: .medium)) }
                    }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(voice.isListening ? "Stop" : voice.isActive ? "Finishing" : "Speak")
                .disabled(session.busy || (voice.isActive && !voice.isListening))
                Button {
                    focused.wrappedValue = false
                    session.submitEvent()
                } label: {
                    Image(systemName: "arrow.up").font(.system(size: 19, weight: .semibold))
                        .frame(width: 45, height: 45)
                        .foregroundStyle(disabled ? EchoPalette.muted : .black)
                        .background(disabled ? EchoPalette.line : EchoPalette.rgb(0xFFD019), in: Circle())
                }
                .accessibilityLabel(playing ? "Finish the story" : "Keep this thought")
                .disabled(disabled)
            }
            .padding(4)
            .background(EchoPalette.userBubble, in: RoundedRectangle(cornerRadius: 27))
        }
    }
}

struct EchoTakeMeter: View {
    let voice: EchoDictation
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        HStack(spacing: 3) {
            if voice.isListening {
                ForEach(0..<7, id: \.self) { i in
                    let read = voice.levels.count - 1 - abs(i - 3)
                    let level = read >= 0 ? voice.levels[read] : 0
                    Capsule().fill(EchoPalette.orange)
                        .frame(width: 4, height: reduced ? 8 : 4 + 23 * level)
                        .animation(reduced ? nil : .easeOut(duration: 0.09), value: level)
                }
            } else {
                Text(voice.isFinishing ? "Finishing…" : "Starting…")
            }
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel(voice.isListening ? "Listening on this iPhone" : voice.isFinishing ? "Finishing" : "Starting")
    }
}

struct EchoEventPad: View {
    let event: EchoEvent
    let pick: String
    @Binding var sketch: EchoSketch
    @State private var pen = EchoSketch.Ink.green
    @State private var pending: EchoSketch.Stroke?
    @GestureState private var moving = false

    var body: some View {
        VStack(spacing: 12) {
            Text(event.type == .draw ? event.front : "Add a sketch")
                .font(.system(size: 15, weight: .semibold))
                .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.85)
            EchoEventSketch(event: event, pick: pick, sketch: sketch, pending: pending)
                .background(Color.white.opacity(0.65))
                .clipShape(RoundedRectangle(cornerRadius: 15))
                .overlay {
                    GeometryReader { proxy in
                        Color.clear.contentShape(Rectangle()).gesture(draw(in: proxy.size))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Draw on your card")
                .accessibilityIdentifier("echo.canvas")
                .accessibilityAddTraits(.allowsDirectInteraction)
            HStack(spacing: 7) {
                ForEach(EchoSketch.Ink.allCases, id: \.self) { ink in
                    Button { pen = ink } label: {
                        Circle().fill(EchoEventSketch.ink(ink)).frame(width: 21, height: 21)
                            .overlay { if pen == ink { Circle().stroke(lineWidth: 2).padding(-5) } }
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(ink == .green ? "Pine" : ink == .orange ? "Orange" : "Violet")
                    .accessibilityAddTraits(ink == pen ? .isSelected : [])
                }
                Button { _ = sketch.strokes.popLast() } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
                }.accessibilityLabel("Undo stroke").disabled(sketch.isEmpty)
            }
        }
        .padding(20)
        .foregroundStyle(EchoPalette.rgb(0x203C34))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(EchoEventFace.wash(event: event), in: RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(.black.opacity(0.22)).padding(9).allowsHitTesting(false) }
        .onChange(of: moving) { _, active in if !active { pending = nil } }
    }

    private func draw(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($moving) { _, active, _ in active = true }
            .onChanged { value in
                guard size.width > 0, size.height > 0, sketch.strokes.count < 150 else { return }
                let point = CGPoint(x: min(1, max(0, value.location.x / size.width)),
                                    y: min(1, max(0, value.location.y / size.height)))
                if pending == nil { pending = .init(ink: pen, points: []) }
                if let last = pending?.points.last,
                   hypot((last.x - point.x) * size.width, (last.y - point.y) * size.height) < 1 { return }
                pending?.points.append(point)
            }
            .onEnded { _ in
                if let pending { sketch.strokes.append(pending) }
                pending = nil
            }
    }
}
#endif
