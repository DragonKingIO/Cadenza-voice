import Foundation
import CryptoKit

// MARK: - 本地识别抽象
// The CPU backend is available with LOCAL_SHERPA. The optional Metal backend also needs its pinned headers.

struct LocalRecognitionOptions: Codable, Equatable {
    var language = "auto"
    var useITN = true
    var vadThreshold: Float = 0.5
    var threads = 2
    // Session-only permission. Cache entries and settings never contain terms.
    var qwenPersonalVocabulary = false
    func qwenTerms() -> [String] {
        guard qwenPersonalVocabulary else { return [] }
        return VocabularyStore.shared.user.prefix(80).map(\.term)
    }
    enum CodingKeys: String, CodingKey { case language, useITN, vadThreshold, threads }
    static let languages = ["auto","zh","en","ja","ko","yue"]
    /// "Automatic" lets SenseVoice guess the language per clip, and short Mandarin clips sometimes come out as Japanese or
    /// Korean (measured: 21% vs 12% character errors on short sentences). When the wanted language is Mandarin, say so.
    /// Mixed Chinese and English is still recognized with "zh".
    func resolved(forLanguages languages: [String]) -> LocalRecognitionOptions {
        guard language == "auto", let first = languages.first?.lowercased() else { return self }
        let mandarin = first == "zh" || ((first.hasPrefix("zh-") || first.hasPrefix("zh_")) && !first.contains("hk") && !first.contains("yue"))
        guard mandarin else { return self }
        var copy = self; copy.language = "zh"; return copy
    }
    var valid: Bool { Self.languages.contains(language) && vadThreshold.isFinite && (0.3...0.8).contains(vadThreshold) && (1...4).contains(threads) }
}

protocol LocalTranscriber: AnyObject {
    var vadAvailable: Bool { get }
    var usesStableLongGain: Bool { get }
    /// 16 kHz 单声道 float。同步且耗时，必须在后台线程调用。
    func transcribe(_ samples: [Float]) -> String
    /// Chunks of a long recording must not be mistaken for standalone short dictation.
    func transcribeSegment(_ samples: [Float]) -> String
    /// 长录音按语音停顿切段（样本区间）；不可用时返回空数组
    func speechSegments(_ samples: [Float]) -> [Range<Int>]
    /// The most audio one call may be given (see the default below).
    var decodeLimitSamples: Int { get }
}

extension LocalTranscriber {
    func transcribeSegment(_ samples: [Float]) -> String { transcribe(samples) }
    var vadAvailable: Bool { false }
    var usesStableLongGain: Bool { false }
    var decodeLimitSamples: Int { LocalDecoder.directLimit }
}

enum LocalTranscriberLoader {
    static var supported: Bool {
        #if LOCAL_SHERPA
        return true
        #else
        return false
        #endif
    }
    static func load(dir: URL, entry: LocalModelEntry) throws -> LocalTranscriber { try load(dir:dir,entry:entry,options:LocalRecognitionOptions()) }
    static func load(dir: URL, entry: LocalModelEntry, options: LocalRecognitionOptions) throws -> LocalTranscriber {
        guard options.valid else { throw LocalModelError.loadFailed }
        #if LOCAL_SHERPA
        let made: LocalTranscriber?
        switch entry.kind {
        case "sensevoice": made = SherpaOfflineTranscriber.senseVoice(dir: dir, options: options)
        case "parakeet-tdt": made = SherpaOfflineTranscriber.nemoTransducer(dir: dir, options: options)
        case "fire-red-ctc": made = SherpaOfflineTranscriber.fireRedCtc(dir: dir, options: options)
        case "paraformer": made = SherpaOfflineTranscriber.paraformer(dir: dir, options: options)
        case "qwen3-asr":
            #if LOCAL_QWEN_METAL
            if entry.id == "qwen3-asr-06b-int8", entry.version == "1.0.0", options.threads > 1,
               let accelerated = QwenLocalTranscriber.make(dir: dir, options: options) {
                return accelerated
            }
            #endif
            made = SherpaOfflineTranscriber.qwen3Asr(dir: dir, options: options)
        default: throw LocalModelError.unsupported
        }
        guard let t = made else { throw LocalModelError.loadFailed }
        return t
        #else
        throw LocalModelError.unsupported
        #endif
    }
}

enum LocalDecoder {
    /// The previous processing is retained only for paired, offline benchmarks.
    enum AudioProcessing { case preserveSpeech, legacyBenchmark }
    static let sampleRate = 16000
    /// 单次直接解码的上限；更长的录音按停顿切段
    static let directLimit = 25 * 16000
    /// Tuning knobs (defaults are the shipped values; the accuracy benchmark overrides them to compare).
    static var segmentPad = sampleRate * 4 / 5   // measured: 0.2 s cut off soft first syllables; gains level off at 0.8 s
    static var vadMinSpeech: Float = 0.25
    static var vadMinSilence: Float = 0.5

