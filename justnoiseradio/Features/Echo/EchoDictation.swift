#if ECHO_ENABLED
import Accelerate
import AVFoundation
import Foundation
import Observation
import Speech

enum EchoVoiceEvent: Sendable {
    case listening, endOfInput, comparing, denied, interrupted, unavailable
    case level(Double)
    case transcript(String, final: Bool)
}

enum EchoSpeechChoice: String, CaseIterable {
    case automatic, de, en
}

/// Convert each PCM buffer to one unitless meter value. No copied or retained audio.
enum EchoInputMeter {
    static func level(_ buffer: AVAudioPCMBuffer) -> Double {
        guard buffer.frameLength > 0, let channels = buffer.floatChannelData else { return 0 }
        var rms: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            var value: Float = 0
            vDSP_rmsqv(channels[channel], vDSP_Stride(buffer.stride), &value, vDSP_Length(buffer.frameLength))
            if value.isFinite { rms = max(rms, value) }
        }
        guard rms > 0 else { return 0 }
        // Map -54…-12 dBFS to the visible range, suppressing the background noise floor.
        return min(1, max(0, (20 * log10(Double(rms)) + 54) / 42))
    }
}

@MainActor
protocol EchoVoiceSource: AnyObject {
    func available(language: String) -> Bool
    func start(language: String, receive: @escaping @MainActor (EchoVoiceEvent) -> Void)
    func stopAudio()
    func cancel()
}

/// One explicit tap starts one attempt. Only the composer receives a result for review.
@MainActor @Observable
final class EchoDictation {
    private static let preferenceKey = "echo.dictation.language"
    private let preferences: UserDefaults?
    private(set) var choice: EchoSpeechChoice
    private(set) var recordingLanguage = ""
    var isActive: Bool { attempt != nil }
    private(set) var isListening = false
    private(set) var isFinishing = false
    private(set) var partialTranscript = ""
    private(set) var level = 0.0
    private(set) var levels: [Double] = []
    var notice: String?

    private var attempt: UUID?
    private let source: any EchoVoiceSource
    @ObservationIgnored private var onResult: ((String) -> Void)?
    @ObservationIgnored private var deadline: Task<Void, Never>?
    @ObservationIgnored private var silence: Task<Void, Never>?

    init(source: (any EchoVoiceSource)? = nil, preferences: UserDefaults? = nil) {
        self.source = source ?? EchoDeviceSpeech()
        self.preferences = preferences
        choice = preferences?.string(forKey: Self.preferenceKey).flatMap(EchoSpeechChoice.init(rawValue:)) ?? .automatic
    }

    func select(_ value: EchoSpeechChoice) {
        guard !isActive else { return }
        choice = value
        notice = nil
        if value == .automatic { preferences?.removeObject(forKey: Self.preferenceKey) }
        else { preferences?.set(value.rawValue, forKey: Self.preferenceKey) }
    }

    func available(language: String) -> Bool {
        source.available(language: language)
    }

    func initialLanguage(preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        for identifier in preferredLanguages {
            guard let code = Locale(identifier: identifier).language.languageCode?.identifier,
                  code == "en" || code == "de", available(language: code) else { continue }
            return code
        }
        return "en"
    }

    func start(language: String, onResult: @escaping (String) -> Void) {
        guard !isActive else { return }
        notice = nil
        var hint = language
        if ["de", "en"].contains(hint), !available(language: hint) {
            hint = hint == "de" ? "en" : "de"
        }
        recordingLanguage = hint
        guard available(language: hint) else { return showUnavailable() }
        let id = UUID()
        attempt = id
        self.onResult = onResult
        source.start(language: hint) { [weak self] event in
            guard let self, self.attempt == id else { return }
            self.receive(event, id: id)
        }
    }

    func stop() {
        guard let id = attempt, !isFinishing else { return }
        guard isListening else { return cancel() } // Stopped while asking permission.
        // A short utterance may not have produced a partial yet. Turn off the mic
        // immediately, then allow a bounded final response from the existing buffers.
        isFinishing = true
        resetMeter()
        silence?.cancel()
        awaitFinalResult(id)
        source.stopAudio()
    }

    private func awaitFinalResult(_ id: UUID) {
        deadline?.cancel()
        deadline = Task { [weak self] in
            // The microphone is already closing. Bound each sequential pass.
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, self?.attempt == id, self?.isFinishing == true else { return }
            self?.finish()
        }
    }

