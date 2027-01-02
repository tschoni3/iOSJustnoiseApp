import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var nfcViewModel: NFCViewModel
    @AppStorage(JNOnboarding.pendingKey) private var pendingSetup = false
    @AppStorage("hasCompletedOnboarding") private var completed = false

    // Not persisted. A restored pairing has no new scan to celebrate.
    @State private var scanTint: Color?

    var body: some View {
        if pendingSetup && nfcViewModel.isActivated {
            ZapConnectionView(tint: scanTint ?? JNStoryIllustrations.tint(for: 0), freshScan: scanTint != nil,
                              leadsToWelcome: nfcViewModel.historyOwner == nil) {
                guard nfcViewModel.isActivated else { return }
                if let owner = nfcViewModel.historyOwner {
                    UserDefaults.standard.set(true, forKey: FocusWorkspace(owner: owner).key(JNOnboarding.pendingKey))
                    pendingSetup = false
                }
                completed = true
            }
        } else {
            NFCActivationView(includeIntroduction: !completed && !pendingSetup,
                              onScanTint: { scanTint = $0 }, onContinue: { pendingSetup = true })
                .onAppear {
                    // Older installations can be waiting at Meet Zap without an activation.
                    if completed && !nfcViewModel.isActivated {
                        pendingSetup = true
                        completed = false
                    }
                }
                .onChange(of: nfcViewModel.isActivated) { _, isPaired in
                    if isPaired { pendingSetup = true }
                }
        }
    }
}

private extension JNStoryPage {
    var action: LocalizedStringKey {
        switch self {
        case .hook: "Yes"
        case .hours: "See how it adds up"
        case .life: "What could I get back?"
        case .reclaim: "Continue"
        case .ideas: "Show me how"
        case .meet: "Activate Zap"
        }
    }

    var actionDelay: Double {
        switch self {
        case .hook: 2.4
        case .hours, .ideas, .meet: 0.6
        case .life: JNTimeGrid.Timing.action
        case .reclaim: 1.55
        }
    }
}

struct JNStoryHeader: View {
    let back: (() -> Void)?
    var filmProgress: Double = 0

    var body: some View {
        ZStack {
            JustNoiseWordmark.onboarding(filmProgress: filmProgress)
            if let back {
                JNBack(action: back)
                    .background(.white.opacity(0.12), in: Circle())
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: 52)
        .padding(.horizontal, 20)
    }
}

struct JNStoryScreen: View {
    @Binding var story: JNStoryProgress
    var isPaired = false
    var isScanning = false
    var howItWorks: () -> Void = {}
    let setup: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @Environment(\.isEnabled) private var enabled
    @State private var motion = MeetZapMotion()
    @State private var settledPage: JNStoryPage?

    private var page: JNStoryPage { story.page }
    private var followsPhone: Bool {
        page == .meet && !isPaired && !isScanning && enabled && phase == .active && !reduced && !voiceOver
    }
    private var instant: Bool { reduced || voiceOver || story.returning || settledPage == page }
    private var tint: Color {
        switch page {
        case .reclaim: StoryPalette.green
        case .meet where !isPaired: ZapSwarm.tint
        case .ideas, .meet: JNStoryIllustrations.tint(for: story.idea)
        default: StoryPalette.coral
        }
    }