    static let vadWindow = 512

    /// Silero sees non-overlapping windows. Speech near a frame boundary can be
    /// missed. A second phase is a gate only: recognition still uses all the PCM.
    static func qwenSpeechGate(_ samples: [Float], threshold: Float,
                               detect: ([Float]) -> [Range<Int>]) -> [Range<Int>] {
        let first = detect(samples)
        guard first.isEmpty, threshold == LocalRecognitionOptions().vadThreshold,
              (sampleRate...directLimit).contains(samples.count) else { return first }
        let shift = vadWindow / 2
        let shifted = Array(samples.dropFirst(shift))
        return detect(shifted).compactMap { span in
            guard span.lowerBound >= 0, span.upperBound <= shifted.count,
                  span.count >= sampleRate / 2 else { return nil }
            return (span.lowerBound + shift)..<(span.upperBound + shift)
        }
    }

    static func samples(fromPCM16 data: Data) -> [Float] {
        let n = data.count / 2
        var out = [Float](repeating: 0, count: n)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<n { out[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768 }
        }
        return out
    }

    /// A single click should not prevent amplification of quiet speech.
    private static func speechLevel(_ samples: [Float], count: Int) -> Float {
        let step = max(1, count / 20000)
        var magnitudes = [Float]()
        magnitudes.reserveCapacity(count / step + 1)
        var i = 0
        while i < count { magnitudes.append(abs(samples[i])); i += step }
        let rank = min(magnitudes.count - 1, Int(Float(magnitudes.count) * 0.995))
        // Only one order statistic is needed. Preserve the exact sampled points,
        // Float rounding and gain decision, including ties at the threshold.
        var lo = 0, hi = magnitudes.count - 1
        for _ in 0..<16 {
            if lo == hi { return magnitudes[lo] }
            let pivot = magnitudes[lo + (hi - lo) / 2]
            var left = lo, right = hi
            while left <= right {
                while left <= right && magnitudes[left] < pivot { left += 1 }
                while left <= right && magnitudes[right] > pivot { right -= 1 }
                if left <= right {
                    magnitudes.swapAt(left, right)
                    left += 1
                    right -= 1
                }
            }
            if rank <= right { hi = right }
            else if rank >= left { lo = left }
            else { return pivot }
        }
        // Bound the work on adversarial input. Only this slice can contain rank.
        return magnitudes[lo...hi].sorted()[rank - lo]
    }

    static func levelled(_ samples: [Float], target: Float = 0.5, maxGain: Float = 30) -> [Float] {
        guard samples.count >= 1600 else { return samples }
        let loud = speechLevel(samples, count: samples.count)
        guard loud > 0.0005, loud < target else { return samples }
        let gain = min(maxGain, target / loud)
        return samples.map { max(-1, min(1, $0 * gain)) }
    }

    /// Ordinary microphone speech retains the original waveform. For a quiet
    /// long recording, keep the first complete window's gain while the level
    /// stays within 1 dB. Otherwise tiny changes in a moving percentile make
    /// every already-decoded sample different. Never introduce new clipping.
    static func recognitionSamples(_ raw: [Float], stableLongGain: Bool = false) -> [Float] {
        guard raw.count >= 1600 else { return raw }
        let loud = speechLevel(raw, count: raw.count)
        guard loud > 0.0005, loud < 0.05 else { return raw }
        var gain = min(10, 0.2 / loud)
        if stableLongGain, raw.count > directLimit {
            let first = speechLevel(raw, count: directLimit)
            let oneDB: Float = 1.1220185
            if first > 0.0005, first < 0.05, max(first, loud) <= min(first, loud) * oneDB {
                let initialGain = min(10, 0.2 / first)
                if initialGain <= gain || !raw.contains(where: { abs($0) * initialGain > 1 }) {
                    gain = initialGain
                }
            }
        }
        return raw.map { max(-1, min(1, $0 * gain)) }
    }

