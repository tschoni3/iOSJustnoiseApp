#if ECHO_ENABLED
import SwiftUI
import UIKit

/// A completed deck stays closed for this account and Zap, including after relaunch.
@MainActor
final class EchoReturnGate: ObservableObject {
    static let shared = EchoReturnGate()
    private var current: EchoIdentity?
    @Published private(set) var exhausted: EchoIdentity?

    func reconcile(_ identity: EchoIdentity?) {
        guard current != identity else { return }
        current = identity
        exhausted = nil
        guard let identity else { return }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if Self.isFinished(identity, support: support) { retire(identity) }
    }

    static func isFinished(_ identity: EchoIdentity, support: URL) -> Bool {
        guard var progress = try? EchoDrawStore(owner: identity.accountID, support: support).load() else { return false }
        progress.start(identity)
        return progress.finished
    }

    func retire(_ identity: EchoIdentity) {
        if identity == current { exhausted = identity }
    }
}

struct EchoZapCardView: View {
    let session: EchoSession
    @Bindable var game: EchoEventRound
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shuffleTrigger = 0
    @Environment(\.scenePhase) private var scenePhase
    @State private var reveal: EchoDeckMotion?
    @State private var reacting = false
    @State private var shelf = false
    @State private var preview: EchoGem?
    @State private var previewBack = false
    @State private var deleting = false
    @State private var leaving: Exit?
    @State private var departed: EchoCard?
    @State private var page = 0
    @FocusState private var focused: Bool
    private enum Exit { case gem, discard }
    private var editing: Bool { preview == nil && game.editor != nil }
    private var compact: Bool { editing && game.editor == .words }
    private var transition: Animation { reduced ? .linear(duration: 0.1) : .spring(duration: 0.36, bounce: 0.15) }
    private var empty: Bool { game.event == nil && preview == nil && departed == nil }
    private var line: String? { game.error }

