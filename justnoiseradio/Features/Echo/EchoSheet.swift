#if ECHO_ENABLED
import SwiftUI

struct EchoSheet: View {
    @Bindable var session: EchoSession
    @State private var editedName = ""

    var body: some View {
        Group {
            if session.dialog == .consent || session.dialog == .how {
                EchoConsentView(session: session)
            } else if let dialog = session.dialog {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        heading(dialog)
                        contents(dialog)
                    }
                    .font(.body)
                    .foregroundStyle(EchoPalette.ink)
                    .frame(maxWidth: 450, alignment: .leading)
                    .padding(.horizontal, 21).padding(.top, 16).padding(.bottom, 18)
                }
                .scrollBounceBehavior(.basedOnSize)
                .presentationDetents([.height(dialog == .rename ? 370 : (dialog == .sketch ? 568 : 504)), .large])
                .accessibilityAction(.escape, session.closeSheet)
            }
        }
        .background(EchoPalette.paper.ignoresSafeArea())
        .presentationBackground(EchoPalette.paper)
        .presentationDragIndicator(.visible)
    }

    private func heading(_ dialog: EchoSession.Dialog) -> some View {
        HStack {
            Group {
                switch dialog {
                case .rename: Text("Choose a name")
                case .sketch: Text("A little sketch")
                default: EchoPresence(size: 38, rings: false)
                }
            }
            .font(.title2.weight(.heavy))
            .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: session.closeSheet) {
                Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Close")
        }
    }

    @ViewBuilder private func contents(_ dialog: EchoSession.Dialog) -> some View {
        switch dialog {
        case .quietNotes: EchoQuietNotesView(session: session)
        case .sketch:
            if session.drawingOnCard, let card = session.pageCard?.card {
                Text(verbatim: card.event == nil ? card.question : card.insight)
                    .font(.custom("Georgia", size: 21, relativeTo: .title3))
            } else {
                Text("Start with a line or shape. You can close this sketch and come back during this Zap.")
                    .font(.subheadline).foregroundStyle(EchoPalette.muted)
            }
            EchoSketchPad(sketch: $session.sketch, send: session.finishSketch,
                          paper: session.drawingOnCard ? session.pageCard?.card?.wash : nil)
        case .rename:
            Text("Only you see this name. You can change it anytime in the menu.")
                .font(.subheadline).foregroundStyle(EchoPalette.muted)
            TextField("Echo", text: $editedName)
                .onAppear { editedName = session.name == "Echo" ? "" : session.name }
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled().textFieldStyle(.roundedBorder)
                .onChange(of: editedName) { _, value in
                    if value.count > 20 { editedName = String(value.prefix(20)) }
                }
                .onSubmit { session.rename(editedName) }
            if session.nameError { Text("Couldn’t save this name. Please try again.").font(.footnote) }
            Button("Save name") { session.rename(editedName) }.buttonStyle(EchoPill(primary: true))
            Button("Use Echo") { session.rename("") }.buttonStyle(EchoPill())
        case .card, .consent, .how: EmptyView()
        }
    }
}
#endif