    static func transcribe(_ raw: [Float], with t: LocalTranscriber, processing: AudioProcessing = .preserveSpeech, completedOnly: Bool = false) -> String {
        // Short dictations still use the whole sentence at release. Only long recordings
        // have complete inference chunks that can be computed ahead of time.
        let limit = t.decodeLimitSamples
        if completedOnly, raw.count <= limit { return "" }
        // Reject broken input before any filtering or sorting.
        guard raw.count >= sampleRate / 2, raw.allSatisfy({$0.isFinite}), raw.contains(where:{abs($0)>0.00001}) else { return "" }
        let samples = processing == .legacyBenchmark ? levelled(SpeechEnhancer.enhance(raw)) : recognitionSamples(raw, stableLongGain: t.usesStableLongGain)
        var segments: [Range<Int>]
        if t.vadAvailable {
            segments = t.speechSegments(samples).filter { $0.lowerBound >= 0 && $0.upperBound <= samples.count && !$0.isEmpty }
            guard !segments.isEmpty else { return "" } // VAD-confirmed silence must never become text.
            // For a normal dictation VAD is a speech gate, not a crop. Preserve quiet syllables,
            // pauses and the sentence context instead of recognizing each fragment separately.
            if processing == .preserveSpeech, samples.count <= limit {
                return t.transcribe(samples).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // Retain quiet initial/final consonants while keeping adjacent segments disjoint.
            segments = segments.sorted { $0.lowerBound < $1.lowerBound }
            var padded: [Range<Int>] = []
            for r in segments {
                let lower=max(processing == .legacyBenchmark ? (padded.last?.upperBound ?? 0) : 0,r.lowerBound-segmentPad)
                let upper=min(samples.count,r.upperBound+segmentPad)
                if lower<upper {
                    if processing == .preserveSpeech, let last=padded.last, lower<=last.upperBound {
                        padded[padded.count-1]=last.lowerBound..<max(last.upperBound,upper)
                    } else { padded.append(lower..<upper) }
                }
            }
            segments=padded
        } else if samples.count <= limit { return t.transcribe(samples).trimmingCharacters(in:.whitespacesAndNewlines) }
        else { segments=t.speechSegments(samples).filter{$0.lowerBound>=0 && $0.upperBound<=samples.count && !$0.isEmpty} }
        if segments.isEmpty {segments=[0..<samples.count]}
        var text = ""
        for segment in segments {
            // Bound every inference call, including an unexpectedly long VAD segment.
            for lower in stride(from:segment.lowerBound,to:segment.upperBound,by:limit) {
                let upper=min(segment.upperBound,lower+limit)
                if completedOnly, upper-lower < limit, upper >= samples.count-segmentPad { continue }
                let part=t.transcribeSegment(Array(samples[lower..<upper])).trimmingCharacters(in:.whitespacesAndNewlines)
                guard !part.isEmpty else {continue}
                if let l=text.unicodeScalars.last,let f=part.unicodeScalars.first,l.isASCII,f.isASCII,!l.properties.isWhitespace {text += " "}
                text += part
            }
        }
        return text
    }
}

/// Per-recording, memory-only reuse of exactly identical inference input. It never
/// combines approximate transcripts or replaces the final audio with a preview.
/// Owned by the recorder's serial queue; a different recognizer gets a new memo.
final class LocalMemoizedTranscriber: LocalTranscriber {
    let base: LocalTranscriber
    var vadAvailable: Bool { base.vadAvailable }
    var usesStableLongGain: Bool { base.usesStableLongGain }
    var decodeLimitSamples: Int { base.decodeLimitSamples }
    var shouldDecode: () -> Bool = { true }
    // Only disposable previews yield to a release. A finished segment may
    // already be in flight; keeping its result avoids doing it twice.
    var isRollingPreview = false
    private struct Entry { let text: String; var used: Int }
    private struct Key: Hashable {
        let digest: SHA256.Digest
        let isSegment: Bool
    }
    private var entries: [Key: Entry] = [:]
    private var clock = 0, bytes = 0
    let maxEntries: Int
    let maxTextBytes: Int
    private(set) var hits = 0, decodes = 0

    init(_ base: LocalTranscriber, maxEntries: Int = 128, maxTextBytes: Int = 1_048_576) {
        self.base=base; self.maxEntries=max(1,maxEntries); self.maxTextBytes=max(1,maxTextBytes)
    }
    func speechSegments(_ samples: [Float]) -> [Range<Int>] { base.speechSegments(samples) }
    func transcribe(_ samples: [Float]) -> String { transcribe(samples, isSegment: false) }
    func transcribeSegment(_ samples: [Float]) -> String { transcribe(samples, isSegment: true) }

