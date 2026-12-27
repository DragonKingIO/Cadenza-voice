#if LOCAL_QWEN_METAL
import Foundation
import Accelerate

/// Owns exactly one backend at a time. All inference takes place on the
/// recorder/benchmark queue, never on the UI thread. A failed GPU attempt
/// releases its model before loading the existing local CPU recognizer.
final class QwenLocalTranscriber: LocalTranscriber {
    typealias Stop = () -> Bool
    struct Options {
        let calibrate: Bool
        let selectTokens: Bool
        let terms: () -> [String]
    }
    typealias Decode = ([Float], Options, QwenShortSpeech?, @escaping Stop) -> String?
    private let lock = NSLock()
    private var accelerated: Decode?
    private var cpu: LocalTranscriber?
    private let makeCPU: () -> LocalTranscriber?
    private let options: LocalRecognitionOptions
    private let vadPath: String?
    var vadAvailable: Bool { vadPath != nil }
    var isUsingMetal: Bool { lock.withLock { accelerated != nil } }
    let usesStableLongGain = true

    init(vadPath: String?, options: LocalRecognitionOptions, accelerated: @escaping Decode,
         makeCPU: @escaping () -> LocalTranscriber?) {
        self.vadPath = vadPath
        self.options = options
        self.accelerated = accelerated
        self.makeCPU = makeCPU
    }

    static func make(dir: URL, options: LocalRecognitionOptions) -> QwenLocalTranscriber? {
        guard let shader = Bundle.main.url(forResource: "QwenDecoder", withExtension: "metal"),
              let backend = MetalDecoder(directory: dir, shader: shader, threads: options.threads) else { return nil }
        return QwenLocalTranscriber(vadPath: SherpaOfflineTranscriber.vad(in: dir), options: options,
                                   accelerated: backend.decode) {
            SherpaOfflineTranscriber.qwen3Asr(dir: dir, options: options)
        }
    }

    func speechSegments(_ samples: [Float]) -> [Range<Int>] {
        SherpaOfflineTranscriber.speechSegments(samples, vadPath: vadPath, options: options,
                                               decodeLimitSamples: decodeLimitSamples, isQwen: true)
    }

    func transcribe(_ samples: [Float]) -> String {
        decode(samples, stop: { false }) ?? ""
    }

    func transcribeSegment(_ samples: [Float]) -> String {
        decode(samples, isSegment: true, stop: { false }) ?? ""
    }

    // Compare mean power, not absolute volume. The gate is invariant to microphone
    // gain and never crops quiet syllables. The two 400 ms windows must not overlap.
    static func calibrateShortSpeech(_ samples: [Float]) -> Bool {
        let edge = LocalDecoder.sampleRate * 2 / 5
        // The audio tower processes 104 positions (8 s) per attention window.
        guard samples.count >= 2 * edge, samples.count <= 8 * LocalDecoder.sampleRate else { return false }
        return samples.withUnsafeBufferPointer { pcm in
            guard let start = pcm.baseAddress else { return false }
            func power(_ offset: Int, _ count: Int) -> Float {
                var sum: Float = 0
                vDSP_svesq(start + offset, 1, &sum, vDSP_Length(count))
                return sum / Float(count)
            }
            let mean = power(0, pcm.count)
            guard mean.isFinite, mean > 0 else { return false }
            let lead = power(0, edge)
            // Only moderate room tone benefits. Preserve the standard encoder
            // for clean pauses (>20 dB down), silence, and continuous speech.
            if lead < mean { return lead * 100 >= mean && lead * 16 <= mean }
            let tail = power(pcm.count - edge, edge)
            return tail * 100 >= mean && tail * 10 <= mean
        }
    }

