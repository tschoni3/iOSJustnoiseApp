#if ECHO_ENABLED
import AVFoundation
import Foundation
import Speech

/// One live stream and an optional RAM-only copy for a second local recognizer.
/// The audio tap and Stop run on different queues. No samples survive cancellation.
final class EchoSpeechInput {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest
    private var sample: AVAudioPCMBuffer?
    private var ended = false

    init(request: SFSpeechAudioBufferRecognitionRequest, format: AVAudioFormat, compare: Bool) {
        self.request = request
        guard compare, format.commonFormat == .pcmFormatFloat32, !format.isInterleaved,
              format.channelCount > 0 else { return }
        // Allocate before the audio tap runs. Bound memory on high-rate USB inputs.
        let frames = min(56 * format.sampleRate, 4_000_000 / Double(format.channelCount))
        if frames > 0 {
            sample = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard !ended, buffer.frameLength > 0 else { return }
        request.append(buffer)
        guard let sample else { return }
        guard buffer.format == sample.format,
              buffer.frameLength <= sample.frameCapacity - sample.frameLength,
              let from = buffer.floatChannelData, let into = sample.floatChannelData else {
            // Never compare a truncated take against a complete one.
            self.sample = nil
            return
        }
        let start = Int(sample.frameLength)
        for channel in 0..<Int(sample.format.channelCount) {
            into[channel].advanced(by: start).update(from: from[channel], count: Int(buffer.frameLength))
        }
        sample.frameLength += buffer.frameLength
    }

    func endAudio() {
        lock.lock()
        defer { lock.unlock() }
        guard !ended else { return }
        ended = true
        request.endAudio()
    }

    /// An installed recognizer can still fail to start. Hand the beginning
    /// and the rest of the same take to the other available local model.
    func redirect(to fallback: SFSpeechAudioBufferRecognitionRequest) {
        lock.lock()
        defer { lock.unlock() }
        guard !ended else { return }
        request.endAudio()
        request = fallback
        if let sample, sample.frameLength > 0 { fallback.append(sample) }
        sample = nil
    }

    func takeSample() -> AVAudioPCMBuffer? {
        lock.lock()
        defer { lock.unlock() }
        guard ended else { return nil }
        defer { sample = nil }
        guard let sample, sample.frameLength > 0 else { return nil }
        return sample
    }
}

/// Score the whole utterance, not just one short, highly confident word.
struct EchoSpeechCandidate: Sendable {
    let text: String
    let confidence: Double
    let duration: Double

    init(text: String, confidence: Double, duration: Double) {
        self.text = text
        self.confidence = confidence
        self.duration = duration
    }

    init?(_ transcript: SFTranscription) {
        let text = transcript.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let segments = transcript.segments
        let duration = segments.reduce(0.0) { $0 + $1.duration }
        let confidence = segments.reduce(0.0) { $0 + Double($1.confidence) * $1.duration }
        self.init(text: text, confidence: duration > 0 ? confidence / duration : 0, duration: duration)
    }

    /// Sometimes the final callback contains only a short fragment of the take.
    /// Keep normal corrections, including contractions and formatted numbers.
    static func collapsed(_ text: String, after previous: String) -> Bool {
        guard text.count <= 6, previous.count >= 12,
              !text.contains(where: { $0.isWhitespace || $0.isNumber }),
              previous.split(whereSeparator: \.isWhitespace).count >= 3 else { return false }
        let letters = text.filter(\.isLetter).count
        return letters > 0 && letters <= 4 && previous.count >= 4 * letters
    }

    static func best(_ hint: Self?, _ other: Self?) -> Self? {
        guard let hint else { return other }
        guard let other else { return hint }
        if collapsed(hint.text, after: other.text) { return other }
        if collapsed(other.text, after: hint.text) { return hint }
        let longest = max(hint.duration, other.duration)
        func score(_ candidate: Self) -> Double {
            // Confidence only describes the segments that were recognized.
            // A confident fraction of a sentence cannot speak for the entire take.
            let coverage = min(hint.duration, other.duration) > 0 ? candidate.duration / longest : 1
            return coverage * (0.35 + 0.65 * candidate.confidence)
        }
        // A close tie keeps the user's live preview stable.
        return score(other) > score(hint) + 0.02 ? other : hint
    }
}
#endif