    private func transcribe(_ samples: [Float], isSegment: Bool) -> String {
        guard shouldDecode(), !samples.isEmpty else { return "" }
        let digest = samples.withUnsafeBufferPointer { buffer in
            SHA256.hash(data: Data(bytes: buffer.baseAddress!, count: buffer.count * MemoryLayout<Float>.stride))
        }
        let key = Key(digest: digest, isSegment: isSegment)
        clock += 1
        if var entry=entries[key] { entry.used=clock; entries[key]=entry; hits += 1; return entry.text }
        let text: String
        #if LOCAL_QWEN_METAL
        if isRollingPreview, let qwen = base as? QwenLocalTranscriber {
            let allowed = shouldDecode
            guard let result = qwen.decode(samples, isSegment: isSegment, stop: { !allowed() }) else { return "" }
            text = result
        } else {
            text = isSegment ? base.transcribeSegment(samples) : base.transcribe(samples)
        }
        #else
        text = isSegment ? base.transcribeSegment(samples) : base.transcribe(samples)
        #endif
        decodes += 1
        // Finishing while this inference runs must still keep its exact result for
        // the final. Cancellation clears the entire memo with the recording.
        guard text.utf8.count <= maxTextBytes else { return text }
        entries[key]=Entry(text:text,used:clock); bytes += text.utf8.count
        while entries.count > maxEntries || bytes > maxTextBytes {
            guard let oldest=entries.min(by:{$0.value.used < $1.value.used}) else { break }
            bytes -= oldest.value.text.utf8.count; entries.removeValue(forKey:oldest.key)
        }
        return text
    }
}

// MARK: - 识别器缓存：加载约 0.5s、常驻约 550MB；空闲一段时间后释放内存

final class LocalTranscriberCache {
    static let shared = LocalTranscriberCache()
    var idleSeconds: TimeInterval = 300
    var loader: (URL, LocalModelEntry, LocalRecognitionOptions) throws -> LocalTranscriber = LocalTranscriberLoader.load
    // Model construction can take seconds. Only readers serialize behind it, never
    // invalidation from a main-thread model change or a preview readiness check.
    private let loadLock = NSLock()
    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var timerID: UInt64 = 0
    private var loaded: (key: String, transcriber: LocalTranscriber)?
    private var timer: DispatchSourceTimer?

    /// Resolve metadata and roll back on the main thread without holding either lock.
    func transcriber(for id: String, center: LocalModelCenter = .shared, options: LocalRecognitionOptions = LocalRecognitionOptions()) throws -> LocalTranscriber {
        for attempt in 0..<2 {
            let current = DispatchQueue.main.syncIfNeeded {
                (center.installedEntry(id), center.modelDir(id), self.lock.withLock { self.generation })
            }
            guard let entry = current.0, let dir = current.1 else { throw LocalModelError.incomplete(id) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let key = dir.path + "|" + String(decoding: try encoder.encode(options), as: UTF8.self)
                + (options.qwenPersonalVocabulary ? "|personal" : "")
            do {
                return try loadLock.withLock {
                    let hit: LocalTranscriber? = lock.withLock {
                        guard generation == current.2, let loaded, loaded.key == key else { return nil }
                        armIdle()
                        return loaded.transcriber
                    }
                    if let hit { return hit }
                    // Release the previous model before constructing another heavyweight one.
                    do {
                        let previous = lock.withLock { generation == current.2 ? detach() : nil }
                        // Keep destruction outside the state lock, but end this
                        // strong reference before the replacement is allocated.
                        withExtendedLifetime(previous) {}
                    }
                    let t = try loader(dir, entry, options)
                    lock.withLock {
                        // An in-flight session may finish with its model, but an unload
                        // during construction must not repopulate the invalidated cache.
                        guard generation == current.2 else { return }
                        loaded = (key, t)
                        armIdle()
                    }
                    return t
                }
            } catch {
                Log.write("local-model load-failed id=\(id) attempt=\(attempt)")
                let rolled = DispatchQueue.main.syncIfNeeded {
                    self.lock.withLock { self.generation == current.2 } && center.modelDir(id) == dir && center.rollback(id)
                }
                if !rolled || attempt == 1 { throw error }
            }
        }
        throw LocalModelError.loadFailed
    }

    func preload(_ id: String, center: LocalModelCenter = .shared, options: LocalRecognitionOptions = LocalRecognitionOptions()) {
        DispatchQueue.global(qos: .userInitiated).async { _ = try? self.transcriber(for: id, center: center, options:options) }
    }

    // Must hold lock. Return the reference so destruction happens after unlocking.
    private func detach() -> LocalTranscriber? {
        timerID &+= 1
        timer?.cancel()
        timer = nil
        let previous = loaded?.transcriber
        loaded = nil
        return previous
    }

    func unload() {
        let previous = lock.withLock { generation &+= 1; return detach() }
        if let previous {
            DispatchQueue.global(qos: .utility).async { withExtendedLifetime(previous) {} }
        }
    }

    var isLoaded: Bool { lock.withLock { loaded != nil } }

    private func armIdle() {
        timer?.cancel()
        timerID &+= 1
        let token = timerID
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + idleSeconds)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let expired = self.lock.withLock { self.timerID == token ? self.detach() : nil }
            if expired != nil { Log.write("local-model idle-unload") }
        }
        timer = t
        t.resume()
    }
}

extension DispatchQueue {
    /// 在主线程同步取值；已在主线程则直接执行（缓存可能被主线程调用）
    func syncIfNeeded<T>(_ body: () -> T) -> T { Thread.isMainThread ? body() : sync(execute: body) }
}

// MARK: - 本地录音会话（作为主引擎）

