#if ECHO_ENABLED
import AVFoundation
import Speech
import XCTest
@testable import justnoiseradio

@MainActor
final class EchoDictationTests: XCTestCase {
    func testInitialLanguagePicksFirstSupportedSystemPreferenceWithoutStartingAudio() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        XCTAssertEqual(voice.initialLanguage(preferredLanguages: ["de-DE", "en-US"]), "de")
        XCTAssertEqual(voice.initialLanguage(preferredLanguages: ["en-GB", "de-AT"]), "en")
        XCTAssertEqual(voice.initialLanguage(preferredLanguages: ["fr", "de-CH"]), "de")
        XCTAssertEqual(voice.initialLanguage(preferredLanguages: ["fr"]), "en")
        source.languages = ["en"]
        XCTAssertEqual(voice.initialLanguage(preferredLanguages: ["de", "en"]), "en")
        XCTAssertTrue(source.receivers.isEmpty)
    }

    func testRecognitionIsLocalAndDeliversWordsWhileSpeaking() {
        let request = EchoDeviceSpeech.makeRequest()
        XCTAssertTrue(request.requiresOnDeviceRecognition)
        XCTAssertTrue(request.shouldReportPartialResults)
        XCTAssertEqual(request.taskHint, .dictation)
    }

    func testLanguageComparisonRewardsWholeUtteranceAndRetainsPreviewForTies() {
        let short = EchoSpeechCandidate(text: "You", confidence: 0.99, duration: 0.26)
        let german = EchoSpeechCandidate(text: "Ein Glühwürmchen mit einer Taschenlampe",
                                         confidence: 0.85, duration: 2.8)
        let other = EchoSpeechCandidate(text: "One idea", confidence: 0.86, duration: 2.8)
        XCTAssertEqual(EchoSpeechCandidate.best(short, german)?.text, german.text)
        XCTAssertEqual(EchoSpeechCandidate.best(german, short)?.text, german.text)
        XCTAssertEqual(EchoSpeechCandidate.best(german, other)?.text, german.text)
        XCTAssertEqual(EchoSpeechCandidate.best(other, german)?.text, other.text)
        XCTAssertEqual(EchoSpeechCandidate.best(german, nil)?.text, german.text)
        XCTAssertEqual(EchoSpeechCandidate.best(nil, other)?.text, other.text)
        XCTAssertNil(EchoSpeechCandidate.best(nil, nil))
    }

    func testHighConfidenceFragmentCannotOutscoreANearlyCompleteTakeInEitherLanguage() {
        let short = EchoSpeechCandidate(text: "You", confidence: 1, duration: 0.21)
        let german = EchoSpeechCandidate(text: "Ein Glühwürmchen mit einer Taschenlampe",
                                         confidence: 0.34, duration: 2.8)
        let shortGerman = EchoSpeechCandidate(text: "Garten", confidence: 0.97, duration: 0.43)
        let english = EchoSpeechCandidate(text: "I like painting in the garden", confidence: 0.38, duration: 2.3)
        for (piece, take) in [(short, german), (shortGerman, english)] {
            XCTAssertEqual(EchoSpeechCandidate.best(piece, take)?.text, take.text)
            XCTAssertEqual(EchoSpeechCandidate.best(take, piece)?.text, take.text)
        }
        let missingTiming = EchoSpeechCandidate(text: "You.", confidence: 0.99, duration: 0)
        XCTAssertEqual(EchoSpeechCandidate.best(missingTiming, german)?.text, german.text)
        XCTAssertEqual(EchoSpeechCandidate.best(short, nil)?.text, short.text)
        XCTAssertFalse(EchoSpeechCandidate.collapsed("103", after: "one hundred and three"))
    }

    func testSpeechInputRetainsAnIndependentTakeOnceAndOnlyWhenComparing() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32))
        buffer.frameLength = 32
        let channel = try XCTUnwrap(buffer.floatChannelData)[0]
        for compare in [true, false] {
            let feed = EchoSpeechInput(request: EchoDeviceSpeech.makeRequest(), format: format, compare: compare)
            for value: Float in [0.1, 0.2] {
                for i in 0..<32 { channel[i] = value }
                feed.append(buffer)
            }
            XCTAssertNil(feed.takeSample())
            feed.endAudio()
            feed.endAudio()
            feed.append(buffer)
            if compare {
                let take = try XCTUnwrap(feed.takeSample())
                XCTAssertEqual(take.frameLength, 64)
                let values = try XCTUnwrap(take.floatChannelData)[0]
                XCTAssertEqual(values[0], 0.1)
                XCTAssertEqual(values[63], 0.2)
            }
            XCTAssertNil(feed.takeSample())
        }
    }

    func testStopKeepsLongerPartialIfBothPassesCollapseToOneShortWord() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var results: [String] = []
        let line = "Ein Glühwürmchen mit einer Taschenlampe"
        voice.start(language: "de") { results.append($0) }
        let receive = source.receivers[0]
        receive(.listening)
        receive(.transcript(line, final: false))
        voice.stop()
        receive(.comparing)
        receive(.transcript("You", final: false))
        XCTAssertEqual(voice.partialTranscript, line)
        XCTAssertTrue(results.isEmpty)
        receive(.transcript("You.", final: true))
        receive(.transcript("Stale", final: true))
        XCTAssertEqual(results, [line])
        XCTAssertFalse(voice.isActive)
    }

    func testQueuedInterruptionAfterStopStillAllowsTheAlternateFinal() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var results: [String] = []
        voice.start(language: "en") { results.append($0) }
        let receive = source.receivers[0]
        receive(.listening)
        receive(.transcript("You", final: false))
        voice.stop()
        receive(.interrupted)
        receive(.comparing)
        receive(.interrupted)
        XCTAssertEqual(source.stops, 1)
        XCTAssertFalse(voice.isListening)
        XCTAssertTrue(voice.isFinishing)
        XCTAssertTrue(results.isEmpty)
        receive(.transcript("Ich male heute im Garten.", final: true))
        XCTAssertEqual(results, ["Ich male heute im Garten."])
        XCTAssertNil(voice.notice)
    }

    func testCancellationDuringSecondPassDropsBothCandidatesAndAnyLateCallbacks() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var results: [String] = []
        voice.start(language: "en") { results.append($0) }
        let receive = source.receivers[0]
        receive(.listening)
        receive(.endOfInput)
        receive(.comparing)
        receive(.transcript("You", final: false))
        voice.cancel()
        voice.start(language: "en") { results.append($0) }
        source.receivers[1](.listening)
        receive(.comparing)
        receive(.transcript("Ein Glühwürmchen", final: true))
        XCTAssertTrue(voice.isListening)
        XCTAssertTrue(voice.partialTranscript.isEmpty)
        source.receivers[1](.transcript("Fresh", final: true))
        XCTAssertEqual(results, ["Fresh"])
    }

    func testAutomaticDictationFallsBackToInstalledLanguageAndDeliversOnce() {
        let source = VoiceSourceSpy()
        source.languages = ["de"]
        let voice = EchoDictation(source: source)
        var results = [String]()
        voice.start(language: "en") { results.append($0) }
        XCTAssertEqual(voice.recordingLanguage, "de")
        let receive = source.receivers[0]
        receive(.listening)
        receive(.transcript("You", final: false))
        receive(.endOfInput)
        XCTAssertEqual(source.stops, 1)
        XCTAssertTrue(voice.isFinishing)
        XCTAssertTrue(results.isEmpty)
        receive(.transcript("Ein Glühwürmchen", final: true))
        receive(.transcript("Stale", final: true))
        XCTAssertEqual(results, ["Ein Glühwürmchen"])
    }

    #if !targetEnvironment(simulator)
    func testAutomaticGermanAndEnglishWithOppositeHintsOnDevice() async throws {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw XCTSkip("Speech permission has not been granted on this device.")
        }
        let bundle = Bundle(for: EchoDictationTests.self)
        for (code, expected) in [("de", "Ich male heute im Garten"), ("en", "I like painting in the garden")] {
            guard let url = bundle.url(forResource: "EchoDevicePhrase-" + code, withExtension: "wav") else {
                throw XCTSkip("Synthetic speech fixtures are only included in local device QA.")
            }
            let source = EchoDeviceSpeech()
            defer { source.cancel() }
            let primary = try XCTUnwrap(source.localRecognizer(language: code == "de" ? "en" : "de"))
            XCTAssertTrue(source.available(language: code))
            let file = try AVAudioFile(forReading: url)
            let audio = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                       frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: audio)
            var answer: String?
            let feed = source.beginRecognition(using: primary, format: file.processingFormat) { event in
                switch event {
                case .transcript(let text, final: true): answer = text
                case .unavailable: answer = ""
                default: break
                }
            }
            feed.append(audio)
            source.stopAudio()
            for _ in 0..<80 {
                if answer != nil { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            let words = try XCTUnwrap(answer).lowercased().split { !$0.isLetter }
            XCTAssertEqual(words, expected.lowercased().split { !$0.isLetter })
        }
    }
    #endif

    func testMeterUsesActualAudioEnergyIncludingSecondChannelAndClampsOutput() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        XCTAssertEqual(EchoInputMeter.level(buffer), 0)
        buffer.frameLength = 4
        let channels = try XCTUnwrap(buffer.floatChannelData)
        for i in 0..<4 {
            channels[0][i] = 0
            channels[1][i] = 0
        }
        XCTAssertEqual(EchoInputMeter.level(buffer), 0)
        for i in 0..<4 { channels[1][i] = i.isMultiple(of: 2) ? 0.01 : -0.01 }
        XCTAssertEqual(EchoInputMeter.level(buffer), 1.0 / 3, accuracy: 0.001)
        for i in 0..<4 { channels[0][i] = 1 }
        XCTAssertEqual(EchoInputMeter.level(buffer), 1)
    }

    func testLiveTranscriptAndLevelsAreTransientUntilFinalReview() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var results: [String] = []
        voice.start(language: "en") { results.append($0) }
        let receive = source.receivers[0]
        XCTAssertTrue(voice.isActive)
        XCTAssertFalse(voice.isListening)
        receive(.level(0.7))
        XCTAssertEqual(voice.level, 0)
        receive(.listening)
        XCTAssertTrue(voice.isListening)
        receive(.transcript(" First  ", final: false))
        XCTAssertEqual(voice.partialTranscript, "First")
        receive(.transcript("First thought", final: false))
        XCTAssertEqual(voice.partialTranscript, "First thought")
        receive(.level(.nan))
        XCTAssertEqual(voice.level, 0)
        receive(.level(1.4))
        XCTAssertEqual(voice.level, 1)
        for n in 1...25 { receive(.level(Double(n) / 50)) }
        XCTAssertEqual(voice.level, 0.5)
        XCTAssertEqual(voice.levels.count, 19)
        XCTAssertEqual(voice.levels.last, 0.5)
        XCTAssertTrue(results.isEmpty)
        voice.stop()
        XCTAssertFalse(voice.isListening)
        XCTAssertTrue(voice.isFinishing)
        receive(.level(0.9))
        XCTAssertEqual(voice.level, 0)
        XCTAssertTrue(voice.levels.isEmpty)
        XCTAssertEqual(voice.partialTranscript, "First thought")
        receive(.transcript("First thought.", final: true))
        XCTAssertEqual(results, ["First thought."])
        XCTAssertTrue(voice.partialTranscript.isEmpty)
        XCTAssertFalse(voice.isActive)
        XCTAssertFalse(voice.isFinishing)
    }

    func testCancelAndErrorsForgetTranscriptAndLevelsAndIgnoreLateEvents() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        for event in [nil, .interrupted, .unavailable] as [EchoVoiceEvent?] {
            voice.start(language: "de") { _ in XCTFail("Unconfirmed voice input reached the draft") }
            guard let receive = source.receivers.last else { return XCTFail("Voice failed to start") }
            receive(.listening)
            receive(.level(0.8))
            receive(.transcript("Ein Gedanke", final: false))
            if let event { receive(event) } else { voice.cancel() }
            receive(.level(0.7))
            receive(.transcript("Late", final: true))
            XCTAssertFalse(voice.isActive)
            XCTAssertFalse(voice.isListening)
            XCTAssertTrue(voice.partialTranscript.isEmpty)
            XCTAssertTrue(voice.levels.isEmpty)
            XCTAssertEqual(voice.level, 0)
            XCTAssertEqual(voice.notice != nil, event != nil)
        }
    }

    func testUnavailableAndDeniedLeaveDraftAloneAndAllowRetry() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var draft = "Typed"
        voice.start(language: "fr") { draft += $0 }
        XCTAssertFalse(voice.isActive)
        XCTAssertNotNil(voice.notice)
        XCTAssertTrue(source.receivers.isEmpty)

        voice.start(language: "de") { draft += $0 }
        XCTAssertTrue(voice.isActive)
        source.receivers[0](.denied)
        XCTAssertEqual(draft, "Typed")
        XCTAssertFalse(voice.isActive)
        XCTAssertTrue(voice.notice?.contains("Settings") == true)

        voice.start(language: "de") { draft += " " + $0 }
        XCTAssertNil(voice.notice)
        source.receivers[1](.listening)
        source.receivers[1](.transcript("  Ein Gedanke.  ", final: true))
        source.receivers[1](.transcript("Duplicate", final: true))
        XCTAssertEqual(draft, "Typed Ein Gedanke.")
        XCTAssertFalse(voice.isActive)
    }

    func testStopReleasesMicImmediatelyAndPrefersFinalOverPartial() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var results: [String] = []
        voice.start(language: "en") { results.append($0) }
        voice.start(language: "en") { _ in XCTFail("Already active") }
        XCTAssertEqual(source.receivers.count, 1)
        let receive = source.receivers[0]
        receive(.listening)
        receive(.transcript("One", final: false))
        voice.stop()
        voice.stop()
        XCTAssertEqual(source.stops, 1)
        XCTAssertTrue(results.isEmpty)
        receive(.transcript("One moment", final: true))
        receive(.unavailable)
        XCTAssertEqual(results, ["One moment"])
        XCTAssertNil(voice.notice)
        XCTAssertFalse(voice.isActive)
    }

    func testStopFallsBackToLatestPartialAndSilenceNeverAppends() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var results: [String] = []
        voice.start(language: "en") { results.append($0) }
        source.receivers[0](.listening)
        source.receivers[0](.transcript("One", final: false))
        source.receivers[0](.transcript("One more", final: false))
        voice.stop()
        source.receivers[0](.unavailable)
        XCTAssertEqual(results, ["One more"])
        voice.start(language: "en") { results.append($0) }
        source.receivers[1](.listening)
        source.receivers[1](.transcript("  ", final: true))
        XCTAssertEqual(results, ["One more"])
        XCTAssertNotNil(voice.notice)
        XCTAssertFalse(voice.isActive)
    }

    func testCancelInvalidatesPermissionInterruptionAndLateFinishAcrossAttempts() {
        let source = VoiceSourceSpy()
        let voice = EchoDictation(source: source)
        var results: [String] = []
        voice.start(language: "en") { results.append($0) }
        voice.stop()
        XCTAssertFalse(voice.isActive)
        voice.start(language: "en") { results.append($0) }
        source.receivers[0](.denied)
        XCTAssertNil(voice.notice)
        source.receivers[1](.listening)
        source.receivers[1](.transcript("Partial", final: false))
        source.receivers[1](.interrupted)
        XCTAssertFalse(voice.isActive)
        XCTAssertNotNil(voice.notice)
        voice.start(language: "en") { results.append($0) }
        source.receivers[2](.listening)
        voice.stop()
        voice.cancel()
        voice.start(language: "en") { results.append($0) }
        for stale in source.receivers.prefix(3) {
            stale(.transcript("Stale", final: true))
            stale(.interrupted)
        }
        XCTAssertTrue(results.isEmpty)
        XCTAssertTrue(voice.isActive)
        XCTAssertNil(voice.notice)
        source.receivers[3](.listening)
        source.receivers[3](.transcript("Fresh", final: true))
        XCTAssertEqual(results, ["Fresh"])
        XCTAssertEqual(source.cancels, 4)
    }
}

@MainActor
private final class VoiceSourceSpy: EchoVoiceSource {
    var receivers: [@MainActor (EchoVoiceEvent) -> Void] = []
    var stops = 0
    var cancels = 0
    var languages = ["en", "de"]
    func available(language: String) -> Bool { languages.contains(language) }
    func start(language: String, receive: @escaping @MainActor (EchoVoiceEvent) -> Void) {
        receivers.append(receive)
    }
    func stopAudio() { stops += 1 }
    func cancel() { cancels += 1 }
}
#endif