    var body: some View {
        ZStack {
            JNStoryAtmosphere(page: page, tint: tint, motion: motion, zapReveal: isPaired ? 1 : 0)
                .animation(reduced ? nil : .easeInOut(duration: 0.55), value: tint)
            VStack(spacing: 0) {
                JNStoryHeader(back: story.previous == nil ? nil : { story.back() })
                GeometryReader { geo in
                    ScrollView {
                        content(height: geo.size.height)
                            .padding(.horizontal, 24)
                            .frame(maxWidth: .infinity, minHeight: geo.size.height)
                            .id(page.scene)
                            .transition(.opacity)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                }
                footer
                    .padding(.horizontal, 24)
                    .padding(.top, 16)
                    .padding(.bottom, 10)
                    .id(page)
                    .transition(.opacity)
            }
            .frame(maxWidth: 480)
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .animation(reduced ? nil : .easeInOut(duration: 0.3), value: page)
        .task(id: followsPhone) {
            if followsPhone {
                await motion.followPhone()
            } else {
                withAnimation(reduced || voiceOver ? nil : .easeOut(duration: 0.22)) {
                    motion.tilt = .zero
                }
            }
        }
        .onChange(of: page) { _, _ in settledPage = nil }
        .sensoryFeedback(.selection, trigger: story.hours)
    }

    private var footer: some View {
        let disabled = page == .hours && story.example == nil
        return VStack(spacing: 4) {
            if page == .meet {
                Button(action: howItWorks) {
                    Label("How it works", systemImage: "play.circle")
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            Button(page == .meet && isPaired ? "Continue" : page.action) {
                if page == .meet { setup() } else { story.advance() }
            }
            .buttonStyle(JNPrimaryButton())
            .disabled(disabled)
            .opacity(disabled ? 0.4 : 1)
            if page == .hook || page == .hours {
                Button(page == .hook ? "Skip intro" : "Skip") { story.skip() }
                    .frame(minHeight: 44)
            } else if page == .meet && !isPaired {
                Link("I don’t have a Zap yet", destination: URL(string: "https://justnoise.shop/pages/the-zap")!)
                    .frame(minHeight: 44)
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
        .tint(.white)
        .jnAppear(instant ? 0 : page.actionDelay)
        .id(instant)
    }

    @ViewBuilder private func content(height: CGFloat) -> some View {
        switch page {
        case .hook:
            JNStoryHook()
                .frame(minHeight: height)
        case .hours:
            VStack(spacing: 34) {
                Text("How long are you on\nyour phone each day?")
                    .font(.title.bold()).tracking(-0.9)
                    .accessibilityAddTraits(.isHeader)
                    .jnAppear()
                HStack(spacing: 0) {
                    adjustHour(by: -1)
                    Text(verbatim: "\(story.hours)h")
                        .font(ZapTimerFont.font(size: 96))
                        .lineLimit(1).minimumScaleFactor(0.62)
                        .foregroundStyle(StoryPalette.coral)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Daily phone time")
                        .accessibilityValue(Text(verbatim: story.example?.dailyLabel ?? "0 hours"))
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: changeHours(1)
                            case .decrement: changeHours(-1)
                            @unknown default: break
                            }
                        }
                    adjustHour(by: 1)
                }
                .frame(maxWidth: 314)
                .jnAppear(0.22)
            }
            .padding(.bottom, height * 0.16)
        case .life, .reclaim:
            if let example = story.example {
                JNLifetimeScene(example: example, reclaim: page == .reclaim, instant: instant)
                    .frame(minHeight: height, alignment: .top)
                    .contentShape(Rectangle())
                    .onTapGesture { settledPage = page }
            }
        case .ideas:
            VStack(spacing: 0) {
                let question = story.example.map { "What would you do with\n\($0.extraLabel) today?" }
                Text(verbatim: question ?? "What would you like\nmore time for?")
                    .font(.title.bold()).tracking(-0.9)
                    .accessibilityAddTraits(.isHeader)
                    .jnAppear()
                JNStoryIllustrations(index: $story.idea, reclaimedMonths: story.example?.recoveredDots ?? 0)
                    .frame(maxWidth: 326)
                    .padding(.top, max(28, height * 0.12))
            }
            .padding(.top, 32)
            .frame(minHeight: height, alignment: .top)
        case .meet:
            VStack(spacing: 0) {
                Text("Meet Zap")
                    .font(.title.bold()).tracking(-0.9)
                    .accessibilityAddTraits(.isHeader)
                    .jnAppear()
                Spacer(minLength: 12)
                MeetZapDisc(tint: tint, motion: motion, isPaired: isPaired, isScanning: isScanning, activate: setup)
                    .overlay { if !isPaired && !isScanning { JNScanHint() } }
                    .frame(maxWidth: min(342, max(196, height - (isPaired ? 134 : 96))))
                    .jnAppear(0.25)
                Spacer(minLength: 12)
                if isPaired {
                    Text("Your Zap is already connected.")
                        .font(.subheadline).foregroundStyle(JNOnboarding.secondary)
                        .jnAppear(0.45)
                }
            }
            .padding(.top, height < 460 ? 16 : 32)
            .frame(minHeight: height, alignment: .top)
        }
    }

    private func adjustHour(by amount: Int) -> some View {
        let disabled = !(0...JNStoryMath.wakingHours).contains(story.hours + amount)
        return Button { changeHours(amount) } label: {
            Image(systemName: amount > 0 ? "plus" : "minus")
                .font(.system(size: 21, weight: .regular))
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(amount > 0 ? "One hour more" : "One hour less")
        .disabled(disabled)
        .opacity(disabled ? 0.32 : 1)
    }

    private func changeHours(_ delta: Int) {
        story.hours = min(JNStoryMath.wakingHours, max(0, story.hours + delta))
    }
}

/// Keep the target fixed through the small shifts of the mesh. The particles
/// and empty corners are decorative, and remain available for scrolling.
struct MeetZapDisc: View {
    let tint: Color
    let motion: MeetZapMotion
    let isPaired: Bool
    var isScanning = false
    let activate: () -> Void

    var body: some View {
        JNStoryZapArtwork(tint: tint, tilt: motion.tilt, showsSwarm: !isPaired, isScanning: isScanning)
            .overlay {
                if !isPaired {
                    GeometryReader { area in
                        let diameter = min(area.size.width, area.size.height) * 0.65
                        Button(action: activate) {
                            Color.clear.frame(width: diameter, height: diameter).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .position(x: area.size.width / 2, y: area.size.height / 2)
                        .accessibilityHidden(true) // The footer already announces Activate Zap.
                    }
                }
            }
    }
}

/// Approach the lower edge of Zap with the top of the phone, as in Refined.
private struct JNScanHint: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date()

    var body: some View {
        GeometryReader { area in
            let scale = min(area.size.width, area.size.height) / 342
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced || scenePhase != .active)) { frame in
                let elapsed = max(0, frame.date.timeIntervalSince(start) - 0.9)
                let t = reduced ? 0.5 : elapsed.truncatingRemainder(dividingBy: 3.4) / 3.4
                let visible = min(1, min(t, 1 - t) / 0.28)
                let alpha = visible * visible * (3 - 2 * visible)
                let move = (1 - alpha) * (t < 0.5 ? 46 : 14)
                phone
                    .opacity(alpha)
                    .scaleEffect(scale)
                    .position(x: area.size.width / 2, y: area.size.height / 2 + (145 + move) * scale)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var phone: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(Color(white: 0.106).opacity(0.95))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.8), lineWidth: 2) }
            .frame(width: 84, height: 150)
            .overlay(alignment: .top) {
                Capsule().fill(.white.opacity(0.8)).frame(width: 22, height: 6).padding(.top, 10)
            }
            .mask(LinearGradient(colors: [.white, .clear],
                                 startPoint: UnitPoint(x: 0.5, y: 0.3),
                                 endPoint: UnitPoint(x: 0.5, y: 0.68)))
    }
}

private enum StoryPalette {
    static let coral = Color(red: 1, green: 0.6, blue: 0.475)
    static let green = Color(red: 0.44, green: 0.992, blue: 0.737)
}

private struct JNLifetimeScene: View {
    private typealias Timing = JNTimeGrid.Timing
    let example: JNStoryMath
    let reclaim: Bool
    let instant: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @State private var start = Date()
    @State private var showingReturn = false
    @State private var finished = false
    @State private var sleepCaptionEnded = false

    private var staticFrame: Bool { instant || (finished && showingReturn == reclaim) }

    var body: some View {
        VStack(spacing: 0) {
            // Reserve both title heights so the colored months stay put.
            ZStack {
                Group {
                    if typeSize.isAccessibilitySize {
                        Text("Where do \(JNStoryMath.years) years go?")
                    } else {
                        HStack(spacing: 8) {
                            Text("Where do")
                            Text(verbatim: String(JNStoryMath.years))
                                .font(ZapTimerFont.font(size: 72))
                            Text("years go?")
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Where do \(JNStoryMath.years) years go?")
                    }
                }
                .opacity(reclaim ? 0 : 1).accessibilityHidden(reclaim)
                VStack(spacing: 0) {
                    Text("What if you went from")
                    (Text(verbatim: "\(example.hours)h").foregroundColor(StoryPalette.coral)
                     + Text(" to ") + Text(verbatim: example.targetLabel).foregroundColor(StoryPalette.green)
                     + Text(" a day?"))
                }
                .opacity(reclaim ? 1 : 0).accessibilityHidden(!reclaim)
            }
            .font(.title.bold()).tracking(-0.9)
            .frame(minHeight: 88)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            Text("1 dot = 1 month")
                .font(.subheadline).foregroundStyle(Color(white: 0.8)).padding(.top, 4)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: staticFrame || phase != .active)) { frame in
                let t = staticFrame ? Timing.action : showingReturn == reclaim ? frame.date.timeIntervalSince(start) : 0
                JNTimeDots(grid: JNTimeGrid(example: example, reclaim: reclaim, elapsed: t))
                    .equatable()
            }
            .aspectRatio(35.0 / 24, contentMode: .fit)
            .frame(maxWidth: 342)
            .padding(.top, 22)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dim dots show eight hours of sleep a night. Red dots show phone time.")
            .accessibilityValue(reclaim ? "Green dots show time you could get back." : "")

            VStack(spacing: 8) {
                ZStack {
                    if reclaim {
                        Text("You could get back").jnAppear(instant ? 0 : 0.85)
                    } else {
                        if !staticFrame && !sleepCaptionEnded {
                            Text("We spend a third of our lives asleep.")
                                .foregroundStyle(Color(red: 0.83, green: 0.81, blue: 1))
                                .jnAppear(Timing.sleepCaption)
                                .transition(.opacity)
                        }
                        Text(verbatim: "At \(example.dailyLabel) a day, you’d spend")
                            .jnAppear(instant ? 0 : Timing.phoneStart)
                    }
                }
                .frame(minHeight: 24)
                VStack(spacing: 4) {
                    let months = reclaim ? example.recoveredDots : example.phoneDots
                    Text(verbatim: JNStoryMath.estimate(months: months))
                        .font(.title.bold()).tracking(-0.8)
                        .foregroundStyle(reclaim ? StoryPalette.green : StoryPalette.coral)
                    Text(reclaim ? "over a lifetime." : "on your phone.")
                }
                .jnAppear(instant ? 0 : reclaim ? 1.25 : Timing.estimate)
            }
            .id([reclaim, instant])
            .padding(.top, 26)
            .accessibilityElement(children: .combine)
        }
        .padding(.top, 42)
        .task(id: reclaim) {
            start = Date()
            showingReturn = reclaim
            finished = false
            sleepCaptionEnded = false
            if !reclaim && !instant {
                try? await Task.sleep(for: .seconds(Timing.sleepFade))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: Timing.crossfade)) { sleepCaptionEnded = true }
            }
            let remaining = Timing.crossfade + Timing.phoneDuration
            try? await Task.sleep(for: .seconds(reclaim ? 1.5 : remaining))
            if !Task.isCancelled { finished = true }
        }
    }
}