final class LocalASRRecorder: HoldRecordingSession {
    private let callbackLock = NSLock()
    private var levelCB: ((Float) -> Void)?, partialCB: ((String) -> Void)?, finalCB: ((String?) -> Void)?
    var onLevel: ((Float) -> Void)? { get { callbackLock.lock(); defer { callbackLock.unlock() }; return levelCB } set { callbackLock.lock(); levelCB = newValue; callbackLock.unlock() } }
    var onPartial: ((String) -> Void)? { get { callbackLock.lock(); defer { callbackLock.unlock() }; return partialCB } set { callbackLock.lock(); partialCB = newValue; callbackLock.unlock() } }
    var onFinal: ((String?) -> Void)? { get { callbackLock.lock(); defer { callbackLock.unlock() }; return finalCB } set { callbackLock.lock(); finalCB = newValue; callbackLock.unlock() } }
    private(set) var lastError: String?
    var captureStartedUptime: TimeInterval? { capture.startedUptime }
    var capturedAudioHasSignal: Bool? { capture.hasSignal }
    var microphoneUID = ""
    var fallbackNotice: String?

    let modelID: String
    private let options: LocalRecognitionOptions
    private let capture: CloudPCMCapturing
    private let center: LocalModelCenter
    private let cache: LocalTranscriberCache
    private let queue = DispatchQueue(label: "cadenza.local.asr", qos: .userInitiated)
    private let dataLock = NSLock()
    private var samples: [Float] = []
    private var timer: DispatchSourceTimer?
    private var busy = false, ended = false, began = false
    private var cancellation = false, stopping = false
    private var cancelled:Bool {dataLock.lock();defer{dataLock.unlock()};return cancellation}
    private var recording:Bool {dataLock.lock();defer{dataLock.unlock()};return !cancellation && !stopping}
    private var memo: LocalMemoizedTranscriber?
    private var lastPreviewSamples = 0
    static let previewLimit = 8 * 16000
    private var limitReached=false
    var sampleLimit = 15 * 60 * 16000
    private static let maxSamples = 15 * 60 * 16000

    init(modelID: String, center: LocalModelCenter = .shared, cache: LocalTranscriberCache = .shared, capture: CloudPCMCapturing = CloudPCMCapture(), options: LocalRecognitionOptions = LocalRecognitionOptions()) {
        self.options=options;self.modelID = modelID; self.center = center; self.cache = cache; self.capture = capture
    }

    func begin() -> Bool {
        guard !began,options.valid else { return false }
        guard LocalTranscriberLoader.supported else { lastError = L10n.tr("local.err.unsupportedBuild"); return false }
        guard center.isReady(modelID) else { lastError = L10n.tr("local.err.notInstalled"); return false }
        began = true
        capture.onLevel = { [weak self] v in self?.onLevel?(v) }
        capture.onPCM = { [weak self] data in
            guard let self else { return }
            let s = LocalDecoder.samples(fromPCM16: data)
            self.dataLock.lock()
            guard !self.cancellation,!self.limitReached else {self.dataLock.unlock();return}
            let room=max(0,self.sampleLimit-self.samples.count)
            self.samples.append(contentsOf:s.prefix(room))
            let reached=self.samples.count>=self.sampleLimit
            if reached {self.limitReached=true}
            self.dataLock.unlock()
            if reached {self.queue.async{self.end()}}
        }
        guard capture.start(uid: microphoneUID) else { lastError = capture.lastError ?? L10n.tr("ui.13a46616e16f"); capture.onPCM = nil; capture.onLevel = nil; return false }
        cache.preload(modelID, center: center, options:options)   // 与录音并行加载，松开时通常已就绪
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1.0)
        t.setEventHandler { [weak self] in
            guard let self, self.recording else { return }
            self.partialTick()
            // Schedule after the work completes: slow models cannot queue previews
            // in front of the user's request to finish.
            if self.recording { self.timer?.schedule(deadline: .now() + 1.5) }
        }
        timer = t; t.resume()
        return true
    }

    private func snapshot(tail: Int? = nil) -> [Float] {
        dataLock.lock(); defer { dataLock.unlock() }
        guard let tail, samples.count > tail else { return samples }
        return Array(samples.suffix(tail))
    }

    private func partialTick() {
        guard !busy, !ended, recording, capture.hasSignal, cache.isLoaded, let t = try? cache.transcriber(for: modelID, center: center, options:options) else { return }
        busy = true; defer { busy = false }
        let pcm=snapshot()
        guard pcm.count != lastPreviewSamples else { return }
        lastPreviewSamples=pcm.count
        let reused=memoized(t)
        reused.shouldDecode = { [weak self] in self?.recording == true }
        if pcm.count > reused.decodeLimitSamples {
            _ = LocalDecoder.transcribe(pcm, with: reused, completedOnly: true)
        }
        guard recording, onPartial != nil else { return }
        reused.isRollingPreview = true
        reused.shouldDecode = { [weak self] in self?.recording == true && self?.onPartial != nil }
        defer { reused.isRollingPreview = false }
        let text = LocalDecoder.transcribe(Array(pcm.suffix(Self.previewLimit)), with: reused)
        guard !text.isEmpty, !ended, recording else { return }
        onPartial?(text)
    }

    private func memoized(_ t: LocalTranscriber) -> LocalMemoizedTranscriber {
        if let memo, memo.base === t { return memo }
        let made=LocalMemoizedTranscriber(t); memo=made; return made
    }

    func end() {
        // Mark before waiting for an in-flight preview. Queued/late previews must
        // neither start more inference nor publish after release.
        dataLock.lock()
        guard !stopping, !cancellation else { dataLock.unlock(); return }
        stopping=true; dataLock.unlock()
        capture.stop()
        queue.async { [self] in
            guard !cancelled, !ended else { return }
            ended = true; timer?.cancel(); timer = nil
            let pcm = snapshot()
            let hasSignal = capture.hasSignal
            var text = ""
            do {
                let reused=memoized(try cache.transcriber(for:modelID,center:center,options:options))
                reused.shouldDecode = { [weak self] in self?.cancelled == false }
                text=LocalDecoder.transcribe(pcm,with:reused)
            }
            catch { lastError = L10n.tr("local.err.load") }
            capture.onPCM = nil; capture.onLevel = nil
            dataLock.lock();samples.removeAll();dataLock.unlock()
            memo=nil
            guard !cancelled else{return}
            let cb = onFinal; onFinal = nil; onPartial = nil
            cb?(text.isEmpty || !hasSignal ? nil : text)
        }
    }

    func abort() {
        dataLock.lock();cancellation=true;stopping=true;samples.removeAll();dataLock.unlock()
        capture.stop(); capture.onPCM = nil; capture.onLevel = nil
        queue.async { [weak self] in self?.timer?.cancel();self?.timer=nil;self?.memo=nil }
        onFinal = nil; onPartial = nil; onLevel = nil
    }
}