    var body: some View {
        GeometryReader { area in
            let pad = area.size.width * 0.057
            VStack(spacing: 0) {
                header.padding(.horizontal, 17)
                if session.support {
                    Spacer()
                    Text(verbatim: session.reflection ?? EchoPolicy.supportText(language: session.language))
                        .font(.title3).padding(25)
                    Spacer()
                } else if game.storageError {
                    Spacer()
                    Text("Couldn’t open the deck.").padding()
                    Button("Try again") { session.retryEventStorage() }.buttonStyle(EchoPill(primary: true)).padding()
                    Spacer()
                } else if empty && game.progress.finished {
                    Spacer()
                    Button("Your Gems") { openShelf() }.buttonStyle(EchoPill()).padding()
                    Spacer()
                } else {
                    ZStack {
                        if empty {
                            EchoShuffleDeck(second: game.progress.count == 1, shuffleTrigger: shuffleTrigger,
                                            onShuffle: game.shuffle, reveal: $reveal)
                        }
                        if !empty || reveal != nil {
                            revealedCard(area.size)
                                .padding(.horizontal, pad)
                                .padding(.bottom, 8)
                                .opacity(empty ? 0 : 1)
                                .allowsHitTesting(!empty)
                                .accessibilityHidden(empty)
                        }
                    }
                }
            }
            .frame(width: area.size.width, height: area.size.height)
            .disabled(leaving != nil || shelf)
            .accessibilityHidden(shelf)
            .overlay {
                if shelf {
                    ZStack(alignment: .topTrailing) {
                        Color.black.opacity(0.13).ignoresSafeArea().onTapGesture { shelf = false }
                        EchoGemPocket(session: session, page: $page, close: { shelf = false }) { gem in
                            preview = gem
                            previewBack = gem.card.reaction?.flipped ?? false
                            deleting = false
                            shelf = false
                        }
                        .frame(maxWidth: 350)
                        .padding(.horizontal, 16).padding(.top, 60)
                        .transition(.scale(scale: 0.88, anchor: .topTrailing).combined(with: .opacity))
                    }
                }
            }
            .animation(transition, value: shelf)
        }
        .frame(maxWidth: 480, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background(EchoPalette.paper.ignoresSafeArea())
        .foregroundStyle(EchoPalette.ink)
        .buttonStyle(.plain)
        .task(id: reveal?.id) { [run = reveal] in
            guard let run else { return }
            defer { if reveal?.id == run.id { reveal = nil } }
            // The deck and the pre-laid-out face share a clock. Only commit
            // at the edge, so leaving before that point costs no draw.
            if !reduced {
                do { try await Task.sleep(for: .seconds(max(0, run.duration + run.start.timeIntervalSinceNow))) }
                catch { return }
            }
            guard !Task.isCancelled, reveal?.id == run.id, scenePhase == .active,
                  !shelf, empty, session.dialog == nil else { return }
            session.drawEvent()
            guard game.event != nil, !reduced else { return }
            let remaining = run.duration + EchoRevealFrame.finish + run.start.timeIntervalSinceNow
            try? await Task.sleep(for: .seconds(max(0, remaining)))
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { reveal = nil } }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onChange(of: session.dialog) { _, value in
            if value != nil {
                reveal = nil
                focused = false
            }
        }
        .onChange(of: game.editor) { _, value in if value == nil { focused = false } }
        .onChange(of: session.gems) { _, next in
            if let preview, !next.contains(preview) { self.preview = nil }
        }
        .onChange(of: session.voice.isActive) { _, active in if active { focused = false } }
        .accessibilityAction(.escape) { if shelf { shelf = false } else { back() } }
    }

    private func back() {
        reveal = nil
        focused = false
        if preview != nil { preview = nil; deleting = false }
        else { session.leave() }
    }

    private func openShelf() {
        guard !session.busy, !session.voice.isActive else { return }
        reveal = nil
        focused = false
        reacting = false
        session.reload()
        page = 0
        shelf = true
    }

    private var header: some View {
        HStack {
            Button(action: back) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold))
                    Text(preview == nil ? "Zap" : "Back")
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel(preview == nil ? "Back to Zap" : "Back")
            Spacer()
            Button(action: openShelf) {
                HStack(spacing: 5) {
                    Image(systemName: session.gems.isEmpty ? "bookmark" : "bookmark.fill")
                    Text("Gems")
                }.frame(minHeight: 44).contentShape(Rectangle())
            }.accessibilityLabel("Gems")
                .disabled(session.busy || session.voice.isActive)
        }
        .font(.system(size: 15, weight: .semibold))
        .frame(height: compact ? 48 : 64)
        .overlay {
            let avatar = VStack(spacing: 2) {
                EchoPresence(voice: session.voice, size: compact ? 30 : 37, rings: false)
                    .rotationEffect(.degrees(!reduced && session.thinking ? -9 : 0))
                    .animation(reduced ? nil : transition, value: session.thinking)
                Text(verbatim: session.name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
            }.frame(maxWidth: 125).contentShape(Rectangle())
            if empty && !game.progress.finished {
                Button { shuffleTrigger += 1 } label: { avatar }
                    .accessibilityLabel("Shuffle with Echo")
                    .contextMenu { settings }
            } else {
                Menu { settings } label: { avatar }
                    .menuIndicator(.hidden).accessibilityLabel("Echo options")
                    .disabled(session.busy || session.voice.isActive)
            }
        }
    }

    @ViewBuilder private var settings: some View {
        Button("AI & privacy", systemImage: "sparkles") {
            if session.hasDraft { game.parked = true }
            session.dialog = .how
        }
        Button("Rename", systemImage: "pencil") { session.dialog = .rename }
    }