    func cancel() {
        attempt = nil
        onResult = nil
        partialTranscript = ""
        notice = nil
        resetMeter()
        isFinishing = false
        silence?.cancel()
        deadline?.cancel()
        source.cancel()
    }

    private func resetMeter() {
        isListening = false
        level = 0
        levels.removeAll()
    }

    private func receive(_ event: EchoVoiceEvent, id: UUID) {
        switch event {
        case .listening:
            guard !isListening, !isFinishing else { return }
            isListening = true
            deadline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(55))
                guard !Task.isCancelled, self?.attempt == id else { return }
                self?.stop()
            }
            stopAfterSilence(id, delay: .seconds(10))
        case .endOfInput:
            if isListening { stop() }
        case .comparing:
            // A slow first result must not expire the second recognizer on launch.
            if isFinishing { awaitFinalResult(id) }
        case .level(let value):
            guard isListening else { return }
            level = value.isFinite ? min(1, max(0, value)) : 0
            // A centered 37-bar waveform needs only the latest nineteen levels.
            if levels.count == 19 { levels.removeFirst() }
            levels.append(level)
        case .transcript(let text, let final):
            guard isListening || isFinishing else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if (isFinishing || final), EchoSpeechCandidate.collapsed(trimmed, after: partialTranscript) {
                if final { finish() }
                return
            }
            if !trimmed.isEmpty, partialTranscript != trimmed {
                partialTranscript = trimmed
                if !isFinishing { stopAfterSilence(id, delay: .seconds(5)) }
            }
            if final { finish() }
        case .denied:
            cancel()
            notice = String(localized: "Allow microphone and speech recognition in Settings, or type instead.")
        case .interrupted:
            // A queued audio-session notification may arrive after Stop. The
            // local recognizers can still finish using the samples already read.
            guard !isFinishing else { return }
            cancel()
            notice = String(localized: "Dictation was interrupted. Try again or type.")
        case .unavailable:
            if isFinishing { finish() } else { showUnavailable() }
        }
    }

    private func stopAfterSilence(_ id: UUID, delay: Duration) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, self?.attempt == id else { return }
            self?.stop()
        }
    }

    private func finish() {
        let text = partialTranscript
        let completion = onResult
        cancel()
        guard !text.isEmpty else {
            notice = String(localized: "No speech detected. Try again or type.")
            return
        }
        completion?(text)
    }

    private func showUnavailable() {
        cancel()
        notice = String(localized: "Dictation isn’t available on this iPhone right now. You can still type.")
    }
}

@MainActor
final class EchoDeviceSpeech: EchoVoiceSource {
    private lazy var session = AVAudioSession.sharedInstance()
    private var permissionTask: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var input: EchoSpeechInput?
    private var passID: UUID?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizers: [String: SFSpeechRecognizer] = [:]
    private var observations: [NSObjectProtocol] = []
    private var restoreSession: (() -> Void)?

    func available(language: String) -> Bool {
        localRecognizer(language: language) != nil
    }

    func localRecognizer(language: String) -> SFSpeechRecognizer? {
        guard let fallback = ["en": "en-US", "de": "de-DE"][language] else { return nil }
        let preferred = Locale.preferredLanguages.filter {
            Locale(identifier: $0).language.languageCode?.identifier == language
        }
        for identifier in preferred + [fallback] {
            guard let candidate = recognizers[identifier] ?? SFSpeechRecognizer(locale: Locale(identifier: identifier)),
                  candidate.locale.language.languageCode?.identifier == language else { continue }
            recognizers[identifier] = candidate
            // Availability and installed on-device assets can change after the first attempt.
            if candidate.supportsOnDeviceRecognition && candidate.isAvailable { return candidate }
        }
        return nil
    }