// MARK: - sherpa-onnx（离线识别器：SenseVoice、NeMo Parakeet 等共用同一套 VAD 与解码流程）

#if LOCAL_SHERPA
final class SherpaOfflineTranscriber: LocalTranscriber {
    private let recognizer: OpaquePointer
    private let vadPath: String?
    private let options:LocalRecognitionOptions
    var vadAvailable:Bool {vadPath != nil}
    let decodeLimitSamples = LocalDecoder.directLimit
    private let lock = NSLock()

    var usesStableLongGain: Bool { isQwen }
    private let isQwen: Bool
    private init(recognizer: OpaquePointer, vadPath: String?, options: LocalRecognitionOptions, isQwen: Bool = false) {
        self.recognizer = recognizer
        self.vadPath = vadPath
        self.options = options
        self.isQwen = isQwen
    }
    deinit { SherpaOnnxDestroyOfflineRecognizer(recognizer) }

    static func vad(in dir: URL) -> String? {
        let p = dir.appendingPathComponent("silero_vad.onnx").path
        return FileManager.default.fileExists(atPath: p) ? p : nil
    }

    /// SenseVoice：中/英/日/韩/粤，自动判断语种，带标点与数字规整
    static func senseVoice(dir: URL, options:LocalRecognitionOptions) -> SherpaOfflineTranscriber? {
        let values: [String] = [dir.appendingPathComponent("model.int8.onnx").path, dir.appendingPathComponent("tokens.txt").path, options.language, "cpu", "greedy_search"]
        let c = values.map { strdup($0)! }
        defer { c.forEach { free($0) } }
        var cfg = SherpaOnnxOfflineRecognizerConfig()
        cfg.feat_config.sample_rate = 16000; cfg.feat_config.feature_dim = 80
        cfg.model_config.sense_voice.model = UnsafePointer(c[0]); cfg.model_config.sense_voice.language = UnsafePointer(c[2]); cfg.model_config.sense_voice.use_itn = options.useITN ? 1:0
        cfg.model_config.tokens = UnsafePointer(c[1]); cfg.model_config.num_threads = Int32(options.threads); cfg.model_config.provider = UnsafePointer(c[3])
        cfg.decoding_method = UnsafePointer(c[4])
        guard let r = SherpaOnnxCreateOfflineRecognizer(&cfg) else { return nil }
        return SherpaOfflineTranscriber(recognizer: r, vadPath: vad(in: dir), options:options)
    }

