#if ECHO_ENABLED
import SwiftUI

/// Permission to share messages is distinct from permission to revisit private notes.
struct EchoConsentView: View {
    let session: EchoSession
    @State private var contentHeight: CGFloat = 470

    private var settings: Bool { session.dialog == .how }
    private var introducing: Bool { settings || session.needsChoice }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                EchoPresence(size: 47, rings: false)
                    .padding(.top, 4)
                Group {
                    if introducing {
                        Text("Oh, hey. I’m \(session.name).")
                    } else {
                        Text("Back to your card")
                    }
                }
                    .font(.title.weight(.heavy))
                    .tracking(-0.7)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 12)
                if introducing {
                    Text("You bring an idea. I’ll add the last line.")
                        .padding(.top, 10)
                    Text("For a personal ending, Justnoise shares your text with its AI provider when you ask. You can also play offline.")
                        .font(.footnote)
                        .foregroundStyle(EchoPalette.muted)
                        .padding(.top, 14)
                } else {
                    Text("May Justnoise share this saved draft and the card prompt with its AI provider for a personal ending?")
                        .padding(.top, 10)
                }
                EchoPrivacyDetails()
                if session.preferenceWriteFailed { EchoPreferenceError() }
                if settings {
                    settingsActions
                } else {
                    VStack(spacing: 5) {
                        Button { session.confirmReply(useAI: true) } label: {
                            Text(allowTitle)
                        }
                        .buttonStyle(EchoPill(primary: true))
                        .accessibilityHint(session.needsChoice
                            ? "Use AI for this and future requests on this iPhone. Change this in AI & privacy."
                            : "Share this idea once.")
                        Button(localTitle) {
                            session.confirmReply(useAI: false)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .disabled(!session.canSend)
                    .padding(.top, 6)
                    if !session.needsChoice {
                        Text("This won’t change how you get replies.")
                            .font(.footnote)
                            .foregroundStyle(EchoPalette.muted)
                            .padding(.top, 8)
                    }
                }
            }
            .font(.body)
            .foregroundStyle(EchoPalette.ink)
            .lineSpacing(3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 414)
            .padding(.horizontal, 22)
            .padding(.top, 22)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { contentHeight = $0 }
            .overlay(alignment: .topTrailing) {
                Button(action: session.closeSheet) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(EchoPalette.ink)
                        .frame(width: 32, height: 32)
                        .background(EchoPalette.userBubble, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Close")
                .padding(.top, 12)
                .padding(.trailing, 10)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight), .large])
        .accessibilityAction(.escape, session.closeSheet)
    }

    private var allowTitle: LocalizedStringKey {
        session.needsChoice ? "Allow AI when I ask" : "Share this idea once"
    }

    private var localTitle: LocalizedStringKey { "Play offline" }

    private var settingsActions: some View {
        VStack(spacing: 8) {
            if !session.needsChoice {
                Text(session.aiEnabled ? "AI when you ask" : "Offline endings")
                    .font(.subheadline.weight(.medium))
            }
            Button { session.setAI(!session.aiEnabled) } label: {
                Text(session.aiEnabled ? "Play offline" : "Allow AI when I ask")
            }.buttonStyle(EchoPill(primary: true))
            if session.needsChoice {
                Button("Continue without AI") { session.setAI(false) }
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Button { session.closeSheet() } label: { Text("Back to \(session.name)") }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .font(.subheadline.weight(.semibold))
    }
}

/// A loose pencil line curls around Echo and trails off into a couple of glints.
struct EchoWelcomeArt: View {
    var body: some View {
        ZStack {
            Canvas { context, _ in
                var line = Path()
                line.move(to: CGPoint(x: 4, y: 58))
                line.addCurve(to: CGPoint(x: 53, y: 43), control1: CGPoint(x: 23, y: 60), control2: CGPoint(x: 52, y: 26))
                line.addCurve(to: CGPoint(x: 38, y: 37), control1: CGPoint(x: 55, y: 62), control2: CGPoint(x: 29, y: 53))
                line.addCurve(to: CGPoint(x: 108, y: 48), control1: CGPoint(x: 50, y: 15), control2: CGPoint(x: 74, y: 45))
                line.addCurve(to: CGPoint(x: 195, y: 30), control1: CGPoint(x: 147, y: 63), control2: CGPoint(x: 177, y: 67))
                context.stroke(line, with: .color(EchoPalette.ink.opacity(0.7)),
                               style: StrokeStyle(lineWidth: 1.65, lineCap: .round))
                context.fill(Path(ellipseIn: CGRect(x: 66, y: 6, width: 84, height: 74)),
                             with: .color(EchoPalette.rgb(0xF9DEC8)))
                context.fill(Path(ellipseIn: CGRect(x: 52, y: 66, width: 7, height: 7)),
                             with: .color(EchoPalette.lime))
            }
            EchoPresence(size: 63, rings: false)
            Image(systemName: "sparkle").font(.system(size: 20)).offset(x: 55, y: -19)
            Image(systemName: "sparkle").font(.system(size: 10)).offset(x: 68, y: -29)
        }
        .foregroundStyle(EchoPalette.ink)
        .frame(width: 216, height: 86)
        .accessibilityHidden(true)
    }
}

struct EchoPrivacyDetails: View {
    @State var expanded = false

    var body: some View {
        VStack(spacing: 0) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Text("Privacy details")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(EchoPalette.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Only the card prompt and the words you submit for an ending go to our AI provider. The provider may retain text for safety checks.")
                    Text("Audio, sketches, reactions and saved Gems stay on this iPhone.")
                    Text("Justnoise remembers your choice for this account on this iPhone. Change it anytime in AI & privacy.")
                }
                .font(.subheadline)
                .foregroundStyle(EchoPalette.muted)
                .multilineTextAlignment(.leading)
                .lineSpacing(3)
                .padding(14)
                .background(EchoPalette.userBubble, in: RoundedRectangle(cornerRadius: 16))
                .padding(.bottom, 8)
            }
        }
    }
}

struct EchoPreferenceError: View {
    var body: some View {
        Text("Couldn’t save your choice. Please try again. Your draft is still here.")
            .font(.footnote.weight(.medium))
            .foregroundStyle(EchoPalette.ink)
            .padding(.vertical, 8)
    }
}

struct EchoQuietNotesView: View {
    let session: EchoSession

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Include your private notes?").font(.title2.bold())
            Text("Your notes are still on this iPhone. For an AI reply, Justnoise would share recent notes from this Zap with an external AI service. It may keep text for safety checks.")
            Button("Include notes with AI") { session.reflectQuietNotes(share: true) }
                .buttonStyle(EchoPill(primary: true))
            Button("Use a built-in question") { session.reflectQuietNotes(share: false) }
                .buttonStyle(EchoPill())
        }
        .lineSpacing(3)
        .foregroundStyle(EchoPalette.ink)
    }
}

struct EchoAINotice: View {
    let notice: EchoSession.Notice
    var body: some View {
        Group {
            switch notice {
            case .offline: Text("Couldn’t connect. Here’s a built-in question instead.")
            case .unauthorized: Text("Using built-in questions until you sign in again.")
            case .limit: Text("Using built-in questions for now. Try AI again later.")
            case .privateNote: Text("This looks like private information. It stayed on your iPhone.")
            case .refused: Text("No reply this time. You can keep writing or return to your Zap.")
            }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(EchoPalette.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(EchoPalette.userBubble)
    }
}
#endif
