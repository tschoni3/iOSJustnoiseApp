#if ECHO_ENABLED
import SwiftUI
import XCTest
@testable import justnoiseradio

/// Exercise the real SwiftUI tree at phone widths with synthetic text only.
/// Use the XCTest attachments to inspect typography, scroll position and art.
final class EchoPresentationTests: XCTestCase {
    @MainActor
    func testHostAlwaysOpensDeckAndResumesSameZap() async throws {
        let host = EchoHost()
        let identity = EchoIdentity(accountID: UUID(), start: Date())
        host.open(identity, isCurrent: { true })
        defer { host.reconcile(nil) }
        let session = try XCTUnwrap(host.session)
        let round = try XCTUnwrap(session.game)
        XCTAssertTrue(session.presented)
        let screen = EchoView(session: session).environment(\.scenePhase, .active)
        try await render(screen, name: "Shuffle", expectDeck: true)
        try await render(screen.dynamicTypeSize(.accessibility2), name: "ShuffleCompact", width: 320, height: 568, expectDeck: true)
        XCTAssertEqual(round.progress.count, 0)
        session.leave()
        host.open(identity, isCurrent: { true })
        XCTAssertTrue(session.presented)
        XCTAssertTrue(session.game === round)
        host.reconcile(nil)
        XCTAssertNil(host.session)
        XCTAssertNil(session.game)
        host.open(identity, isCurrent: { false })
        XCTAssertNil(host.session)
    }

    @MainActor
    func testNativeScreens() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("echo-ui-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let identity = EchoIdentity(accountID: UUID(), start: Date().addingTimeInterval(-8))
        let session = EchoSession(identity: identity,
                                  store: EchoGemStore(accountID: identity.accountID, applicationSupportDirectory: directory),
                                  replyDirectory: directory, isCurrent: { true })
        session.present()
        defer { session.end() }
        session.draft = "I miss painting in the garden."
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        let welcome = EchoSheet(session: session).environment(\.colorScheme, .light)
        try await render(welcome, name: "AIConsent", width: 390, height: 574)
        try await render(EchoSheet(session: session).environment(\.colorScheme, .dark),
                         name: "AIConsentDark", width: 390, height: 516)
        try await render(welcome, name: "SmallConsent", width: 320, height: 625)
        try await render(welcome.dynamicTypeSize(.accessibility1), name: "LargeConsent", width: 390, height: 700)
        try await render(EchoPrivacyDetails(expanded: true).padding(20).background(EchoPalette.paper),
                         name: "PrivacyDetails", width: 390, height: 412)
        session.closeSheet()
        session.draft = ""
        for (page, name, height) in [(EchoSession.Dialog.how, "How", 475.0),
                                     (.quietNotes, "QuietConsent", 440), (.rename, "Name", 370)] {
            session.dialog = page
            try await render(EchoSheet(session: session).environment(\.colorScheme, .light), name: name, width: 390, height: height)
        }
        session.closeSheet()
        let source = PreviewSpeech()
        let voice = EchoDictation(source: source)
        let recording = EchoSession(identity: identity, voice: voice, isCurrent: { true })
        recording.present()
        recording.dictate()
        recording.end()

        let zap = HomeZapArt(position: 0, count: 1, diameter: 220, illuminated: true,
                             reduceMotion: false, spin: .pi * 0.42)
            .background { EchoRubLight(accent: HomeLight.color(0), progress: 0.85, spin: 0.42 * .pi, burst: false) }
            .frame(width: 390, height: 398)
            .background(Color(white: 0.045))
        try await render(zap, name: "Rubbing", height: 398)

        session.write()
        session.draft = "I miss teaching pottery."
        session.draft = ""
        session.reducedMotion = true
        session.send(starter: "I am torn between keeping my job and starting a studio.")
        session.send(starter: "I want to protect my income.")
        session.draft = "I miss teaching my evening class."
        session.draft = ""
        session.editSketch()
        session.sketch = EchoSketch(strokes: [
            .init(ink: .green, points: [CGPoint(x: 0.3, y: 0.3), CGPoint(x: 0.35, y: 0.72),
                                       CGPoint(x: 0.6, y: 0.72), CGPoint(x: 0.66, y: 0.3), CGPoint(x: 0.3, y: 0.3)]),
            .init(ink: .green, points: [CGPoint(x: 0.65, y: 0.36), CGPoint(x: 0.75, y: 0.39),
                                       CGPoint(x: 0.75, y: 0.56), CGPoint(x: 0.63, y: 0.58)]),
            .init(ink: .orange, points: [CGPoint(x: 0.46, y: 0.23), CGPoint(x: 0.43, y: 0.15), CGPoint(x: 0.47, y: 0.06)])
        ])
        try await render(EchoSheet(session: session), name: "Sketch", height: 440)
        session.finishSketch()
        XCTAssertEqual(session.attachedSketch?.strokes.count, 3)
        session.reducedMotion = true
        session.choose("card")
        let deck = try XCTUnwrap(session.activeCard)
        session.turn(deck)
        XCTAssertTrue(session.keep(try XCTUnwrap(deck.card)))
        session.turn(deck)
        XCTAssertEqual(deck.card?.title, "The Compass")
        session.answer(deck)
        session.removeSketch()
        session.showGems(true)
        session.revisit(try XCTUnwrap(session.gems.first))
    }