    /// NVIDIA NeMo Parakeet TDT（transducer）：25 种欧洲语言，自动判断语种
    /// FireRedASR2 (CTC, int8): Mandarin and English. Language, ITN and similar SenseVoice options do not apply.
    static func fireRedCtc(dir: URL, options:LocalRecognitionOptions) -> SherpaOfflineTranscriber? {
        let values: [String] = [dir.appendingPathComponent("model.int8.onnx").path, dir.appendingPathComponent("tokens.txt").path, "cpu", "greedy_search"]
        let c = values.map { strdup($0)! }
        defer { c.forEach { free($0) } }
        var cfg = SherpaOnnxOfflineRecognizerConfig()
        cfg.feat_config.sample_rate = 16000; cfg.feat_config.feature_dim = 80
        cfg.model_config.fire_red_asr_ctc.model = UnsafePointer(c[0])
        cfg.model_config.tokens = UnsafePointer(c[1])
        cfg.model_config.num_threads = Int32(options.threads); cfg.model_config.provider = UnsafePointer(c[2])
        cfg.decoding_method = UnsafePointer(c[3])
        guard let r = SherpaOnnxCreateOfflineRecognizer(&cfg) else { return nil }
        return SherpaOfflineTranscriber(recognizer: r, vadPath: vad(in: dir), options:options)
    }

    /// Paraformer (int8, non-autoregressive): Mandarin with English words. The language and ITN options do not apply.
    static func paraformer(dir: URL, options:LocalRecognitionOptions) -> SherpaOfflineTranscriber? {
        let values: [String] = [dir.appendingPathComponent("model.int8.onnx").path, dir.appendingPathComponent("tokens.txt").path, "cpu", "greedy_search"]
        let c = values.map { strdup($0)! }
        defer { c.forEach { free($0) } }
        var cfg = SherpaOnnxOfflineRecognizerConfig()
        cfg.feat_config.sample_rate = 16000; cfg.feat_config.feature_dim = 80
        cfg.model_config.paraformer.model = UnsafePointer(c[0])
        cfg.model_config.tokens = UnsafePointer(c[1])
        cfg.model_config.num_threads = Int32(options.threads); cfg.model_config.provider = UnsafePointer(c[2])
        cfg.decoding_method = UnsafePointer(c[3])
        guard let r = SherpaOnnxCreateOfflineRecognizer(&cfg) else { return nil }
        return SherpaOfflineTranscriber(recognizer: r, vadPath: vad(in: dir), options:options)
    }

    /// Qwen3-ASR 0.6B (int8): a speech-to-text language model for 27+ languages and many Chinese dialects. It detects the
    /// language itself, so the language option does not apply. Decoding is near-greedy (tiny temperature, fixed seed).
    static func qwen3Asr(dir: URL, options:LocalRecognitionOptions) -> SherpaOfflineTranscriber? {
        let values: [String] = [dir.appendingPathComponent("conv_frontend.onnx").path, dir.appendingPathComponent("encoder.int8.onnx").path,
                                dir.appendingPathComponent("decoder.int8.onnx").path, dir.appendingPathComponent("tokenizer").path, "cpu", "greedy_search"]
        let c = values.map { strdup($0)! }
        defer { c.forEach { free($0) } }
        var cfg = SherpaOnnxOfflineRecognizerConfig()
        cfg.feat_config.sample_rate = 16000; cfg.feat_config.feature_dim = 80
        cfg.model_config.qwen3_asr.conv_frontend = UnsafePointer(c[0]); cfg.model_config.qwen3_asr.encoder = UnsafePointer(c[1])
        cfg.model_config.qwen3_asr.decoder = UnsafePointer(c[2]); cfg.model_config.qwen3_asr.tokenizer = UnsafePointer(c[3])
        cfg.model_config.qwen3_asr.max_total_len = 1024; cfg.model_config.qwen3_asr.max_new_tokens = 512
        cfg.model_config.qwen3_asr.temperature = 1e-6; cfg.model_config.qwen3_asr.top_p = 0.8; cfg.model_config.qwen3_asr.seed = 42
        cfg.model_config.num_threads = Int32(options.threads); cfg.model_config.provider = UnsafePointer(c[4])
        cfg.decoding_method = UnsafePointer(c[5])
        guard let r = SherpaOnnxCreateOfflineRecognizer(&cfg) else { return nil }
        return SherpaOfflineTranscriber(recognizer: r, vadPath: vad(in: dir), options: options, isQwen: true)
    }