    private func revealedCard(_ size: CGSize) -> some View {
        TimelineView(.animation(paused: reveal == nil || reduced)) { clock in
            let elapsed = reveal.map { clock.date.timeIntervalSince($0.start) - $0.duration }
            let frame = EchoRevealFrame(elapsed: reduced ? EchoRevealFrame.finish : elapsed ?? EchoRevealFrame.finish)
            let pose = frame.paper
            VStack(spacing: 0) {
                face
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .scaleEffect(pose.scale)
                    .rotationEffect(.degrees(pose.roll))
                    .rotation3DEffect(.degrees(pose.yaw), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
                    .overlay(alignment: .topTrailing) {
                        if frame.elapsed >= 0.35 && frame.elapsed < EchoRevealFrame.finish {
                            EchoDrawGlints(elapsed: frame.elapsed - 0.35)
                        }
                    }
                    .rotation3DEffect(.degrees(!reduced && leaving == .discard ? -90 : 0), axis: (x: 0, y: 1, z: 0))
                    .scaleEffect(reduced ? 1 : leaving == .gem ? 0.035 : leaving == .discard ? 0.67 : 1)
                    .rotationEffect(.degrees(!reduced && leaving == .gem ? 9 : 0))
                    .offset(x: !reduced && leaving == .gem ? size.width * 0.36 : 0,
                            y: !reduced && leaving == .gem ? -(size.height / 2 - 18) : 0)
                    .opacity(leaving == .gem || (reduced && leaving != nil) ? 0 : 1)
                    .padding(.top, compact ? 3 : 16)
                    .allowsHitTesting(frame.elapsed >= 0.13)
                ZStack { note }.frame(minHeight: compact ? 38 : 57)
                    .opacity(frame.note).offset(y: 9 * (1 - frame.note))
                    .allowsHitTesting(frame.note > 0.5).accessibilityHidden(frame.note <= 0.5)
                bar.frame(minHeight: 52)
                    .opacity(frame.buttons).offset(y: 8 * (1 - frame.buttons))
                    .allowsHitTesting(frame.buttons > 0.5).accessibilityHidden(frame.buttons <= 0.5)
            }
        }
    }

    // Warm up the exact same view during the lift. The pending event stays
    // invisible and inaccessible until the draw has succeeded.
    private var pendingEvent: EchoEvent? {
        guard empty, reveal != nil else { return nil }
        return game.progress.remaining.first.flatMap(EchoEvent.named)
    }

    @ViewBuilder private var face: some View {
        if let preview {
            if let event = preview.card.event, let reply = preview.card.reaction {
                EchoEventFace(event: event, pick: reply.words, ending: reply.ending, sketch: preview.card.sketch,
                              mark: reply.mark, flipped: previewBack, readOnly: true) { previewBack.toggle() }
            } else {
                EchoOlderGem(card: preview.card)
            }
        } else if let event = departed?.event ?? game.event ?? pendingEvent {
            if game.editor == .sketch {
                EchoEventPad(event: event, pick: game.pick, sketch: $game.ink)
            } else {
                let response = departed?.reaction
                EchoEventFace(event: event, pick: response?.words ?? game.pick, ending: response?.ending ?? game.ending,
                              sketch: departed?.sketch ?? game.sketch, mark: response?.mark ?? game.mark,
                              flipped: response?.flipped ?? game.flipped, readOnly: false, composing: compact) {
                    guard !editing else { focused = false; return }
                    guard !reacting else { withAnimation(transition) { reacting = false }; return }
                    if !game.pick.isEmpty { withAnimation(transition) { reacting.toggle() } }
                    else if event.type == .play { write() }
                    else if event.type == .draw { sketch() }
                    else { game.flipped.toggle() }
                }
                .id(event.title)
                .disabled(session.busy || session.voice.isActive)
            }
        }
    }

    @ViewBuilder private var note: some View {
        Group {
            if preview != nil {
                if session.writeFailed { Text("Couldn’t remove this Gem. Try again.") }
                else { Text(deleting ? "Remove this Gem from your collection?" : "Saved to Gems") }
            } else if let line {
                Text(verbatim: line)
            } else if compact {
                if session.thinking { HStack { ProgressView(); Text("One last line…") } }
                else if session.voice.isActive { EchoTakeMeter(voice: session.voice) }
                else if session.eventWordsTooLong { Text("Shorten your idea to 64 characters.") }
                else if let notice = session.voice.notice { Text(verbatim: notice) }
                else { Text(verbatim: game.event?.type == .play ? game.event?.back ?? "" : "Add a few words to your card.") }
            } else if game.editor == .sketch {
                if game.ink.strokes.count >= 150 { Text("Undo a stroke to keep drawing.") }
                else { Text(verbatim: game.ink.isEmpty ? sketchHint : "A little more, or done?") }
            } else if !reacting {
                VStack(spacing: 0) {
                    if game.local && session.aiEnabled { Text("Offline ending").font(.caption) }
                    if game.progress.count == 1 {
                        Button { finish(save: false) } label: {
                            Label(game.edited || session.hasDraft ? "Discard & shuffle" : "Shuffle again",
                                  systemImage: "shuffle").frame(minHeight: 44)
                        }
                    }
                }
            }
        }
        .font(.system(size: 15, weight: .medium))
        .multilineTextAlignment(.center)
        .foregroundStyle(EchoPalette.muted)
        .opacity(leaving == nil ? 1 : 0)
    }

    private var sketchHint: String {
        switch game.event?.title {
        case "One Line": return "Even a tiny pair of wings will do."
        case "Cloud Walker": return "What’s on the other end of the leash?"
        case "Sky Doodle": return "A bird? A UFO? Your call."
        default: return "Draw right on the card."
        }
    }

    @ViewBuilder private var bar: some View {
        Group {
            if preview != nil { previewActions }
            else if game.editor == .words {
                EchoEventInput(session: session, game: game, focused: $focused, cancel: cancel)
            } else if game.editor == .sketch {
                HStack(spacing: 10) {
                    Button("Cancel", action: cancel).modifier(EchoEventButton(primary: false))
                    Button {
                        game.sketch = game.ink.isEmpty ? nil : game.ink
                        game.editor = nil
                        game.flipped = false
                    } label: { Label("Done", systemImage: "checkmark") }
                        .modifier(EchoEventButton(primary: true))
                        .disabled(game.ink.isEmpty && game.sketch == nil)
                }
            } else if reacting {
                reactionActions
            } else {
                HStack(spacing: 10) {
                    Button { withAnimation(transition) { reacting = true } } label: {
                        HStack(spacing: 6) {
                            if let mark = game.mark { Text(verbatim: mark) }
                            else { Image(systemName: "face.smiling") }
                            Text("React")
                        }.font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                    }.accessibilityLabel("React to card")
                    Button { finish(save: true) } label: {
                        Label("Save as Gem", systemImage: "bookmark")
                    }.modifier(EchoEventButton(primary: true, quiet: !game.edited))
                }
            }
        }.opacity(leaving == nil ? 1 : 0)
    }

    private var reactionActions: some View {
        HStack(spacing: 8) {
            Button { withAnimation(transition) { reacting = false } } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }.accessibilityLabel("Close reactions")
            Button(action: write) {
                Label(!game.pick.isEmpty ? "Edit words" : game.event?.type == .play ? "My pick" : "Add words",
                      systemImage: "pencil")
            }.modifier(EchoEventButton(primary: false))
            Button(action: sketch) {
                Label(game.sketch == nil ? "Sketch" : "Edit sketch", systemImage: "scribble")
            }.modifier(EchoEventButton(primary: false))
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 1) {
                ForEach(Array(["🧡","😂","✨","🤔","🙃"].enumerated()), id: \.offset) { i, mark in
                    Button {
                        withAnimation(transition) {
                            game.mark = game.mark == mark ? nil : mark
                            reacting = false
                        }
                    } label: {
                        Text(verbatim: mark).font(.system(size: 25)).frame(width: 45, height: 45)
                            .background(game.mark == mark ? EchoPalette.userBubble : .clear, in: Circle())
                    }.accessibilityLabel(Text(verbatim: ["Love","Laugh","Inspiring","Curious","Silly"][i]))
                }
            }
            .padding(6).background(EchoPalette.surface, in: Capsule())
            .shadow(color: .black.opacity(0.16), radius: 11, y: 4)
            .offset(y: -61)
        }
    }

    private func write() {
        reacting = false
        game.error = nil
        game.flipped = false
        if session.draft.isEmpty { session.draft = game.pick }
        game.editor = .words
        focused = true
    }

    private func sketch() {
        reacting = false
        game.error = nil
        game.ink = game.sketch ?? EchoSketch()
        game.editor = .sketch
    }

    private func cancel() {
        focused = false
        session.cancelAI()
        if session.voice.isActive { session.draft = session.visibleDraft }
        session.voice.cancel()
        game.error = nil
        game.editor = nil
    }

    private func finish(save: Bool) {
        guard leaving == nil, !shelf, preview == nil else { return }
        reveal = nil
        let card = game.snapshot
        guard session.retireEvent(save: save) else { return }
        departed = card
        let duration = reduced ? 0.1 : save ? 0.54 : 0.30
        withAnimation(.easeInOut(duration: duration), completionCriteria: .logicallyComplete) {
            leaving = save ? .gem : .discard
        } completion: {
            if save { session.leave() }
            departed = nil
            leaving = nil
        }
    }

    private var previewActions: some View {
        HStack(spacing: 8) {
            if deleting {
                Button("Cancel") { deleting = false }.modifier(EchoEventButton(primary: false))
                Button {
                    if let preview { session.remove(preview) }
                    deleting = false
                } label: { Label("Remove Gem", systemImage: "trash").foregroundStyle(.red) }
                    .modifier(EchoEventButton(primary: false))
            } else {
                Button("Remove", systemImage: "trash") { deleting = true }
                    .modifier(EchoEventButton(primary: false))
                Button("Done", action: back).modifier(EchoEventButton(primary: true))
            }
        }
    }
}

