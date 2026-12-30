#if ECHO_ENABLED
import Foundation
import Observation

/// Tied to the authenticated Zap, independent of navigation and the analytics session.
struct EchoIdentity: Hashable {
    let accountID: UUID
    let start: Date
}

@MainActor @Observable
final class EchoHost {
    private(set) var session: EchoSession?

    init() {
    }

    func reconcile(_ identity: EchoIdentity?) {
        EchoReturnGate.shared.reconcile(identity)
        guard session?.identity != identity else { return }
        session?.end()
        session = nil
    }

    func open(_ identity: EchoIdentity, isCurrent: @escaping () -> Bool) {
        reconcile(identity)
        guard isCurrent(), EchoReturnGate.shared.exhausted != identity else { return }
        if session == nil {
            session = EchoSession(identity: identity, isCurrent: isCurrent)
        }
        session?.present()
        session?.openEvents()
    }
}

struct EchoMessage: Identifiable {
    enum Content {
        case note(String)
        case sketch(EchoSketch)
        case reply(String)
        case perspective
    }

    let id = UUID()
    let content: Content
}

@MainActor @Observable
final class EchoPerspective: Identifiable {
    let id = UUID()
    private var deck: EchoDeck
    private var context: EchoAIContext
    private(set) var card: EchoCard?
    private(set) var covered = true
    private var sample: EchoCard?
    private var shownQuestions: Set<String> = []
    var finding = false

    let sketch: EchoSketch?

    init(deck: EchoDeck, context: EchoAIContext, sketch: EchoSketch? = nil, sample: EchoCard? = nil) {
        self.sketch = sketch
        self.sample = sample
        self.deck = deck
        self.context = context.snapshot
    }

    var request: EchoRequest? {
        guard sample == nil else { return nil }
        return context.request(language: deck.languageCode, cardExclusions: deck.exclusions)
    }

    func coverAgain() { if !finding { covered = true } }

    func withSketch(_ value: EchoSketch?) -> EchoPerspective {
        let copy = EchoPerspective(deck: deck, context: context, sketch: value)
        copy.shownQuestions = shownQuestions
        if let card { _ = copy.display(card) }
        return copy
    }

    func forgetContext() { context = EchoAIContext() }


    func accept(index: Int, insight: String, question: String) -> EchoCard? {
        let key = EchoNote(question).normalized
        guard !shownQuestions.contains(key) else { return nil }
        guard let next = deck.accept(index: index, insight: insight, question: question) else { return nil }
        return display(next)
    }

    func reveal() -> EchoCard {
        if let sample {
            self.sample = nil
            _ = deck.accept(index: sample.index, insight: sample.insight, question: sample.question)
            return display(sample)
        }
        return display(deck.draw())
    }

    private func display(_ face: EchoCard) -> EchoCard {
        var next = face
        next.sketch = sketch
        if shownQuestions.count == 6 { shownQuestions.removeAll(keepingCapacity: true) }
        shownQuestions.insert(EchoNote(next.question).normalized)
        card = next
        covered = false
        return next
    }
}

@MainActor @Observable
final class EchoSession {
    enum Dialog: String, Identifiable {
        case consent, quietNotes, how, sketch, card, rename
        var id: String { rawValue }
    }
    enum Notice { case offline, unauthorized, limit, privateNote, refused }
    private enum Pending { case reply(EchoReply), card(EchoPerspective) }

    let identity: EchoIdentity
    private(set) var game: EchoEventRound?
    let voice: EchoDictation
    private let names: EchoNameStore
    private(set) var name = "Echo"
    private(set) var nameError = false

    func rename(_ text: String) {
        guard presented, valid() else { return }
        let value = EchoNameStore.cleaned(text)
        do {
            try names.save(value)
            name = value ?? "Echo"
            nameError = false
            dialog = nil
        } catch { nameError = true }
    }

    var draft = "" {
        didSet {
            // Only a genuinely cleared page releases the private draft boundary.
            if draft.isEmpty && !oldValue.isEmpty { privateDraft = false }
            if let base = editorBase, !draft.hasPrefix(base) { editorBase = nil }
            if offeredPage != nil && offeredPage != pageText { offeredPage = nil }
        }
    }
    private(set) var reflection: String?
    // A saved card can end one encounter without ending the Zap. The prior
    // page stays in memory only. Restoring it never restores AI permission.
    private struct LastThought {
        let text: String
        let reply: String?
        let deck: EchoPerspective
    }
    private var previous: LastThought?
    private var savedPage: String?
    var canResumeThought: Bool { previous != nil && atStart && draft.isEmpty }
    var greeting: String { previous == nil ? "Oh, hey. I’m \(name)." : "Hey again." }
    var openingQuestion: String { previous == nil ? "What were you about to open?" : "What brought you back?" }
    private(set) var pageCard: EchoPerspective?
    private(set) var returnCard: EchoPerspective?
    private var lastSharedPage: String?
    private var refusedPage: String?
    private var approvedBeforeReply: String?
    private var notebookRequest = false
    private var guidance: EchoGuidance?
    private var offeredPage: String?
    private var offeredOnline = false
    private var invitationUsed = false
    private var sketchOrigin: EchoPerspective?
    // The nil key represents the free page. A saved face is a value, so
    // revisiting the same Gem in this Zap can resume an unfinished edit.
    private var pendingInk: [EchoCard?: EchoSketch] = [:]
    private var editingFace: EchoCard?
    private var answeredPage: String?
    // Keep the notebook and consent boundaries intact. After a successful turn
    // the same editor shows only the next contribution, not the whole page.
    private var editorBase: String?
    var hasEarlierText: Bool { editorBase != nil }
    var editorText: String {
        get {
            guard let base = editorBase else { return visibleDraft }
            let tail = visibleDraft.dropFirst(base.count)
            return String(tail.first?.isWhitespace == true ? tail.dropFirst() : tail)
        }
        set {
            guard !voice.isActive else { return }
            guard let base = editorBase else { draft = newValue; return }
            draft = newValue.isEmpty ? base : base + "\n" + newValue
        }
    }