    static func nemoTransducer(dir: URL, options:LocalRecognitionOptions) -> SherpaOfflineTranscriber? {
        let values: [String] = [dir.appendingPathComponent("encoder.int8.onnx").path, dir.appendingPathComponent("decoder.int8.onnx").path,
                                dir.appendingPathComponent("joiner.int8.onnx").path, dir.appendingPathComponent("tokens.txt").path,
                                "nemo_transducer", "cpu", "greedy_search"]
        let c = values.map { strdup($0)! }
        defer { c.forEach { free($0) } }
        var cfg = SherpaOnnxOfflineRecognizerConfig()
        cfg.feat_config.sample_rate = 16000; cfg.feat_config.feature_dim = 80
        cfg.model_config.transducer.encoder = UnsafePointer(c[0]); cfg.model_config.transducer.decoder = UnsafePointer(c[1]); cfg.model_config.transducer.joiner = UnsafePointer(c[2])
        cfg.model_config.tokens = UnsafePointer(c[3]); cfg.model_config.model_type = UnsafePointer(c[4])
        cfg.model_config.num_threads = Int32(options.threads); cfg.model_config.provider = UnsafePointer(c[5])
        cfg.decoding_method = UnsafePointer(c[6])
        guard let r = SherpaOnnxCreateOfflineRecognizer(&cfg) else { return nil }
        return SherpaOfflineTranscriber(recognizer: r, vadPath: vad(in: dir), options:options)
    }

    func transcribe(_ samples: [Float]) -> String {
        lock.lock(); defer { lock.unlock() }
        guard !samples.isEmpty, let stream = SherpaOnnxCreateOfflineStream(recognizer) else { return "" }
        defer { SherpaOnnxDestroyOfflineStream(stream) }
        samples.withUnsafeBufferPointer { SherpaOnnxAcceptWaveformOffline(stream, 16000, $0.baseAddress, Int32(samples.count)) }
        SherpaOnnxDecodeOfflineStream(recognizer, stream)
        guard let r = SherpaOnnxGetOfflineStreamResult(stream) else { return "" }
        defer { SherpaOnnxDestroyOfflineRecognizerResult(r) }
        return r.pointee.text.map { String(cString: $0) } ?? ""
    }

    func speechSegments(_ samples: [Float]) -> [Range<Int>] {
        Self.speechSegments(samples, vadPath: vadPath, options: options, decodeLimitSamples: decodeLimitSamples, isQwen: isQwen)
    }

    // Each call creates and destroys its own VAD instance. No recognizer or
    // mutable decoder buffers are shared with another session.
    static func speechSegments(_ samples: [Float], vadPath: String?, options: LocalRecognitionOptions,
                               decodeLimitSamples: Int, isQwen: Bool) -> [Range<Int>] {
        guard let vadPath else { return [] }
        func detect(_ pcm: [Float]) -> [Range<Int>] {
            detectSpeech(pcm, vadPath: vadPath, options: options, decodeLimitSamples: decodeLimitSamples)
        }
        if isQwen { return LocalDecoder.qwenSpeechGate(samples, threshold: options.vadThreshold, detect: detect) }
        return detect(samples)
    }

    private static func detectSpeech(_ samples: [Float], vadPath: String, options: LocalRecognitionOptions,
                                     decodeLimitSamples: Int) -> [Range<Int>] {
        var cfg = SherpaOnnxVadModelConfig()
        let path = strdup(vadPath)!, provider = strdup("cpu")!
        defer { free(path); free(provider) }
        cfg.silero_vad.model = UnsafePointer(path); cfg.silero_vad.threshold = options.vadThreshold
        cfg.silero_vad.min_silence_duration = LocalDecoder.vadMinSilence; cfg.silero_vad.min_speech_duration = LocalDecoder.vadMinSpeech
        cfg.silero_vad.window_size = Int32(LocalDecoder.vadWindow); cfg.silero_vad.max_speech_duration = min(20, Float(decodeLimitSamples) / 16000 - 2 * Float(LocalDecoder.segmentPad) / 16000)
        cfg.sample_rate = 16000; cfg.num_threads = 1; cfg.provider = UnsafePointer(provider)
        guard let vad = SherpaOnnxCreateVoiceActivityDetector(&cfg, 60) else { return [] }
        defer { SherpaOnnxDestroyVoiceActivityDetector(vad) }
        var ranges: [Range<Int>] = []
        func drain() {
            while SherpaOnnxVoiceActivityDetectorEmpty(vad) == 0 {
                if let seg = SherpaOnnxVoiceActivityDetectorFront(vad) {
                    let start = Int(seg.pointee.start), n = Int(seg.pointee.n)
                    if n > 0 { ranges.append(start..<min(samples.count, start + n)) }
                    SherpaOnnxDestroySpeechSegment(seg)
                }
                SherpaOnnxVoiceActivityDetectorPop(vad)
            }
        }
        samples.withUnsafeBufferPointer { buf in
            var i = 0
            while i < buf.count { let n = min(LocalDecoder.vadWindow, buf.count - i); SherpaOnnxVoiceActivityDetectorAcceptWaveform(vad, buf.baseAddress! + i, Int32(n)); i += n; drain() }
        }
        SherpaOnnxVoiceActivityDetectorFlush(vad); drain()
        return ranges
    }
}
#endif