    @MainActor
    private func creativeSession(in directory: URL) throws -> EchoSession {
        let owner = UUID()
        let store = EchoGemStore(accountID: owner, applicationSupportDirectory: directory)
        // Walk one isolated deck. Only the four creative events ask for consent.
        for number in 1...20 {
            let identity = EchoIdentity(accountID: owner, start: Date(timeIntervalSinceReferenceDate: Double(number) * 60))
            let session = EchoSession(identity: identity, store: store, replyDirectory: directory, isCurrent: { true })
            session.present()
            session.openEvents()
            session.drawEvent()
            if session.game?.event?.type == .play {
                session.game?.editor = .words
                return session
            }
            session.end()
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    @MainActor
    func testWelcomeOverDraftAndDismissal() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("echo-sheet-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try creativeSession(in: directory)
        let note = "Ein Glühwürmchen mit einer Taschenlampe"
        session.draft = note
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: EchoView(session: session).environmentObject(NFCViewModel()))
        window.rootViewController = host
        window.isHidden = false
        defer { session.end(); window.isHidden = true; window.rootViewController = nil }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(host.presentedViewController)
        session.submitEvent()
        for _ in 0..<40 {
            if host.presentedViewController != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let sheet = try XCTUnwrap(host.presentedViewController)
        try await Task.sleep(for: .milliseconds(750))
        XCTAssertTrue(sheet.isViewLoaded)
        XCTAssertEqual(session.dialog, .consent)
        XCTAssertFalse(session.aiEnabled)
        // XCTest may run while the host scene isn't foreground. UIKit refuses
        // full-window snapshots then, but the presented view is renderable.
        XCTAssertTrue(sheet.presentingViewController === host)
        sheet.view.layoutIfNeeded()
        let bounds = sheet.view.bounds
        XCTAssertFalse(bounds.isEmpty)
        let image = UIGraphicsImageRenderer(bounds: bounds).image { _ in
            XCTAssertTrue(sheet.view.drawHierarchy(in: bounds, afterScreenUpdates: true))
        }
        let attachment = XCTAttachment(image: image, quality: .original)
        attachment.name = "PresentedWelcome"
        attachment.lifetime = .keepAlways
        add(attachment)
        session.closeSheet()
        // The binding clears immediately. UIKit completes its transition asynchronously,
        // so wait for the dismissal just as we wait for presentation above.
        XCTAssertNil(session.dialog)
        for _ in 0..<40 {
            if host.presentedViewController == nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(host.presentedViewController)
        XCTAssertNil(sheet.presentingViewController)
        XCTAssertEqual(session.draft, note)
        XCTAssertTrue(session.needsChoice)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertEqual(session.game?.editor, .words)
        XCTAssertEqual(session.game?.pick, "")
    }

    @MainActor
    func testTwoGermanDictationsKeepOneUnsentDraftAcrossReturnToZap() async throws {
        let source = PreviewSpeech()
        let voice = EchoDictation(source: source)
        voice.select(.de)
        let session = EchoSession(identity: EchoIdentity(accountID: UUID(), start: Date()),
                                  voice: voice, isCurrent: { true })
        session.present()
        defer { session.end() }
        let first = "Ich male heute im Garten und morgen fahre ich mit dem Fahrrad zum See."
        let second = "Ich weiß noch nicht, ob ich die blaue Jacke mitnehme."
        source.words = first
        session.dictate()
        voice.stop()
        source.receive?(.transcript(first, final: true))
        XCTAssertEqual(session.draft, first)
        source.words = "Ich weiß noch nicht"
        session.dictate()
        XCTAssertEqual(voice.recordingLanguage, "de")
        XCTAssertEqual(session.draft, first)
        source.receive?(.transcript(second, final: false))
        voice.stop()
        source.receive?(.transcript(second, final: true))
        let expected = first + " " + second
        XCTAssertEqual(session.draft, expected)
        session.dictate()
        let interrupted = try XCTUnwrap(source.receive)
        voice.cancel()
        interrupted(.transcript("Verworfen", final: true))
        XCTAssertEqual(session.draft, expected)
        session.leave()
        XCTAssertFalse(session.presented)
        session.present()
        XCTAssertEqual(session.draft, expected)
        XCTAssertTrue(session.messages.isEmpty)
        XCTAssertTrue(session.privateDraft)
    }

    @MainActor
    func testEndingMountedEventDoesNotReenterNotebook() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("echo-end-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try creativeSession(in: directory)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        // A card presentation must never depend on the notebook's NFC clock, even during teardown.
        let host = UIHostingController(rootView: EchoView(session: session))
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        host.view.layoutIfNeeded()
        session.editEventWords("Ein Glühwürmchen mit einer Taschenlampe")
        session.submitEvent()
        session.confirmReply(useAI: false)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertFalse(try XCTUnwrap(session.game).ending.isEmpty)
        session.end()
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(session.game)
        XCTAssertFalse(session.presented)
    }

    @MainActor
    func testCardEditorKeepsDraftAcrossKeyboardSizesAndReturnToZap() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("echo-input-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try creativeSession(in: directory)
        defer { session.end() }
        let game = try XCTUnwrap(session.game)
        let draw = try XCTUnwrap(game.progress.openID)
        let note = "Ein Glühwürmchen mit einer Taschenlampe"
        let screen = EchoView(session: session).environmentObject(NFCViewModel())
        session.draft = note
        try await render(screen, name: "CardEditor", height: 720)
        XCTAssertEqual(game.editor, .words)
        XCTAssertEqual(session.visibleDraft, note)
        try await render(screen, name: "CardEditorCompact", width: 320, height: 454)
        XCTAssertEqual(session.visibleDraft, note)
        session.leave()
        XCTAssertFalse(session.presented)
        XCTAssertTrue(game.parked)
        session.present()
        session.openEvents()
        XCTAssertTrue(session.game === game)
        XCTAssertEqual(game.progress.openID, draw)
        XCTAssertEqual(game.editor, .words)
        XCTAssertEqual(session.visibleDraft, note)
        try await render(screen, name: "CardEditorReopened", height: 720)
        session.submitEvent()
        XCTAssertEqual(session.dialog, .consent)
        session.confirmReply(useAI: false)
        XCTAssertNil(game.editor)
        XCTAssertEqual(game.pick, note)
        XCTAssertFalse(game.ending.isEmpty)
        XCTAssertTrue(game.local)
        XCTAssertTrue(session.draft.isEmpty)
        XCTAssertEqual(game.progress.openID, draw)
        try await render(screen, name: "CardWithEnding", height: 720)
    }

    @MainActor
    func testGuidedWelcomeVoiceOfferAndSketch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("echo-guide-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = UUID()
        let source = PreviewSpeech()
        let session = EchoSession(identity: EchoIdentity(accountID: owner, start: Date()),
                                  store: EchoGemStore(accountID: owner, applicationSupportDirectory: directory),
                                  names: EchoNameStore(accountID: owner, applicationSupportDirectory: directory),
                                  voice: EchoDictation(source: source), replyDirectory: directory, isCurrent: { true })
        session.present()
        defer { session.end() }
        source.words = "Ich möchte meinen Job kündigen, aber ich traue mich nicht."
        session.dictate()
        session.voice.stop()
        source.receive?(.transcript(source.words, final: true))
        session.submit()
        XCTAssertEqual(session.dialog, .consent)
        session.reducedMotion = true
        session.confirmReply(useAI: false)
        XCTAssertTrue(session.cardOffered)
        session.rename("Mein Gedankensammler")
        XCTAssertEqual(session.name, "Mein Gedankensammler")
        session.reducedMotion = true
        session.revealOfferedCard()
        let deck = try XCTUnwrap(session.activeCard)
        let original = try XCTUnwrap(deck.card)
        session.closeSheet()
        session.rename("Echo")
        session.openCard(deck)
        session.sketchOnCard(deck)
        session.sketch = EchoSketch(strokes: [.init(ink: .blue, points: [
            CGPoint(x: 0.1, y: 0.64), CGPoint(x: 0.5, y: 0.23), CGPoint(x: 0.9, y: 0.64)])])
        try await render(EchoSheet(session: session), name: "GuidedDrawing", height: 554)
        session.finishSketch()
        let illustrated = try XCTUnwrap(session.activeCard?.card)
        XCTAssertEqual(illustrated.question, original.question)
        XCTAssertTrue(session.keep(illustrated))
        source.words = "Ich würde gern wieder mehr mit Menschen arbeiten."
        session.answer(try XCTUnwrap(session.activeCard))
        XCTAssertFalse(session.voice.isListening)
        session.dictate()
        XCTAssertTrue(session.voice.isListening)
        XCTAssertEqual(session.writingPrompt?.question, original.question)
    }

    @MainActor
    func testNotebookRideJourney() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("echo-book-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = UUID()
        let store = EchoGemStore(accountID: owner, applicationSupportDirectory: directory)
        let session = EchoSession(identity: EchoIdentity(accountID: owner, start: Date()),
                                  store: store, replyDirectory: directory, isCurrent: { true })
        session.present()
        defer { session.end() }
        session.setAI(false)
        session.draft = "Ich vermisse meine Sonntagsrunde am Fluss. Dort habe ich so oft angehalten."
        session.submit()
        try await Task.sleep(for: .milliseconds(440))
        session.openPageCard()
        let deck = try XCTUnwrap(session.activeCard)
        XCTAssertNil(deck.card)
        session.reducedMotion = true
        session.turn(deck)
        let card = try XCTUnwrap(deck.card)
        XCTAssertEqual(card.title, "Der Kompass")
        XCTAssertTrue(session.keep(card))
        session.showGems(true)
        session.leaveCollection()
        XCTAssertTrue(session.activeCard === deck)
    }

    @MainActor
    private func render<Content: View>(_ view: Content, name: String, width: CGFloat = 390, height: CGFloat = 760, expectDeck: Bool = false) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let controller = UIHostingController(rootView: view)
        controller.safeAreaRegions = []
        window.rootViewController = controller
        window.frame = CGRect(x: 0, y: 0, width: width, height: height)
        window.isHidden = false
        defer { window.isHidden = true; window.rootViewController = nil }
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(expectDeck ? 3600 : 260))
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            XCTAssertTrue(controller.view.drawHierarchy(in: bounds, afterScreenUpdates: true))
        }
        let attachment = XCTAttachment(image: image, quality: .original)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if expectDeck {
            // A successful drawHierarchy can still capture only the header.
            let side = 48
            let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side,
                bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(try XCTUnwrap(image.cgImage), in: CGRect(x: 0, y: 0, width: side, height: side))
            let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var red = 0
            for y in 12..<36 {
                for x in 8..<40 {
                    let i = (side * y + x) * 4
                    if bytes[i] > 100 && bytes[i+1] < 95 && bytes[i+2] < 105 { red += 1 }
                }
            }
            XCTAssertGreaterThan(red, 50, "Missing red deck in " + name)
        }
    }
}

@MainActor private final class PreviewSpeech: EchoVoiceSource {
    var words = "I miss seeing someone make their first cup."
    var receive: (@MainActor (EchoVoiceEvent) -> Void)?
    func available(language: String) -> Bool { true }
    func start(language: String, receive: @escaping @MainActor (EchoVoiceEvent) -> Void) {
        self.receive = receive
        receive(.listening)
        for level in [0.12, 0.22, 0.6, 0.4, 0.83, 0.2, 0.35, 0.6, 0.88, 0.92, 0.38, 0.4,
                      0.12, 0.45, 0.54, 0.95, 0.74, 0.92, 0.64] { receive(.level(level)) }
        receive(.transcript(words, final: false))
    }
    func stopAudio() {}
    func cancel() { receive = nil }
}
#endif
