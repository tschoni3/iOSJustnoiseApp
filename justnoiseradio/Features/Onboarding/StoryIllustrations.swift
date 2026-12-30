import SwiftUI

/// The months from the previous screen gather into one idea at a time.
struct JNStoryIllustrations: View {
    @Binding var index: Int
    private let reclaimedMonths: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    @State private var paused = false
    @State private var morph: IdeaMorph?

    private var manual: Bool { reduceMotion || voiceOver }
    private var playing: Bool { !manual && !paused && scenePhase == .active }

    init(index: Binding<Int>, reclaimedMonths: Int = 0) {
        _index = index
        self.reclaimedMonths = reclaimedMonths
    }

    static func tint(for index: Int) -> Color {
        StoryIdea.all[index].captionColor
    }

    var body: some View {
        let idea = StoryIdea.all[index]
        VStack(spacing: 26) {
            TimelineView(.animation(minimumInterval: 1.0 / 60,
                                    paused: morph == nil || reduceMotion || scenePhase != .active)) { tick in
                artwork(idea, at: tick.date)
            }
            .aspectRatio(326.0 / 226, contentMode: .fit)
            .frame(maxWidth: 326)
            Text(verbatim: idea.caption)
                .font(.title2.weight(.semibold))
                .tracking(-0.2)
                .foregroundStyle(idea.captionColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 28)
                .jnAppear(0.35)
                .id(index)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: activate)
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let delta = value.translation
            guard abs(delta.width) > abs(delta.height) else { return }
            paused = true
            advance(by: delta.width < 0 ? 1 : -1)
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: idea.caption))
        .accessibilityValue(Text("\(index + 1) of \(StoryIdea.all.count)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(manual ? "Double tap for the next idea." : (paused ? "Resume illustrations" : "Pause illustrations"))
        .accessibilityAction(.default, activate)
        .accessibilityAdjustableAction { direction in
            paused = true
            advance(by: direction == .increment ? 1 : -1)
        }
        .onChange(of: index, initial: true) { previous, current in
            guard !reduceMotion else { morph = nil; return }
            let now = Date()
            let target = StoryIdea.all[current].dots
            let source = previous == current
                ? StoryDot.months(reclaimed: reclaimedMonths, count: target.count)
                : morph?.snapshot(at: now) ?? StoryIdea.all[previous].dots
            morph = IdeaMorph(from: source, to: target, start: now)
        }
        .task(id: morph?.start) {
            guard morph != nil else { return }
            // Stop the display link once the dots have settled.
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { morph = nil }
        }
        .task(id: playing) {
            guard playing else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                advance(by: 1)
            }
        }
    }

    private func advance(by step: Int) {
        let count = StoryIdea.all.count
        index = (index + step + count) % count
    }

    private func activate() {
        if manual { advance(by: 1) } else { paused.toggle() }
    }

    private func artwork(_ idea: StoryIdea, at date: Date) -> some View {
        let animation = reduceMotion ? nil : morph
        return Canvas { context, size in
            let scale = min(size.width / 326, size.height / 226)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.blendMode = .plusLighter
            // Resolve one soft-edged sprite per ink, then reuse it for every dot.
            let sprites = StoryInk.allCases.map { context.resolveSymbol(id: $0) }
            func draw(_ dot: StoryDot, at point: CGPoint, amount: Double) {
                guard amount * dot.alpha > 0.001, let sprite = sprites[dot.ink.rawValue] else { return }
                context.opacity = amount * dot.alpha
                context.draw(sprite, at: point)
            }
            if let animation {
                let elapsed = date.timeIntervalSince(animation.start)
                for flight in animation.flights {
                    let progress = flight.progress(at: elapsed)
                    let position = flight.position(at: progress)
                    draw(flight.from, at: position, amount: 1 - progress)
                    draw(flight.to, at: position, amount: progress)
                }
            } else {
                for dot in idea.dots { draw(dot, at: dot.point, amount: 1) }
            }
        } symbols: {
            ForEach(StoryInk.allCases, id: \.self) { ink in
                let color = ink.color
                RadialGradient(stops: [
                    .init(color: color, location: 0.29),
                    .init(color: color.opacity(0.3), location: 0.345),
                    .init(color: color.opacity(0.1), location: 0.6),
                    .init(color: color.opacity(0), location: 1)
                ], center: .center, startRadius: 0, endRadius: 9.315)
                .frame(width: 18.63, height: 18.63)
                .tag(ink)
            }
        }
    }
}

