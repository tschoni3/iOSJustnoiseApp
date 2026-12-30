import Foundation

/// The card holds a value snapshot. Coordinates are fractions of a 16:9 canvas.
struct EchoSketch: Codable, Hashable, Sendable {
    enum Ink: String, Codable, CaseIterable, Sendable {
        case green, orange, blue
    }

    struct Stroke: Codable, Hashable, Sendable {
        let ink: Ink
        var points: [CGPoint]
    }

    var strokes: [Stroke] = []
    var isEmpty: Bool { strokes.isEmpty }

    var isValidForStorage: Bool {
        !isEmpty && strokes.allSatisfy { stroke in
            !stroke.points.isEmpty && stroke.points.allSatisfy {
                (0...1).contains($0.x) && (0...1).contains($0.y)
            }
        }
    }
}

#if ECHO_ENABLED
import SwiftUI

private extension EchoSketch.Ink {
    var color: Color {
        switch self {
        case .green: EchoPalette.rgb(0x264434)
        case .orange: EchoPalette.inkOrange
        case .blue: EchoPalette.rgb(0x476EA2)
        }
    }
}

extension EchoSketch.Stroke {
    func draw(in context: inout GraphicsContext, size: CGSize) {
        guard let first = points.first else { return }
        let width = size.width / 108
        let start = CGPoint(x: first.x * size.width, y: first.y * size.height)
        if points.count == 1 {
            let dot = CGRect(x: start.x - width / 2, y: start.y - width / 2, width: width, height: width)
            context.fill(Path(ellipseIn: dot), with: .color(ink.color))
            return
        }
        var path = Path()
        path.move(to: start)
        for point in points.dropFirst() {
            path.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height))
        }
        context.stroke(path, with: .color(ink.color),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

struct EchoSketchCanvas: View {
    let sketch: EchoSketch
    var pending: EchoSketch.Stroke?

    var body: some View {
        Canvas { context, size in
            for stroke in sketch.strokes { stroke.draw(in: &context, size: size) }
            pending?.draw(in: &context, size: size)
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
    }
}

struct EchoSketchThumbnail: View {
    let sketch: EchoSketch

    var body: some View {
        EchoSketchCanvas(sketch: sketch)
            .frame(maxWidth: 232)
            .padding(6)
            .background(EchoPalette.rgb(0xFFF9E9), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your drawing")
            .accessibilityAddTraits(.isImage)
    }
}

struct EchoSketchPad: View {
    @Binding var sketch: EchoSketch
    let send: () -> Void
    var paper: Color? = nil

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var ink = EchoSketch.Ink.green
    @State private var pending: EchoSketch.Stroke?
    @GestureState private var drawing = false

    var body: some View {
        VStack(spacing: 0) {
            EchoSketchCanvas(sketch: sketch, pending: pending)
                .background(paper ?? EchoPalette.rgb(0xFFFEFA))
                .clipShape(RoundedRectangle(cornerRadius: 13))
                .overlay {
                    GeometryReader { proxy in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(draw(in: proxy.size))
                    }
                }
                .frame(maxWidth: typeSize.isAccessibilitySize ? 212 : 360)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Draw your thoughts here")
                .accessibilityAddTraits(.allowsDirectInteraction)
            controls.padding(.top, 6)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(EchoPalette.userBubble, in: RoundedRectangle(cornerRadius: 22))
        .foregroundStyle(EchoPalette.ink)
        .font(.subheadline)
        .buttonStyle(.plain)
        .onChange(of: drawing) { _, active in
            if !active { pending = nil }
        }
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                pens
                Spacer(minLength: 0)
                Button { _ = sketch.strokes.popLast() } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
                }.accessibilityLabel("Undo").disabled(sketch.isEmpty)
                Button { sketch = EchoSketch() } label: {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }.accessibilityLabel("Clear sketch").disabled(sketch.isEmpty)
            }
            Button(action: send) {
                Label("Add sketch", systemImage: "checkmark")
            }
            .buttonStyle(EchoPill(primary: true))
            .disabled(sketch.isEmpty || drawing)
        }
    }

    private var pens: some View {
        HStack(spacing: 5) {
            ForEach(EchoSketch.Ink.allCases, id: \.self) { pen in
                Button { ink = pen } label: {
                    Circle()
                        .fill(pen.color)
                        .frame(width: 21, height: 21)
                        .overlay {
                            if ink == pen {
                                Circle().strokeBorder(EchoPalette.ink, lineWidth: 2).padding(-5)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(pen == .green ? Text("Green ink") : pen == .orange ? Text("Orange ink") : Text("Blue ink"))
                .accessibilityAddTraits(ink == pen ? .isSelected : [])
            }
        }
    }

    private func draw(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($drawing) { _, active, _ in active = true }
            .onChanged { value in
                guard size.width > 0, size.height > 0 else { return }
                let point = CGPoint(
                    x: min(1, max(0, value.location.x / size.width)),
                    y: min(1, max(0, value.location.y / size.height))
                )
                if pending == nil { pending = EchoSketch.Stroke(ink: ink, points: []) }
                if pending?.points.last != point { pending?.points.append(point) }
            }
            .onEnded { _ in
                if let pending { sketch.strokes.append(pending) }
                pending = nil
            }
    }
}
#endif