private struct JNTimeDots: View, Equatable {
    let grid: JNTimeGrid

    var body: some View {
        Canvas { context, size in
            let cell = size.width / CGFloat(JNStoryMath.columns)
            var sleep = Path(), awake = Path(), phone = Path(), recovered = Path()
            for i in 0..<JNStoryMath.months {
                let fromEnd = JNStoryMath.months - i
                var x = (CGFloat(i % JNStoryMath.columns) + 0.5) * cell
                var y = (CGFloat(i / JNStoryMath.columns) + 0.5) * cell
                if grid.settling < 1 {
                    // Stable seeds prevent a new random position on every frame.
                    let delay = 0.6 * Double(i) / Double(JNStoryMath.months)
                    let remaining = 1 - min(1, max(0, (grid.settling - delay) / 0.4))
                    let drift = remaining * remaining
                    x += (0.5 + 0.59 * sin(Double(i * 873)) - x / size.width) * size.width * drift
                    y += (0.5 + 0.78 * cos(Double(i * 293)) - y / size.height) * size.height * drift
                }
                let radius = cell * (fromEnd <= grid.recovered ? 0.28 : fromEnd <= grid.phone ? 0.235 : 0.214)
                let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                if i < JNStoryMath.sleepingDots { sleep.addEllipse(in: rect) }
                else if fromEnd <= grid.recovered { recovered.addEllipse(in: rect) }
                else if fromEnd <= grid.phone { phone.addEllipse(in: rect) }
                else { awake.addEllipse(in: rect) }
            }
            let dim = Color.white.opacity(0.85 * (1 - grid.sleep))
            let indigo = Color(red: 0.52, green: 0.49, blue: 0.81).opacity(0.46 * grid.sleep)
            let red = Color(red: 1, green: 0.47, blue: 0.35).opacity(grid.recovered == 0 ? 1 : 0.7)
            func paint(_ layer: inout GraphicsContext) {
                layer.fill(sleep, with: .color(dim))
                layer.fill(sleep, with: .color(indigo))
                layer.fill(awake, with: .color(.white.opacity(0.85)))
                layer.fill(phone, with: .color(red))
                layer.fill(recovered, with: .color(StoryPalette.green))
            }
            context.drawLayer { halo in
                halo.addFilter(.blur(radius: cell * 0.34))
                halo.opacity = 0.78
                paint(&halo)
            }
            paint(&context)
        }
    }
}

#Preview("Refined onboarding") {
    @Previewable @State var story = JNStoryProgress()
    JNStoryScreen(story: $story, setup: {}).preferredColorScheme(.dark)
}