    /// nil means the preview was superseded. Never memoize a cancelled result.
    func decode(_ samples: [Float], isSegment: Bool = false,
                stop: @escaping Stop) -> String? {
        guard !samples.isEmpty, samples.count <= decodeLimitSamples else { return "" }
        return lock.withLock {
            guard !stop() else { return nil }
            if accelerated != nil {
                // The recorder resolves the user's dictation locale before load.
                // This is an eligibility hint only. The model still detects speech language.
                let mandarin = options.language == "zh" && !isSegment
                let flags = Options(calibrate: mandarin && Self.calibrateShortSpeech(samples),
                                    selectTokens: mandarin && samples.count >= LocalDecoder.sampleRate / 2,
                                    terms: options.qwenTerms)
                // Remember even a brief cancellation observed inside the synchronous
                // decoder. It must not look like silence or trigger a CPU reload.
                var cancelled = false
                let rate = LocalDecoder.sampleRate
                let short = mandarin && (rate / 2 ..< 4 * rate).contains(samples.count)
                let evidence = short ? QwenShortSpeech() : nil
                let result = accelerated?(samples, flags, evidence) {
                    if !cancelled { cancelled = stop() }
                    return cancelled
                }
                guard !cancelled, !stop() else { return nil }
                // A fully decoded pause (including a very short tail) can be
                // empty. Only an actual backend failure warrants a CPU retry.
                if let result {
                    guard let evidence else { return result }
                    return evidence.correctedText(result)
                }
                accelerated = nil
                Log.write("local-model qwen-metal unavailable; retrying on CPU")
            }
            if cpu == nil { cpu = makeCPU() }
            guard !stop() else { return nil }
            return cpu?.transcribe(samples) ?? ""
        }
    }
}

private final class MetalDecoder {
    private final class Cancellation {
        let stop: QwenLocalTranscriber.Stop
        let evidence: QwenShortSpeech?
        let terms: () -> [String]
        var selection = QwenTokenSelection.Context()
        init(_ stop: @escaping QwenLocalTranscriber.Stop, _ evidence: QwenShortSpeech?, _ terms: @escaping () -> [String]) {
            self.terms = terms
            self.stop = stop
            self.evidence = evidence
        }
    }
    private let handle: OpaquePointer
    init?(directory: URL, shader: URL, threads: Int) {
        guard let handle = CadenzaQwenCreate(directory.path, shader.path, Int32(threads)) else { return nil }
        self.handle = handle
    }
    deinit { CadenzaQwenDestroy(handle) }

    private static func readChoices(_ choices: UnsafePointer<CadenzaQwenChoice>,
                                    _ count: Int32) -> [QwenShortSpeech.Choice] {
        UnsafeBufferPointer(start: choices, count: Int(count)).map {
            let piece = $0.text.flatMap { String(validatingUTF8: $0) } ?? ""
            return .init(text: piece, gap: $0.gap, earlierLead: $0.earlierLead, contextLead: $0.contextLead)
        }
    }

    private static let observe: CadenzaQwenObserve = { context, choices, count in
        guard let context, let evidence = Unmanaged<Cancellation>.fromOpaque(context).takeUnretainedValue().evidence else { return }
        guard let choices, (1...8).contains(count) else { evidence.append([]); return }
        evidence.append(readChoices(choices, count))
    }

    private static let selectChoice: CadenzaQwenSelect = { context, offset, previous, prefix, choices, count in
        guard let context, let previous, let choices, (offset == 0 ? 5...16 : 2...8).contains(count),
              let last = String(validatingUTF8: previous), !last.contains("\u{fffd}") else { return 0 }
        let state = Unmanaged<Cancellation>.fromOpaque(context).takeUnretainedValue()
        return state.selection.choose(readChoices(choices, count), previous: last, offset: offset,
                                      short: state.evidence != nil,
                                      clearPrefix: state.evidence?.clearPredecessor(last, before: offset) == true,
                                      pausePrefix: prefix.flatMap { String(validatingUTF8: $0) },
                                      terms: state.terms)
    }

    func decode(_ samples: [Float], options: QwenLocalTranscriber.Options, evidence: QwenShortSpeech?,
                stop: @escaping QwenLocalTranscriber.Stop) -> String? {
        let cancellation = Cancellation(stop, evidence, options.terms)
        return withExtendedLifetime(cancellation) {
            samples.withUnsafeBufferPointer { pcm in
                guard let text = CadenzaQwenDecode(handle, pcm.baseAddress, Int32(pcm.count), options.calibrate, { context in
                    guard let context else { return false }
                    return Unmanaged<Cancellation>.fromOpaque(context).takeUnretainedValue().stop()
                }, Unmanaged.passUnretained(cancellation).toOpaque(), evidence == nil ? nil : Self.observe,
                   options.selectTokens ? Self.selectChoice : nil) else { return nil }
                defer { free(text) }
                return String(validatingUTF8: text)
            }
        }
    }
}
#endif
