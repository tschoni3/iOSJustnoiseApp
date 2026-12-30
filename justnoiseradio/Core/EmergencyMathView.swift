import SwiftUI

struct EmergencyMathView: View {
    @Environment(\.dismiss) private var dismiss
    @State var challenge: EmergencyChallenge
    let finish: (EmergencyChallenge) -> Void
    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    @GestureState private var drawing = false
    @State private var feedback: String?
    @State private var confirming = false
    @State private var typing = UIAccessibility.isVoiceOverRunning
    @State private var answerText = ""
    @FocusState private var keyboardFocused: Bool

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        ForEach(0..<3) { index in
                            Circle().fill(index <= challenge.solved ? Color.black : Color.black.opacity(0.12))
                                .frame(width: 13, height: 13)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Question \(min(3, challenge.solved + 1)) of 3")
                    .padding(.top, geo.size.height * 0.045)
                    Text(challenge.complete ? "✓" : challenge.question)
                        .font(.system(size: min(geo.size.width * 0.30, geo.size.height * 0.16), weight: .black))
                        .lineLimit(1).minimumScaleFactor(0.45)
                        .padding(.horizontal, 22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if typing {
                        TextField("Your answer", text: $answerText)
                            .textFieldStyle(.roundedBorder)
                            .font(.title2.monospacedDigit())
                            .multilineTextAlignment(.center)
                            .keyboardType(.numberPad)
                            .focused($keyboardFocused)
                            .disabled(challenge.complete)
                            .onSubmit { check() }
                            .onAppear { keyboardFocused = true }
                        if let feedback { Text(feedback).foregroundStyle(.secondary) }
                    } else {
                        pad.frame(height: geo.size.height * 0.43)
                    }
                    Button(action: check) {
                        Text(challenge.complete ? "Unzap Phone" : "Check Answer")
                            .font(.system(size: 20, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Color.yellow.opacity(0.9), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!challenge.complete && (typing ? answerText.isEmpty : strokes.isEmpty))
                    .padding(.top, 16)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .navigationTitle("Emergency Unzap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(typing ? "Draw" : "Keyboard") {
                        typing.toggle()
                        keyboardFocused = typing
                        feedback = nil
                        strokes.removeAll()
                        answerText = ""
                    }.disabled(challenge.complete)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert("End this focus session?", isPresented: $confirming) {
                Button("Cancel", role: .cancel) {}
                Button("Yes, Unzap", role: .destructive) { finish(challenge) }
            }
        }
        .tint(.black)
        .presentationBackground(Color.white)
        .preferredColorScheme(.light)
        .interactiveDismissDisabled()
    }

    private var pad: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text(feedback ?? "Draw your answer")
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Button {
                    if !strokes.isEmpty { strokes.removeLast() }
                    feedback = nil
                } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44)
                }.accessibilityLabel("Undo")
                Button("Clear") {
                    strokes.removeAll()
                    feedback = nil
                }.frame(minHeight: 44)
            }
            .font(.system(size: 16, weight: .semibold))
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .disabled(challenge.complete)
            Canvas { context, size in
                for stroke in strokes + [current] where !stroke.isEmpty {
                    var path = Path()
                    path.addLines(stroke)
                    context.stroke(path, with: .color(.black),
                                   style: StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round))
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($drawing) { _, active, _ in active = true }
                .onChanged { value in
                    current.append(value.location)
                }
                .onEnded { value in
                    let line = current + [value.location]
                    current.removeAll()
                    if line.count > 1 {
                        feedback = nil
                        strokes.append(line)
                    }
                })
            .onChange(of: drawing) { _, active in
                if !active { current.removeAll() }
            }
            .allowsHitTesting(!challenge.complete)
            .accessibilityLabel("Draw your answer with a finger")
        }
        .background(Color(uiColor: .systemGray6), in: RoundedRectangle(cornerRadius: 28))
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private func check() {
        if challenge.complete { confirming = true; return }
        guard let answer = typing ? EmergencyChallenge.typedAnswer(answerText) : DrawnDigits.read(strokes) else {
            if typing { feedback = "Enter one or two digits"; return }
            feedback = "Try drawing again"
            return
        }
        guard challenge.submit(answer) else {
            feedback = "Read \(answer). Try again"
            return
        }
        feedback = nil
        answerText = ""
        strokes.removeAll()
        if challenge.complete {
            keyboardFocused = false
            confirming = true
        } else if typing { keyboardFocused = true }
    }
}