    var showsAsk: Bool {
        guard canAsk, !hasAnsweredPage else { return false }
        return !hasEarlierText || !editorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func editFullThought() {
        guard canInteract, presented, valid(), !showsGems, dialog == nil else { return }
        editorBase = nil
        write()
    }
    private var lastDrawnPage: String?
    private var pageText: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    var atStart: Bool {
        !hasDraft && !support && !busy && reflection == nil && writingPrompt == nil
            && attachedSketch == nil && !voice.isActive
    }
    var cardOffered: Bool {
        offeredPage != nil && offeredPage == pageText && !support && !thinking && !listening
    }
    var hasAnsweredPage: Bool {
        answeredPage == pageText && reflection != nil && !support && notice == nil && !(privateDraft && aiEnabled)
    }
    var drawingOnCard: Bool { sketchOrigin != nil }
    func hasPendingSketch(on card: EchoCard?) -> Bool { pendingInk[card] != nil }

    func passCard() {
        guard cardOffered else { return }
        offeredPage = nil
        actions = []
        _ = policy.decline()
    }

    func revealOfferedCard() {
        guard canInteract, presented, valid(), !showsGems, dialog == nil, cardOffered else { return }
        let online = offeredOnline
        let status = notice
        openPageCard(allowOnline: online)
        guard let deck = activeCard, deck.covered else { return }
        turn(deck)
        if !online { notice = status }
    }
    var linkedCard: EchoPerspective? {
        guard let pageCard, pageCard.card != nil,
              writingPrompt != nil || lastDrawnPage == pageText else { return nil }
        return pageCard
    }
    var canAsk: Bool {
        refusedPage != pageText && (canSend || (canInteract && !hasDraft && attachedSketch != nil && !support))
    }

    func continueWriting() {
        guard canInteract, presented, valid() else { return }
        if writingPrompt == nil { editorBase = nil }
        passCard()
        if hasDraft, !draft.hasSuffix("\n"), draft.last?.isWhitespace == false { draft += "\n" }
        focusRequest += 1
    }

    var sketch = EchoSketch()
    var focusRequest = 0
    private(set) var privateDraft = false
    private(set) var activeCard: EchoPerspective?
    private(set) var writingPrompt: EchoCard?
    private(set) var fromGems = false
    private(set) var attachedSketch: EchoSketch?
    private var draftBeforeReply: (policy: EchoPolicy, context: EchoAIContext, prompt: EchoCard?, gem: Bool, quiet: Bool)?
    var showsSketch: Bool {
        get { dialog == .sketch }
        set {
            if newValue { dialog = .sketch }
            else if dialog == .sketch { dialog = nil }
        }
    }
    var reducedMotion = false
    private(set) var presented = false
    private(set) var showsGems = false
    private(set) var messages: [EchoMessage] = []
    private(set) var perspectives: [UUID: EchoPerspective] = [:]
    private(set) var actions: [String] = []
    private(set) var thinking = false
    private(set) var busy = false
    private(set) var lastKind = ""
    private(set) var gems: [EchoGem] = []
    private(set) var removed: EchoGem?
    private(set) var readFailed = false
    private(set) var writeFailed = false
    private(set) var ended = false
    var dialog: Dialog?
    private(set) var aiEnabled = false
    private(set) var notice: Notice?
    private let replyStore: EchoReplyStore
    private(set) var replyPreference: EchoReplyStore.Choice?
    private(set) var preferenceWriteFailed = false
    private var context = EchoAIContext()
    private let provider: any EchoProviding
    private var pendingID: UUID?

    private var policy = EchoPolicy()
    private let store: EchoGemStore
    private let isCurrent: () -> Bool
    @ObservationIgnored private var job: Task<Void, Never>?

    init(identity: EchoIdentity, store: EchoGemStore? = nil, provider: (any EchoProviding)? = nil,
         names: EchoNameStore? = nil, voice: EchoDictation? = nil, replyDirectory: URL? = nil,
         isCurrent: @escaping () -> Bool) {
        let preferences = EchoReplyStore(accountID: identity.accountID, applicationSupportDirectory: replyDirectory)
        self.replyStore = preferences
        let choice = try? preferences.load()
        self.replyPreference = choice
        self.aiEnabled = choice == .externalAI
        self.names = names ?? EchoNameStore(accountID: identity.accountID)
        self.voice = voice ?? EchoDictation(preferences: .standard)
        self.identity = identity
        self.store = store ?? EchoGemStore(accountID: identity.accountID)
        self.provider = provider ?? EchoClient()
        self.isCurrent = isCurrent
    }

    var listening: Bool { policy.isListening }
    var support: Bool { policy.isSupport }
    var language: String { policy.language }
    var canCancelReply: Bool { thinking && pendingID != nil }
    var canInteract: Bool { !ended && !busy && !voice.isActive }
    var tooLong: Bool { draft.utf16.count > 3_200 }
    var canSend: Bool { canInteract && !tooLong && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var hasCover: Bool { perspectives.values.contains { $0.card == nil } }
    var hasDraft: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var speechLanguage: String {
        if game != nil {
            return (EchoLanguage(rawValue: voice.initialLanguage()) ?? .en).following(EchoNote(draft).normalized).rawValue
        }
        if voice.choice != .automatic { return voice.choice.rawValue }
        let hasNote = messages.contains { if case .note = $0.content { return true }; return false }
        let hint = writingPrompt?.language ?? (hasNote ? language : voice.initialLanguage())
        guard hasDraft else { return hint }
        return (EchoLanguage(rawValue: hint) ?? .en).following(EchoNote(draft).normalized).rawValue
    }

    func write(starter: String? = nil, privately: Bool = false) {
        guard canInteract, valid(), presented else { return }
        if let starter, !hasDraft { draft = starter + " " }
        if privately && !support {
            privateDraft = true
            dismissPrompt()
        }
        dialog = nil
        focusRequest += 1
    }

    func resumeThought() {
        guard presented, valid(), canResumeThought, !showsGems, dialog == nil, let previous else { return }
        self.previous = nil
        draft = previous.text
        reflection = previous.reply
        pageCard = previous.deck
        attachedSketch = previous.deck.sketch
        lastDrawnPage = pageText
        privateDraft = true
        invitationUsed = true
    }

    func leave() {
        // Freeze what is already visible before invalidating late voice callbacks.
        if voice.isActive { draft = visibleDraft }
        if let game {
            if hasDraft { game.parked = true }
            backToZap()
            return
        }
        let completed = activeCard ?? returnCard ?? linkedCard
        backToZap()
        if !support, let completed, let card = completed.card, saved(card),
           savedPage == pageText, completed === pageCard, !hasPendingSketch(on: card), !busy {
            previous = LastThought(text: draft, reply: reflection, deck: completed)
            forgetContext()
            policy = EchoPolicy()
            dismissPrompt()
            pageCard = nil
            attachedSketch = nil
            lastDrawnPage = nil
            answeredPage = nil
            savedPage = nil
            privateDraft = false
            invitationUsed = false
            reflection = nil
            notice = nil
            actions = []
            lastKind = ""
            draft = ""
        }
        if hasDraft && !support && lastSharedPage != pageText { privateDraft = true }
    }

    /// The UI has one explicit submission path. No drawing, mic stop,
    /// card, or return to Zap can submit the text in the field.
    func submit() {
        guard presented, valid(), showsAsk, dialog == nil, !showsGems else { return }
        guard hasDraft else {
            notice = nil
            reflection = speechLanguage == "de" ? "Welchen Titel würdest du deiner Skizze geben?" : "What would you call your sketch?"
            return
        }
        var preview = policy
        let plan = preview.send(pageText)
        if !support, plan.kind == "support" {
            clearChoices()
            policy = preview
            respond(plan)
            return
        }
        if !support, (needsChoice || (privateDraft && aiEnabled)),
           ["talk", "offer", "uncertain", "pause", "expression"].contains(plan.kind) {
            editorBase = nil
            dialog = .consent
            return
        }
        sendDraft(localOnly: privateDraft || needsChoice)
    }

    var needsChoice: Bool { replyPreference == nil }

    func confirmReply(useAI: Bool) {
        guard presented, valid(), dialog == .consent, canSend else { return }
        if let game {
            if needsChoice {
                guard setAI(useAI) else { return }
            } else {
                guard game.parked, aiEnabled else { return }
                dialog = nil
            }
            submitEvent(approved: useAI)
            return
        }
        if !needsChoice {
            // A parked draft isn't permission to share it. This choice applies
            // to the current thought alone, never to the saved preference.
            guard privateDraft, aiEnabled else { return }
            dialog = nil
            sendDraft(localOnly: !useAI)
            return
        }
        guard setAI(useAI) else { return }
        sendDraft()
    }

    private func sendDraft(localOnly: Bool = false) {
        passCard()
        let restore = (policy, context, writingPrompt, fromGems, privateDraft)
        let text = pageText
        let previous = lastSharedPage
        // Local replies also need the latest addition. Never promote a
        // locally answered page to approved network context.
        let baseline = (localOnly || !aiEnabled) ? answeredPage : previous
        let appended = baseline.flatMap { old -> String? in
            guard text.hasPrefix(old), text.count > old.count else { return nil }
            let tail = text.dropFirst(old.count)
            guard tail.first?.isWhitespace == true else { return nil }
            return tail.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Revisions replace context. A deleted passage must not ride along on a later request.
        if localOnly { context = EchoAIContext() }
        if appended == nil {
            context = EchoAIContext()
            if !support { policy = EchoPolicy(language: EchoLanguage(rawValue: language) ?? .en) }
        }
        approvedBeforeReply = previous
        lastSharedPage = nil
        privateDraft = false
        notebookRequest = true
        let input = support ? (text.split(separator: "\n").last.map(String.init) ?? text) : (appended ?? text)
        guidance = EchoGuidance(page: text, latest: input,
                                mayOffer: !invitationUsed && !support && writingPrompt == nil && linkedCard == nil)
        // A short answer like “Instagram lol” otherwise reaches the model
        // without the question the user actually saw. Never send a Gem prompt.
        if !localOnly, aiEnabled, guidance?.isDiscovery == true, appended == nil,
           reflection == nil, writingPrompt == nil, !support, !listening {
            context.record(openingQuestion, role: "assistant")
        }
        send(starter: input, localOnly: localOnly)
        notebookRequest = false
        if pendingID != nil && thinking {
            lastSharedPage = text
            draftBeforeReply = restore
        } else {
            approvedBeforeReply = nil
            if !support && (localOnly || !aiEnabled || notice == .privateNote) { privateDraft = true }
        }
        if !thinking && !busy && listening { _ = policy.reflect() }
    }

    func finishSketch() {
        guard valid(), canInteract, presented, !support, !sketch.isEmpty else { return }
        let returnToFace = sketchOrigin != nil
        pendingInk[editingFace] = nil
        editingFace = nil
        sketchOrigin = nil
        attachedSketch = sketch
        refreshPageArt()
        sketch = EchoSketch()
        dialog = nil
        if returnToFace, let pageCard { openCard(pageCard) }
    }

    func sketchOnCard(_ deck: EchoPerspective) {
        guard canInteract, presented, valid(), !support, activeCard === deck,
              !deck.covered, deck.card != nil else { return }
        closeSheet()
        pageCard = deck
        lastDrawnPage = pageText
        sketchOrigin = deck
        editingFace = deck.card
        sketch = pendingInk[editingFace] ?? deck.sketch ?? EchoSketch()
        dialog = .sketch
    }

    func editSketch() {
        guard canInteract, !support else { return }
        editingFace = linkedCard?.card
        sketch = pendingInk[editingFace] ?? attachedSketch ?? EchoSketch()
        dialog = .sketch
    }

    func removeSketch() {
        pendingInk[linkedCard?.card] = nil
        attachedSketch = nil
        sketch = EchoSketch()
        refreshPageArt()
    }

    private func refreshPageArt() {
        guard !ended, let current = linkedCard, current.sketch != attachedSketch else { return }
        let copy = current.withSketch(attachedSketch)
        pageCard = copy
        if writingPrompt != nil { writingPrompt = copy.card }
        perspectives[copy.id] = copy
    }

    func openCard(_ perspective: EchoPerspective) {
        guard canInteract, presented, valid(), !support,
              perspectives.values.contains(where: { $0 === perspective }) else { return }
        activeCard = perspective
        dialog = .card
    }

    func closeSheet() {
        preferenceWriteFailed = false
        let origin = sketchOrigin
        sketchOrigin = nil
        if dialog == .sketch {
            let original = editingFace?.sketch ?? (editingFace == nil ? attachedSketch : nil) ?? EchoSketch()
            if !ended && !support {
                pendingInk[editingFace] = sketch == original || sketch.isEmpty ? nil : sketch
            }
            editingFace = nil
            sketch = EchoSketch()
        }
        if let deck = activeCard {
            if deck.finding { cancelAI() }
            let discardCover = deck.card == nil
            if discardCover {
                if let key = perspectives.first(where: { $0.value === deck })?.key {
                    perspectives[key] = nil
                    messages.removeAll { $0.id == key }
                }
            }
            activeCard = nil
        }
        dialog = nil
        if let origin, !ended, !support, !showsGems { openCard(origin) }
    }

    func answer(_ perspective: EchoPerspective) {
        guard let card = perspective.card, activeCard === perspective, !support, canInteract else { return }
        closeSheet()
        pageCard = perspective
        beginAnswer(card, saved: false)
    }

    func revisit(_ gem: EchoGem) {
        guard canInteract, valid(), !support, gems.contains(gem) else { return }
        passCard()
        showGems(false)
        // A saved question is a local writing aid. Never infer permission
        // to send it, or reuse a previous conversation as its context.
        editorBase = nil
        context = EchoAIContext()
        lastSharedPage = nil
        returnCard = nil
        policy = EchoPolicy(language: EchoLanguage(rawValue: gem.card.language) ?? .en)
        actions = []
        // Work from an independent value copy. Ink already on the page wins.
        // The saved snapshot is immutable even if a different sketch is attached.
        if attachedSketch == nil { attachedSketch = gem.card.sketch }
        var pages = policy.startDeck()
        pages.pageTopic = .open
        let deck = EchoPerspective(deck: pages, context: EchoAIContext(),
                                   sketch: attachedSketch, sample: gem.card)
        lastDrawnPage = nil
        pageCard = deck
        perspectives[deck.id] = deck
        beginAnswer(deck.reveal(), saved: true)
    }

    private func beginAnswer(_ card: EchoCard, saved: Bool) {
        reflection = nil
        writingPrompt = card
        fromGems = saved
        if saved { write() } else { continueWriting() }
    }

    func dismissPrompt() {
        writingPrompt = nil
        fromGems = false
    }

    func present() {
        guard valid() else { return }
        presented = true
        name = (try? names.load()) ?? "Echo"
        reload()
    }

    @discardableResult
    func setAI(_ enabled: Bool) -> Bool {
        guard valid(), presented else { return false }
        let choice: EchoReplyStore.Choice = enabled ? .externalAI : .onDevice
        if enabled && replyPreference == .onDevice && hasDraft {
            editorBase = nil
            privateDraft = true
        }
        if !enabled {
            cancelAI()
            forgetContext()
            aiEnabled = false
        }
        do {
            // Remove an old grant first. If saving the replacement fails the
            // next session must ask, never resume sending by default.
            if !enabled && replyPreference == .externalAI {
                try replyStore.removeAll()
                replyPreference = nil
            }
            try replyStore.save(choice)
        } catch {
            // Never enable sharing after a failed write. A failed revocation
            // keeps this Zap local and the sheet open so it can be retried.
            preferenceWriteFailed = true
            return false
        }
        preferenceWriteFailed = false
        replyPreference = choice
        dialog = nil
        aiEnabled = enabled
        notice = nil
        return true
    }

    private func forgetContext() {
        editorBase = nil
        offeredPage = nil
        guidance = nil
        context = EchoAIContext()
        lastSharedPage = nil
        approvedBeforeReply = nil
        for deck in perspectives.values { deck.forgetContext() }
    }

    func cancelAI() {
        guard pendingID != nil else { return }
        guidance = nil
        pendingID = nil
        if let restore = draftBeforeReply, !ended {
            policy = restore.policy
            context = restore.context
            privateDraft = restore.quiet
            writingPrompt = restore.prompt
            fromGems = restore.gem
            lastSharedPage = approvedBeforeReply
            if case .note = messages.last?.content { messages.removeLast() }
        }
        draftBeforeReply = nil
        approvedBeforeReply = nil
        job?.cancel()
        job = nil
        busy = false
        thinking = false
        for deck in perspectives.values { deck.finding = false }
    }

    func showGems(_ visible: Bool) {
        guard valid() else { return }
        voice.cancel()
        if visible { returnCard = activeCard?.card == nil ? nil : activeCard }
        closeSheet()
        showsGems = visible
        if visible { reload() }
    }

    func leaveCollection() {
        let previous = returnCard
        showGems(false)
        returnCard = nil
        if let previous { openCard(previous) }
    }

    func backToZap() {
        cancelAI()
        sketchOrigin = nil
        closeSheet()
        voice.cancel()
        returnCard = nil
        showsSketch = false
        showsGems = false
        presented = false
        // A local response already computed for this same Zap can finish offscreen.
    }

    func end() {
        guard !ended else { return }
        ended = true
        game = nil
        name = "Echo"
        aiEnabled = false
        replyPreference = nil
        notice = nil
        forgetContext()
        job?.cancel()
        job = nil
        backToZap()
        previous = nil
        savedPage = nil
        pendingInk.removeAll()
        editingFace = nil
        removeSketch()
        dismissPrompt()
        reflection = nil
        pageCard = nil
        lastDrawnPage = nil
        answeredPage = nil
        invitationUsed = false
        refusedPage = nil
        draftBeforeReply = nil
        privateDraft = false
        messages = []
        perspectives = [:]
        actions = []
        sketch = EchoSketch()
        draft = ""
        policy = EchoPolicy()
        gems = []
        removed = nil
        thinking = false
        busy = false
        lastKind = ""
    }

    private func valid() -> Bool {
        guard !ended, isCurrent() else { end(); return false }
        return true
    }

    private func appendingSpeech(_ words: String) -> String {
        guard !words.isEmpty else { return draft }
        return draft + (draft.last?.isWhitespace == false ? " " : "") + words
    }

    var visibleDraft: String { appendingSpeech(voice.partialTranscript) }

    func selectDictation(_ choice: EchoSpeechChoice) {
        guard choice != voice.choice, presented, valid(), !busy, !support,
              !showsGems, dialog == nil, !voice.isFinishing else { return }
        let restart = voice.isListening
        guard restart || !voice.isActive else { return }
        if restart {
            // Apple starts a new recognition task for a different locale.
            // Commit the visible words once before cancelling the old callback.
            let text = visibleDraft
            voice.cancel()
            draft = text
        }
        voice.select(choice)
        if restart { dictate() }
    }

    func dictate() {
        guard canInteract, valid(), !support, presented, !showsGems, dialog == nil else { return }
        let original = draft
        voice.start(language: speechLanguage) { [weak self] text in
            guard let self, self.valid(), self.presented, !self.showsGems,
                  self.draft == original, !text.isEmpty else { return }
            self.draft = self.appendingSpeech(text)
        }
    }

    func send(starter: String? = nil, localOnly: Bool = false) {
        guard canInteract, valid(), starter != nil || canSend else { return }
        let text = (starter ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf16.count <= 3_200 else { return }
        if starter == nil { draft = "" }
        clearChoices()
        messages.append(EchoMessage(content: .note(text)))
        if !support, EchoPolicy.requestsReflection(text) {
            requestReflection()
            return
        }
        let plan = policy.send(text)
        if aiEnabled, !support, !localOnly {
            if plan.kind == "listen" { context = EchoAIContext() }
            if plan.kind == "quiet" || (plan.kind == "listen" && text.split(separator: " ").count > 6) {
                if !context.record(text, listening: true) { notice = .privateNote }
            } else if ["talk", "offer", "pause", "expression", "uncertain"].contains(plan.kind) {
                if !context.record(text) { notice = .privateNote }
            }
        }
        respond(plan, localOnly: localOnly)
    }

    func sendSketch() {
        guard canInteract, valid(), !support, !sketch.isEmpty else { return }
        clearChoices()
        messages.append(EchoMessage(content: .sketch(sketch)))
        sketch = EchoSketch()
        respond(policy.sketch())
    }

    func choose(_ action: String) {
        guard canInteract, valid(), !support || action == "back" else { return }
        if action == "card" && hasCover { return }
        clearChoices()
        switch action {
        case "listen":
            if !listening { context = EchoAIContext() }
            respond(policy.listen())
        case "reflect": requestReflection()
        case "decline": respond(policy.decline())
        case "continue": _ = policy.decline()
        case "card": draw()
        case "draw": showsSketch = true
        case "mic": dictate()
        case "back": backToZap()
        default: break
        }
    }

    private func clearChoices() {
        actions = []
        notice = nil
        showsSketch = false
        voice.notice = nil
        lastKind = ""
        if activeCard != nil { closeSheet() }
        if let pending = perspectives.first(where: { $0.value.card == nil })?.key {
            perspectives[pending] = nil
            messages.removeAll { $0.id == pending }
        }
    }

    private func requestReflection() {
        if listening && aiEnabled && !context.quiet.isEmpty {
            dialog = .quietNotes
        } else {
            let localOnly = listening && context.quiet.isEmpty
            respond(policy.reflect(), localOnly: localOnly)
        }
    }

    func reflectQuietNotes(share: Bool) {
        guard canInteract, valid(), presented, listening, !support, dialog == .quietNotes else { return }
        dialog = nil
        context.finishListening(includeNotes: share && aiEnabled)
        if !share { context = EchoAIContext() }
        respond(policy.reflect(), localOnly: !share)
    }

    private func respond(_ reply: EchoReply, localOnly: Bool = false) {
        lastKind = reply.kind
        if reply.kind == "skip" { invitationUsed = true }
        if reply.kind == "support" {
            forgetContext()
            closeSheet()
            dismissPrompt()
            privateDraft = false
        }
        if !listening { context.finishListening(includeNotes: false) }
        if reply.kind == "card" {
            if notebookRequest { openPageCard() } else { draw() }
            return
        }
        if reply.kind == "sketch" && !support {
            if notebookRequest { editSketch() } else { showsSketch = true }
            return
        }
        guard !reply.text.isEmpty else { return }
        let allowOffer = policy.offerAllowed && (!notebookRequest ||
            (guidance?.eligible == true && ["talk", "offer"].contains(reply.kind)))
        if aiEnabled, !localOnly, !support, !listening, ["talk", "offer", "uncertain", "pause", "expression"].contains(reply.kind),
           let request = context.request(language: language, offer: allowOffer) {
            ask(request, for: .reply(reply))
            return
        }
        let immediate = ["listen", "support", "skip", "close", "hello", "drawing", "voice"].contains(reply.kind)
        guard !immediate && !reducedMotion && !support else { append(reply); return }
        busy = true
        thinking = true
        job = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(350))
                guard self?.valid() == true else { return }
                // Keep the placeholder until the reply and the input are ready together.
                self?.thinking = false
                self?.busy = false
                self?.job = nil
                self?.append(reply)
            } catch { return }
        }
    }

    private func append(_ reply: EchoReply, online: Bool = false) {
        let noVoice = reply.kind == "voice" && !voice.available(language: language)
        let text = noVoice ? (language == "de"
            ? String(localized: "Diktieren ist hier nicht verfügbar. Du kannst hier schreiben.")
            : String(localized: "Dictation isn’t available here. You can type instead.")) : reply.text
        messages.append(EchoMessage(content: .reply(text)))
        reflection = text
        actions = support ? [] : reply.actions.filter { $0 != "mic" || voice.available(language: language) }
        if let guide = guidance {
            guidance = nil
            answeredPage = guide.page
            if guide.page == pageText, !support, !listening, notice == nil,
               !needsChoice, online || !aiEnabled {
                editorBase = draft
            }
            if !invitationUsed, !support, !listening, notice != .privateNote, notice != .refused,
               guide.page == pageText, guide.invites(after: reply.kind) {
                offeredPage = guide.page
                offeredOnline = online
                invitationUsed = true
                // The invitation is supplemental. Dismissing it never discards
                // the visible answer or requires a second submission.
            }
        }
    }

    /// The cover is local. No draft or stroke is made eligible by drawing a card.
    func openPageCard(allowOnline: Bool = true) {
        guard canInteract, presented, valid(), !support, !hasCover else { return }
        guard refusedPage != pageText else { notice = .refused; return }
        let fromShelf = showsGems
        if fromShelf { showGems(false) }
        if !fromShelf, let linkedCard { openCard(linkedCard); return }
        offeredPage = nil
        guidance = nil
        clearChoices()
        let text = pageText
        let local = EchoNote(text)
        let lang = EchoLanguage(rawValue: text.isEmpty ? speechLanguage : language) ?? .en
        var pagePolicy = EchoPolicy(language: lang.following(local.normalized))
        if !text.isEmpty {
            let plan = pagePolicy.send(text)
            if plan.kind == "support" {
                policy = pagePolicy
                respond(plan)
                return
            }
        }
        let approved = allowOnline && aiEnabled && !privateDraft && text == lastSharedPage
        var pages = pagePolicy.startDeck()
        pages.pageTopic = EchoPageTopic(text, hasArt: attachedSketch != nil)
        let deck = EchoPerspective(deck: pages,
                                   context: approved ? context : EchoAIContext(),
                                   sketch: attachedSketch)
        lastDrawnPage = text
        pageCard = deck
        perspectives[deck.id] = deck
        openCard(deck)
    }

    private func draw() {
        guard !support, !hasCover else { return }
        context.finishListening(includeNotes: false)
        let message = EchoMessage(content: .perspective)
        let deck = EchoPerspective(deck: policy.startDeck(), context: context, sketch: attachedSketch)
        perspectives[message.id] = deck
        messages.append(message)
        openCard(deck)
    }

    func turn(_ perspective: EchoPerspective) {
        guard canInteract, valid(), !support, perspectives.values.contains(where: { $0 === perspective }),
              perspective.card == nil || !hasCover else { return }
        actions = []
        notice = nil
        if aiEnabled, let request = perspective.request {
            ask(request, for: .card(perspective))
            return
        }
        let redraw = perspective.card != nil
        reveal(perspective.reveal(), redraw: redraw)
    }

    private func reveal(_ card: EchoCard, redraw: Bool) {
        invitationUsed = true
        offeredPage = nil
        policy.didReveal(card)
        if let activeCard, activeCard === pageCard, writingPrompt != nil {
            writingPrompt = card
            reflection = nil
        }
        guard !reducedMotion else { return }
        // Unlock independently of view lifetime or animation callbacks.
        busy = true
        job = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(redraw ? 800 : 660))
                guard self?.valid() == true else { return }
                self?.busy = false
                self?.job = nil
            } catch { return }
        }
    }

    private func ask(_ input: EchoRequest, for work: Pending) {
        switch work {
        case .reply: thinking = true
        case .card(let deck): deck.finding = true
        }
        dispatchEcho(input) { session, outcome in
            if case .card(let deck) = work { deck.finding = false }
            session.resolve(outcome, for: work)
        }
    }

    private func dispatchEcho(_ input: EchoRequest,
                              receive: @escaping (EchoSession, Result<EchoResult, EchoFailure>) -> Void) {
        let id = UUID()
        pendingID = id
        busy = true
        let owner = identity.accountID
        job = Task { [weak self, provider] in
            guard !Task.isCancelled, self?.pendingID == id, self?.valid() == true else { return }
            let outcome: Result<EchoResult, EchoFailure>
            do {
                outcome = .success(try await provider.send(input, accountID: owner))
            } catch {
                outcome = .failure((error as? EchoFailure) ?? .unavailable)
            }
            guard !Task.isCancelled, self?.pendingID == id, self?.valid() == true else { return }
            guard let self, !Task.isCancelled, self.pendingID == id, self.valid(), self.aiEnabled else { return }
            self.pendingID = nil
            self.draftBeforeReply = nil
            self.approvedBeforeReply = nil
            self.job = nil
            self.busy = false
            self.thinking = false
            receive(self, outcome)
        }
    }

    private func resolve(_ outcome: Result<EchoResult, EchoFailure>, for work: Pending) {
        switch outcome {
        case .success(.reply("support", _)):
            clearChoices()
            respond(policy.enterSupport())
            return
        case .failure(.refused):
            // A refusal is terminal for this input. Do not retry with the local
            // generator or expose that input to a later request.
            refusedPage = lastSharedPage ?? pageText
            reflection = nil
            closeSheet()
            clearChoices()
            forgetContext()
            policy.discardRefusedInput()
            notice = .refused
            return
        case .success(.reply(let kind, let text)):
            if case .reply = work, let reply = policy.accept(kind: kind, text: text) {
                lastKind = reply.kind
                append(reply, online: true)
                if let reflection { context.record(reflection, role: "assistant") }
                return
            }
        case .success(.card(let index, let insight, let question)):
            if case .card(let deck) = work {
                let redraw = deck.card != nil
                if let card = deck.accept(index: index, insight: insight, question: question) {
                    context.record(card.insight + " " + card.question, role: "assistant")
                    reveal(card, redraw: redraw)
                    return
                }
            }
        case .failure(.unauthorized), .failure(.rateLimited):
            aiEnabled = false
            forgetContext()
            if case .failure(.unauthorized) = outcome { notice = .unauthorized }
            else { notice = .limit }
        case .failure: break
        }
        // Connectivity, timeout or validation failures use the precomputed
        // local move once. No request is retried in the background.
        if notice == nil { notice = .offline }
        switch work {
        case .reply(let local): append(local)
        case .card(let deck):
            let redraw = deck.card != nil
            reveal(deck.reveal(), redraw: redraw)
        }
    }

    // Only explicit keeps, removals and undo reach disk. Never replace a collection
    // we failed to read with an empty one.
    func reload() {
        guard valid() else { return }
        do {
            gems = try store.load()
            readFailed = false
            writeFailed = false
        } catch { readFailed = true }
    }

    func collectionCleared(for accountID: UUID) {
        guard accountID == identity.accountID else { return }
        removed = nil
        previous = nil
        savedPage = nil
        reload()
    }

    func saved(_ card: EchoCard) -> Bool {
        gems.contains { $0.card == card }
    }

    @discardableResult
    func keep(_ card: EchoCard) -> Bool {
        guard canInteract, valid(), !support, !saved(card), perspectives.values.contains(where: { $0.card == card }) else { return false }
        let gem = EchoGem(id: UUID(), card: card, savedAt: Date())
        guard persist([gem] + gems) else { return false }
        // Saving the question must never dismiss an unsent answer to it.
        if pageCard?.card == card, lastDrawnPage == pageText || answeredPage == pageText { savedPage = pageText }
        if removed?.card == card { removed = nil }
        return true
    }

    func remove(_ gem: EchoGem) {
        guard gems.contains(gem), persist(gems.filter { $0.id != gem.id }) else { return }
        removed = gem
        if previous?.deck.card == gem.card { previous = nil }
    }

    func undo() {
        guard let removed, !saved(removed.card),
              persist((gems + [removed]).sorted { $0.savedAt > $1.savedAt }) else { return }
        self.removed = nil
    }

    private func persist(_ collection: [EchoGem]) -> Bool {
        guard valid(), !readFailed else { return false }
        do {
            try store.save(collection)
            gems = collection
            writeFailed = false
            return true
        } catch {
            writeFailed = true
            return false
        }
    }
}
#endif