private enum StoryInk: Int, CaseIterable {
    case white, ember, green, rose, cyan, indigo

    var color: Color {
        switch self {
        case .white: .white
        case .ember: Color(red: 1, green: 154/255, blue: 72/255)
        case .green: Color(red: 112/255, green: 253/255, blue: 188/255)
        case .rose: Color(red: 1, green: 143/255, blue: 182/255)
        case .cyan: Color(red: 89/255, green: 205/255, blue: 252/255)
        case .indigo: Color(red: 165/255, green: 162/255, blue: 1)
        }
    }
}

private struct StoryDot {
    let point: CGPoint
    let ink: StoryInk
    let alpha: Double

    // Sorting along the same diagonal before each morph limits crossing paths.
    var rank: CGFloat { point.x + point.y * 0.4 }

    static func months(reclaimed: Int, count: Int) -> [Self] {
        let green = min(max(reclaimed, 0), count)
        let columns = JNStoryMath.columns
        return (0..<count).map { offset in
            if green == 0 {
                // Skipping the estimate brings in loose dust from the hour picker.
                let point = CGPoint(x: (offset * 137) % 326 - 163, y: (offset * 71) % 226 - 113)
                return Self(point: point, ink: .white, alpha: 0.18)
            }
            // Reuse the green end of the grid first, then the earliest months.
            let i = offset < green ? JNStoryMath.months - green + offset : offset - green
            let point = CGPoint(x: CGFloat(i % columns - columns / 2) * 9.6,
                                y: (CGFloat(i / columns) - 11.5) * 9.6)
            if offset < green { return Self(point: point, ink: .green, alpha: 1) }
            let asleep = i < JNStoryMath.sleepingDots
            return Self(point: point, ink: asleep ? .indigo : .white, alpha: asleep ? 0.34 : 0.83)
        }.sorted { $0.rank < $1.rank }
    }
}

private struct IdeaMorph {
    struct Flight {
        let from: StoryDot
        let to: StoryDot
        let delay: Double

        func progress(at elapsed: Double) -> Double {
            let t = min(1, max(0, elapsed - delay))
            let remaining = 1 - t
            return 1 - remaining * remaining * remaining * (1 + 3 * t)
        }

        func position(at progress: Double) -> CGPoint {
            CGPoint(x: from.point.x + (to.point.x - from.point.x) * progress,
                    y: from.point.y + (to.point.y - from.point.y) * progress)
        }
    }

    let start: Date
    let flights: [Flight]

    init(from: [StoryDot], to: [StoryDot], start: Date) {
        self.start = start
        let count = max(from.count, to.count)
        // If a picture has fewer dots, its neighbors split or merge invisibly.
        func sample(_ dots: [StoryDot], _ i: Int) -> StoryDot {
            let rank = i * dots.count / count
            let dot = dots[rank]
            guard i > 0 && rank == (i - 1) * dots.count / count else { return dot }
            return StoryDot(point: dot.point, ink: dot.ink, alpha: 0)
        }
        flights = (0..<count).map { i in
            let origin = sample(from, i)
            let sweep = 0.38 * (0.5 + origin.point.x / 390)
            let stagger = 0.12 * Double((i * 73) % 101) / 101
            return Flight(from: origin, to: sample(to, i), delay: 0.05 + sweep + stagger)
        }
    }

    // A second swipe can redirect a picture mid-flight.
    func snapshot(at date: Date) -> [StoryDot] {
        let elapsed = date.timeIntervalSince(start)
        return flights.map { flight in
            let t = flight.progress(at: elapsed)
            return StoryDot(point: flight.position(at: t),
                            ink: t < 0.5 ? flight.from.ink : flight.to.ink,
                            alpha: flight.from.alpha + (flight.to.alpha - flight.from.alpha) * t)
        }
    }
}

private struct StoryIdea {
    let caption: String
    let captionColor: Color
    let dots: [StoryDot]

    // Prototype PIC masks, 39 columns × 27 rows. Empty rows and empty white
    // planes are significant. Decode the two bit planes once per picture.
    init(_ caption: String, _ ink: StoryInk, label: Color? = nil, mask: String) {
        self.caption = caption
        captionColor = label ?? ink.color
        var cells: [StoryDot] = []
        for (row, line) in mask.split(separator: ",", omittingEmptySubsequences: false).enumerated() {
            for (layer, hex) in line.split(separator: ".", omittingEmptySubsequences: false).enumerated() {
                guard let bits = UInt64(hex, radix: 16) else { continue }
                for column in 0..<39 where bits & (1 << (38 - column)) != 0 {
                    let point = CGPoint(x: CGFloat(column - 19) * 8.2, y: CGFloat(row - 13) * 8.2)
                    cells.append(StoryDot(point: point, ink: layer == 0 ? .white : ink,
                                          alpha: layer == 0 ? 0.86 : 1))
                }
            }
        }
        dots = cells.sorted { $0.rank < $1.rank }
    }