    func start(language: String, receive: @escaping @MainActor (EchoVoiceEvent) -> Void) {
        permissionTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let authorized: Bool = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
            guard !Task.isCancelled else { return }
            guard authorized else { return receive(.denied) }
            let granted = await AVAudioApplication.requestRecordPermission()
            guard let self, !Task.isCancelled else { return }
            guard granted else { return receive(.denied) }
            guard let local = self.localRecognizer(language: language) else {
                return receive(.unavailable)
            }
            do {
                try self.listen(using: local, receive: receive)
            } catch {
                receive(.unavailable)
            }
        }
    }

    static func makeRequest() -> SFSpeechAudioBufferRecognitionRequest {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        return request
    }

    private func listen(
        using recognizer: SFSpeechRecognizer,
        receive: @escaping @MainActor (EchoVoiceEvent) -> Void
    ) throws {
        let category = session.category
        let mode = session.mode
        let options = session.categoryOptions
        try session.setCategory(.record, mode: .default, options: [])
        restoreSession = { [session] in
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(category, mode: mode, options: options)
        }
        try session.setActive(true)
        guard session.isInputAvailable else { return receive(.unavailable) }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { return receive(.unavailable) }

        let feed = beginRecognition(using: recognizer, format: format, receive: receive)
        self.engine = engine
        Self.installTap(input, format: format, feed: feed, receive: receive)
        engine.prepare()
        try engine.start()
        let interruptions: [Notification.Name] = [
            AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification,
            .AVAudioEngineConfigurationChange
        ]
        observations = interruptions.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                DispatchQueue.main.async { receive(.interrupted) }
            }
        }
        receive(.listening)
    }

    // Both passes use the same utterance. iOS may reject a second concurrent task
    // with error 1100, so wait for the live recognizer to end before comparing.
    func beginRecognition(
        using primary: SFSpeechRecognizer, format: AVAudioFormat,
        receive: @escaping @MainActor (EchoVoiceEvent) -> Void
    ) -> EchoSpeechInput {
        let other = primary.locale.language.languageCode?.identifier == "de" ? "en" : "de"
        let alternate = localRecognizer(language: other)
        let request = Self.makeRequest()
        let feed = EchoSpeechInput(request: request, format: format, compare: alternate != nil)
        input = feed
        recognize(primary, request: request, receive: receive) { [weak self] first in
            guard let self else { return }
            guard let alternate, alternate.supportsOnDeviceRecognition, alternate.isAvailable else {
                return Self.deliver(first, to: receive)
            }
            if first == nil, self.engine != nil, let live = self.input {
                let fallback = Self.makeRequest()
                self.recognize(alternate, request: fallback, receive: receive) { candidate in
                    Self.deliver(candidate, to: receive)
                }
                live.redirect(to: fallback)
                return
            }
            if self.engine != nil { receive(.endOfInput) }
            guard let sample = self.input?.takeSample() else { return Self.deliver(first, to: receive) }
            receive(.comparing)
            if let first { receive(.transcript(first.text, final: false)) }
            let second = Self.makeRequest()
            second.shouldReportPartialResults = false
            self.recognize(alternate, request: second, receive: receive) { candidate in
                Self.deliver(EchoSpeechCandidate.best(first, candidate), to: receive)
            }
            second.append(sample)
            second.endAudio()
        }
        return feed
    }

    private static func deliver(_ candidate: EchoSpeechCandidate?, to receive: @MainActor (EchoVoiceEvent) -> Void) {
        if let candidate { receive(.transcript(candidate.text, final: true)) }
        else { receive(.unavailable) }
    }

    private func recognize(
        _ local: SFSpeechRecognizer, request: SFSpeechAudioBufferRecognitionRequest,
        receive: @escaping @MainActor (EchoVoiceEvent) -> Void,
        finished: @escaping @MainActor (EchoSpeechCandidate?) -> Void
    ) {
        let id = UUID()
        passID = id
        recognition = local.recognitionTask(with: request) { [weak self] result, error in
            let terminal = result?.isFinal == true || error != nil
            let text = result?.bestTranscription.formattedString
            let candidate = terminal ? result.flatMap { EchoSpeechCandidate($0.bestTranscription) } : nil
            DispatchQueue.main.async {
                guard let self, self.passID == id else { return }
                if terminal {
                    self.passID = nil
                    self.recognition = nil
                    finished(candidate)
                } else if let text {
                    receive(.transcript(text, final: false))
                }
            }
        }
    }

    // Audio render callbacks do not run on the main actor.
    nonisolated private static func installTap(
        _ input: AVAudioInputNode, format: AVAudioFormat, feed: EchoSpeechInput,
        receive: @escaping @MainActor (EchoVoiceEvent) -> Void
    ) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            feed.append(buffer)
            let level = EchoInputMeter.level(buffer)
            DispatchQueue.main.async { receive(.level(level)) }
        }
    }

    func stopAudio() {
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        observations.removeAll()
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
        }
        input?.endAudio()
        restoreSession?()
        restoreSession = nil
    }

    func cancel() {
        passID = nil
        permissionTask?.cancel()
        permissionTask = nil
        stopAudio()
        recognition?.cancel()
        recognition = nil
        input = nil
    }
}
#endif