#if ECHO_ENABLED
extension EchoSession {
    static let eventWordLimit = 64
    var eventWordsTooLong: Bool { pageText.count > Self.eventWordLimit || tooLong }

    func editEventWords(_ words: String) {
        guard canInteract, let game, game.editor == .words, presented, dialog == nil else { return }
        // A pasted or dictated sentence must remain editable in full until the user shortens it.
        draft = words
        game.error = nil
        voice.notice = nil
        if words.isEmpty { game.parked = false }
    }

    func openEvents() {
        guard presented, valid(), game == nil else { return }
        let support = store.fileURL.deletingLastPathComponent().deletingLastPathComponent()
        game = EchoEventRound(identity: identity, support: support, saved: gems)
        if game?.progress.finished == true { EchoReturnGate.shared.retire(identity) }
    }

    func retryEventStorage() {
        guard canInteract, presented, valid(), let game, game.storageError else { return }
        let previous = game.progress.openID
        reload()
        guard !readFailed else { return }
        game.restore(gems)
        if previous != game.progress.openID {
            draft = ""
            voice.notice = nil
        }
        if game.progress.finished { EchoReturnGate.shared.retire(identity) }
    }

    func drawEvent() {
        guard canInteract, presented, valid(), dialog == nil else { return }
        game?.draw()
    }