    /*
     The hug and arm masks are adapted from Microsoft Fluent Emoji.
     https://github.com/microsoft/fluentui-emoji

     MIT License
     Copyright (c) Microsoft Corporation.

     Permission is hereby granted, free of charge, to any person obtaining a copy
     of this software and associated documentation files (the "Software"), to deal
     in the Software without restriction, including without limitation the rights
     to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
     copies of the Software, and to permit persons to whom the Software is
     furnished to do so, subject to the following conditions:

     The above copyright notice and this permission notice shall be included in all
     copies or substantial portions of the Software.

     THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
     IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
     FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
     AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
     LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
     OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
     SOFTWARE.
     */
    static let all = [
        StoryIdea("Enjoy a slow morning", .ember, label: Color(red: 1, green: 138/255, blue: 48/255),
                  mask: ",,80000,80000,80000,80000,20080200,30080600,18000c00,8000800,.3e0000,.ff8000,.3ffe000,.7fff000,.7fff000,f00000078.ffff800,1800000c0.ffff800,.1ffffc00,.1ffffc00,,1ffffffffc,,ffffff80,,3ffe000"),
        StoryIdea("Catch up with a friend", .green,
                  mask: "f000,3f800.f80000,1fc00.1fc0000,fe00.1fe0000,fe00.3fe0000,fe00.3fe0000,1800fe00.3fe0000,3c00fc00.1fe0000,7c00f400.1fe0000,7e00e000.fe0800,7f01c000.fc3e00,7f830000.387f00,39ce0000.1ff00,fc0000.601fe00,3c0100.f81f800,1e0f00.fc0c000,f7f00.fe00000,fff00.1ff00000,7ff00.1ff00000,1ff00.1ff00000,ff00.1fff0000,7f00.1fff0000,ff00.fff0000,1ff00.7fc0000,7ff00.3f00000,7ff00.3f00000,7ff00.3f80000"),
        StoryIdea("Get a workout in", .rose, label: Color(red: 253/255, green: 156/255, blue: 188/255),
                  mask: ",.40000000,fc00000.60003000,fe00000.20002000,1fe00000.20006000,1ff00000.18000040c0,3ff00000.e00004180,3e000000.300000300,3fc00000.200,7c000000,7c00c000,7e07f000.1c,fe0ffc00.70,ff07fe00,fc1fff00,1fe3fff00,1ff7fff00,1ff3fff80,1ff9fff80,1ffdfff00,1ffffff00,1ffffff00,1fffffe00,fffffe00,fffffc00,3ffff000"),
        StoryIdea("Finish a project", .cyan,
                  mask: ",,,80000,30490000.600,1b0490000.6c0,1b6080000.36c0,1b6000000.36c0,db6000000.36d8,db6000000.36d8,db6000000.36d8,db6000000.36d8,db6000000.36d8,db6000000.36d8,db6200000.236d8,ffe600000.33ff8,ffec00000.1bff8,fffc00000.1fff8,fff800000.fff8,fff000000.7ff8,7fc000000.1ff0,7fc000000.1ff0,3f8000000.fe0,3f8000000.fe0,3f8000000.fe0,3f8000000.fe0,3f8000000.fe0"),
        StoryIdea("Get some rest", .indigo, label: Color(red: 149/255, green: 146/255, blue: 237/255),
                  mask: ".6000,.6000,,.600060,.21f840,.3fc00,.fff00,.fff00,.1fff80,.fff80,ff00000.3ff80,1ff80000.1ff86,3ffc0000.ff80,7ffe0000.780,7ffff000.380,fffffc00.100,7fffffe00,ffffffe00,fffffff00,1fffffff00.60,1fffffff00,1fffffff00,1ffffffe00,ffffffe00,7fffffc00,3fffff800")
    ]
}

#Preview("Ideas") {
    @Previewable @State var index = 0
    JNStoryIllustrations(index: $index, reclaimedMonths: 70)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
}

#Preview("Ideas · large text") {
    @Previewable @State var index = 1
    JNStoryIllustrations(index: $index)
        .dynamicTypeSize(.accessibility2)
        .frame(maxWidth: 280)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
}
