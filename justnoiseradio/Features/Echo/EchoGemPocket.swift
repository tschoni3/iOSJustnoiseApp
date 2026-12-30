#if ECHO_ENABLED
import SwiftUI

struct EchoGemPocket: View {
    let session: EchoSession
    @Binding var page: Int
    let close: () -> Void
    let select: (EchoGem) -> Void
    private var pages: Int { max(1, (session.gems.count + 3) / 4) }
    private var first: Int { min(max(0, page), pages - 1) * 4 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Your Gems").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("Close Gems")
            }
            if session.readFailed {
                Button("Couldn't open Gems. Try again.") { session.reload() }.padding()
            } else if session.gems.isEmpty {
                Text("Cards you save will appear here.").foregroundStyle(EchoPalette.muted).padding(.vertical, 16)
            }
            if !session.readFailed {
                ForEach(Array(session.gems.dropFirst(first).prefix(4).enumerated()), id: \.element.id) { offset, gem in
                    Button { select(gem) } label: { row(gem.card) }
                        .accessibilityIdentifier("echo.gem.\(first + offset)")
                }
            }
            if !session.readFailed && pages > 1 {
                HStack {
                    Button { page = max(0, page - 1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .accessibilityLabel("Previous Gems").disabled(page < 1)
                    Spacer()
                    Text("\(page + 1) / \(pages)").font(.footnote).foregroundStyle(EchoPalette.muted)
                    Spacer()
                    Button { page = min(pages - 1, page + 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .accessibilityLabel("More Gems").disabled(page + 1 >= pages)
                }
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 10)
        .background(EchoPalette.surface, in: RoundedRectangle(cornerRadius: 23))
        .shadow(color: .black.opacity(0.18), radius: 16, y: 7)
        .accessibilityAction(.escape, close)
        .onChange(of: pages) { _, count in page = min(page, count - 1) }
    }

    private func row(_ card: EchoCard) -> some View {
        let reply = card.reaction
        return HStack(spacing: 12) {
            Group {
                if let event = card.event {
                    if let ink = card.sketch {
                        EchoEventSketch(event: event, pick: reply?.words ?? "", sketch: ink)
                    } else {
                        EchoEventFace.art(event: event, pick: reply?.words ?? "").resizable().scaledToFit()
                    }
                } else {
                    EchoCardIllustration(index: card.index)
                }
            }
            .frame(width: 42, height: 54)
            .background(card.event.map { EchoEventFace.wash(event: $0) } ?? card.wash,
                        in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: card.title + (reply?.mark.map { "  " + $0 } ?? ""))
                    .font(.system(size: 16, weight: .semibold))
                Text(verbatim: reply?.words.isEmpty == false ? reply?.words ?? "" :
                        (reply?.flipped == true ? card.question : card.insight))
                    .font(.system(size: 13)).foregroundStyle(EchoPalette.muted)
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption)
        }
        .frame(minHeight: 65).contentShape(Rectangle())
    }
}

/// Older saved prompts are snapshots rather than game templates.
struct EchoOlderGem: View {
    let card: EchoCard
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let sketch = card.sketch {
                    EchoSketchThumbnail(sketch: sketch)
                } else {
                    EchoCardIllustration(index: card.index).frame(width: 155, height: 120)
                }
                Text(verbatim: card.title).font(.headline)
                Text(verbatim: card.insight)
                Text(verbatim: card.question)
                if let reply = card.reaction {
                    Text(verbatim: reply.words)
                    Text(verbatim: reply.ending)
                    Text(verbatim: reply.mark ?? "")
                }
            }
            .font(.custom("Georgia", size: 20)).multilineTextAlignment(.center).padding(25)
            .frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment)
            .foregroundStyle(EchoPalette.rgb(0x203C34))
            .background(card.wash, in: RoundedRectangle(cornerRadius: 24))
    }
}
#endif