    func retireEvent(save: Bool) -> Bool {
        guard canInteract, presented, valid(), dialog == nil, !support,
              let game, !game.storageError, game.editor == nil, let id = game.progress.openID,
              let snapshot = game.snapshot else { return false }
        if save, !gems.contains(where: { $0.id == id }) {
            let gem = EchoGem(id: id, card: snapshot, savedAt: Date())
            guard persist([gem] + gems) else {
                game.error = "Couldn’t save. Your card is still here."
                return false
            }
        }
        guard game.retire(saved: save) else { return false }
        draft = ""
        voice.notice = nil
        if game.progress.finished { EchoReturnGate.shared.retire(identity) }
        return true
    }

    func submitEvent(approved: Bool? = nil) {
        guard let game, let event = game.event, game.editor == .words,
              let drawID = game.progress.openID, presented, valid(), canSend,
              !support, dialog == nil, !eventWordsTooLong else { return }
        let pick = pageText
        if pick == game.pick && !game.local {
            game.editor = nil
            game.parked = false
            game.error = nil
            draft = ""
            return
        }
        let locale = event.language(for: pick, hint: speechLanguage)
        game.error = nil
        var safety = EchoPolicy(language: locale)
        if safety.send(pick).kind == "support" {
            eventSupport(language: locale)
            return
        }
        guard let request = event.request(pick: pick, language: locale) else {
            completeEvent(pick, ending: "", local: false)
            return
        }
        guard !needsChoice, !(game.parked && aiEnabled && approved == nil) else {
            dialog = .consent
            return
        }
        guard aiEnabled && approved != false else {
            completeEvent(pick, ending: event.localEnding(pick, language: locale), local: true)
            return
        }
        var verified = EchoAIContext()
        guard verified.record(pick) else {
            game.error = "Leave out private details to play along."
            return
        }
        thinking = true
        dispatchEcho(request) { session, outcome in
            guard session.presented, let game = session.game, game.progress.openID == drawID,
                  game.editor == .words, session.pageText == pick else { return }
            switch outcome {
            case .success(.reply("support", _)):
                session.eventSupport(language: locale)
            case .success(.reply(_, let text)):
                session.completeEvent(pick, ending: text, local: false)
            case .failure(.refused):
                game.error = "Let’s try a different idea."
            case .failure(.unauthorized):
                game.error = "Sign in again for an AI ending."
            case .failure(.rateLimited), .failure(.timeout), .failure(.unavailable):
                session.completeEvent(pick, ending: event.localEnding(pick, language: locale), local: true)
            default:
                game.error = "That didn’t work. Try again."
            }
        }
    }

    private func completeEvent(_ pick: String, ending: String, local: Bool) {
        guard let game else { return }
        game.pick = pick
        game.ending = ending
        game.local = local
        game.flipped = false
        game.parked = false
        game.editor = nil
        draft = ""
    }

    private func eventSupport(language: EchoLanguage) {
        policy = EchoPolicy(language: language)
        reflection = policy.enterSupport().text
        game?.editor = nil
        draft = ""
    }
}
#endif