/// The five short highlights on the paper's top-right corner in the prototype.
private struct EchoDrawGlints: View {
    let elapsed: TimeInterval

    var body: some View {
        ZStack {
            ForEach(0..<5, id: \.self) { i in
                let angle = (Double(i) + 0.18) * 2 * Double.pi / 5
                let p = EchoDeckMotion.fanOut.value(at: min(1, max(0, (elapsed - Double(i) * 0.0145) / 0.678)))
                let out = max(0, (p - 0.62) / 0.38)
                let radius = [36.0, 51, 32, 54, 43][i] * (min(1, p / 0.62) + 0.24 * out)
                let size = [11.0, 8, 15, 10, 13][i]
                Image("EchoFaceShine").renderingMode(.template).resizable()
                    .frame(width: size, height: size)
                    .foregroundStyle(EchoPalette.rgb(0xEAB244))
                    .rotationEffect(.degrees(65 * min(1, p / 0.62) + 22 * out))
                    .scaleEffect(0.15 + 0.85 * min(1, p / 0.62) - 0.95 * out)
                    .opacity(min(1, p / 0.21) * (1 - out))
                    .offset(x: cos(angle) * radius, y: sin(angle) * radius)
            }
        }
        .frame(width: 38, height: 48)
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct EchoEventButton: ViewModifier {
    let primary: Bool
    var quiet = false
    func body(content: Content) -> some View {
        content.buttonStyle(EventStyle(primary: primary, quiet: quiet))
    }
    private struct EventStyle: ButtonStyle {
        let primary: Bool
        let quiet: Bool
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.74)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(primary && !quiet ? Color.black : EchoPalette.ink)
                .background(primary && !quiet ? EchoPalette.rgb(0xFFD019) : EchoPalette.userBubble, in: Capsule())
                .opacity(configuration.isPressed ? 0.68 : 1)
        }
    }
}
#endif
