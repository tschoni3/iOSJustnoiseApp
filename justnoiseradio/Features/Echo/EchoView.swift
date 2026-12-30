#if ECHO_ENABLED
import SwiftUI
import PostHog

struct EchoView: View {
    @Bindable var session: EchoSession
    var body: some View {
        if session.presented, !session.ended, let game = session.game {
            EchoZapCardView(session: session, game: game)
                .postHogMask()
                .privacySensitive()
                .sheet(isPresented: Binding(get: { session.dialog != nil }, set: { if !$0 { session.closeSheet() } })) {
                    EchoSheet(session: session).tint(EchoPalette.ink).postHogMask().privacySensitive()
                }
        }
    }
}


#if DEBUG
#Preview("Echo • Start") {
    let session = EchoSession(identity: EchoIdentity(accountID: UUID(), start: Date()), isCurrent: { true })
    EchoView(session: session).onAppear { session.present(); session.openEvents() }
}
#endif
#endif
