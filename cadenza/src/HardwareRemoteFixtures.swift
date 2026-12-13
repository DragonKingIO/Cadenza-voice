import AppKit

/// Fixed byte strings and in-memory settings only: no Bluetooth, no input devices, no files.
enum HardwareRemoteFixtures {
    static func run(_ check: (String, Bool) -> Void) {
        func c(_ name: String, _ ok: Bool) { check("Hardware remote " + name, ok) }

        // IMA ADPCM, high nibble first: 0x70 is nibble 7 (+11, step index 0 -> 8) and then nibble 0 (+2 at step 16).
        var decoder = RemoteIMAADPCMDecoder()
        c("adpcm: a byte decodes to two little-endian samples, high nibble first",
          decoder.decode(adpcmData: Data([0x70])) == Data([0x0B, 0x00, 0x0D, 0x00]) && decoder.predictor == 13 && decoder.stepIndex == 7)
        var negative = RemoteIMAADPCMDecoder()
        c("adpcm: the sign bit subtracts", negative.decodeNibble(0x0F) == -11)
        var clamped = RemoteIMAADPCMDecoder()
        clamped.reset(initialPredictor: 70_000, initialIndex: 500)
        c("adpcm: predictor and step index stay in range", clamped.predictor == 32767 && clamped.stepIndex == 88
          && clamped.decodeNibble(0x07) == 32767 && clamped.stepIndex == 88)
        var gain = RemoteIMAADPCMDecoder()
        gain.reset(initialPredictor: 20_000)
        c("adpcm: gain is applied and clipped", gain.decodeNibble(0x00, gain: 4) == 32767)
        var length = RemoteIMAADPCMDecoder()
        c("adpcm: 16 kHz output is four bytes per input byte", length.decode(adpcmData: Data(repeating: 0x11, count: 20)).count == 80)

        // Key actions: only the voice key may hold a voice action.
        var config = HardwareRemoteConfig()
        c("config: defaults hold to talk on the voice key", config.action(for: .voice) == .holdToTalk && config.action(for: .ok) == .confirmReturn)
        config.setAction(.toggleVoice, for: .voice)
        c("config: the voice key can switch to press-to-talk", config.action(for: .voice) == .toggleVoice)
        config.setAction(.copyShortcut, for: .voice)
        c("config: the voice key never takes a non-voice action", config.action(for: .voice) == .holdToTalk)
        config.setAction(.holdToTalk, for: .menu)
        c("config: another key never takes a voice action", config.action(for: .menu) == .copyLastResult)
        config.setAction(.disabled, for: .power)
        config.keyMappings[HardwareRemoteKey.tv.rawValue] = "not-an-action"
        c("config: an unknown stored action falls back to the key's default", config.action(for: .tv) == .startDirectOCR && config.action(for: .power) == .disabled)
        c("config: every key has a default action", HardwareRemoteKey.allCases.allSatisfy { HardwareRemoteConfig.defaultVoiceAssistantMappings[$0.rawValue] != nil })

        // 66 actions in groups, three presets, repeat behaviour and the level bar.
        c("actions: every action belongs to a group with a title", HardwareRemoteAction.allCases.allSatisfy { !$0.group.title.isEmpty && !$0.displayName.isEmpty })
        c("actions: the voice actions are the only ones in the voice group", HardwareRemoteAction.allCases.filter { $0.group == .voice } .allSatisfy { $0.isVoiceAction } && HardwareRemoteAction.voiceKeyOptions.contains(.holdToTranslate))
        for preset in HardwareRemotePreset.allCases {
            let m = HardwareRemoteConfig.mappings(for: preset)
            c("preset \(preset.rawValue): maps every key to a real action and only the voice key to a voice action",
              HardwareRemoteKey.allCases.allSatisfy { key in
                  guard let raw = m[key.rawValue], let act = HardwareRemoteAction(rawValue: raw) else { return false }
                  return act.isVoiceAction == key.isDedicatedVoiceKey
              } && !preset.title.isEmpty)
        }
        var applied = HardwareRemoteConfig(); applied.keyMappings = HardwareRemoteConfig.mappings(for: .editing)
        c("preset editing: arrows select text", applied.action(for: .up) == .selectUp && applied.action(for: .menu) == .cutShortcut)
        var pairing = KeyReleasePairing()
        let passedDown = pairing.decide(code: 96, isDown: true, repeated: false, swallow: false)
        let passedUp = pairing.decide(code: 96, isDown: false, repeated: false, swallow: true)
        c("key gate: a release is passed when its press was passed, so no key stays held", passedDown == false && passedUp == false && pairing.passed.isEmpty)
        let swallowedDown = pairing.decide(code: 96, isDown: true, repeated: false, swallow: true)
        let swallowedUp = pairing.decide(code: 96, isDown: false, repeated: false, swallow: true)
        c("key gate: a remote press and its release are both swallowed", swallowedDown && swallowedUp)
        _ = pairing.decide(code: 123, isDown: true, repeated: false, swallow: false)
        c("key gate: swallowed repeats keep the passed press paired", pairing.decide(code: 123, isDown: true, repeated: true, swallow: true) && !pairing.decide(code: 123, isDown: false, repeated: false, swallow: true))
        systemDefined(c)
        let normalizer = RemoteLevelNormalizer()
        c("level bar: a quiet voice still moves the bar and the peak is 1", normalizer.normalized(0.005) == 0.25 && normalizer.normalized(0.02) == 1 && normalizer.normalized(0) == 0)
        let clickNorm = RemoteLevelNormalizer()
        _ = clickNorm.normalized(0.57); _ = clickNorm.normalized(0.4)
        var speech: [Float] = []
        for _ in 0..<10 { speech.append(clickNorm.normalized(0.01)) }
        c("level bar: a start click does not flatten the speech after it", speech.last! > 0.08 && speech.contains { $0 > 0.08 })
        let loudNorm = RemoteLevelNormalizer()
        var loud: [Float] = []
        for _ in 0..<40 { loud.append(loudNorm.normalized(0.3)) }
        c("level bar: sustained loud speech raises the reference so the bar is not pinned", loud.last! == 1)
        let decoded = (try? JSONDecoder().decode(HardwareRemoteConfig.self, from: JSONEncoder().encode(config)))
        c("config: survives encoding", decoded == config)
    }

    /// The gate's handling of system-defined events. The events are built in memory and never posted.
    private static func systemDefined(_ c: (String, Bool) -> Void) {
        guard let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                             context: nil, subtype: 1, data1: 0, data2: 7)?.cgEvent else {
            c("key gate: a system-defined event can be built", false)
            return
        }
        let gate = RemoteKeyGate() // no tap is started: only the decision is exercised
        var reads = 0
        let read: (CGEvent) -> SystemDefinedEvent.Facts? = { _ in reads += 1; return SystemDefinedEvent.Facts(subtype: 1, data2: 7) }
        gate.setRemotePresent(true)
        c("key gate: an ordinary system event is not even read", !gate.swallowsSystemDefined(event, read: read) && reads == 0)
        gate.notePower(isDown: true)
        c("key gate: while the power key is held the event is read and swallowed", gate.swallowsSystemDefined(event, read: read) && reads == 1)
        c("key gate: an event that cannot be read passes", !gate.swallowsSystemDefined(event, read: { _ in nil }))
        c("system event: the main thread reads it directly", SystemDefinedEvent.read(event) == SystemDefinedEvent.Facts(subtype: 1, data2: 7))

        func pump(until signal: DispatchSemaphore) -> Bool {
            let deadline = DispatchTime.now() + 15
            while DispatchTime.now() < deadline {
                if signal.wait(timeout: .now()) == .success { return true }
                _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
            }
            return false
        }
        func drainMainQueue() -> Bool {
            let marker = DispatchSemaphore(value: 0)
            DispatchQueue.main.async { marker.signal() }
            return pump(until: marker)
        }

        // Finish previously queued work before starting the worker's test-only timeout.
        guard drainMainQueue() else {
            c("system event: main queue reached the preflight marker within 15 seconds", false)
            return
        }
        let handoff = ReadProbe(event: event, timeout: 10)
        let arrived = pump(until: handoff.finished)
        c("system event: background reader finished within 15 seconds", arrived)
        guard arrived else { return }
        let result = handoff.snapshot
        c("system event: background read converted once on the main thread", result.calls == 1 && result.onMain)
        c("system event: background read returned subtype 1 and data2 7", result.facts == SystemDefinedEvent.Facts(subtype: 1, data2: 7))

        // Block the main thread until the reader gives up, then drain its queued conversion.
        let busy = ReadProbe(event: event, timeout: 0.05)
        let returned = busy.finished.wait(timeout: .now() + 5) == .success
        c("system event: reader finished while the main thread was blocked", returned)
        guard returned else { return }
        c("system event: a busy main thread lets the event through", busy.snapshot.facts == nil)
        let drained = drainMainQueue()
        c("system event: main queue reached the post-timeout marker within 15 seconds", drained)
        c("system event: abandoned conversion never ran", drained && busy.snapshot.calls == 0)
    }

    private final class ReadProbe: @unchecked Sendable {
        struct Result {
            var calls = 0
            var onMain = false
            var facts: SystemDefinedEvent.Facts?
        }

        let finished = DispatchSemaphore(value: 0)
        private let event: CGEvent
        private let lock = NSLock()
        private var result = Result()
        var snapshot: Result { lock.withLock { result } }

        init(event: CGEvent, timeout: TimeInterval) {
            self.event = event
            Thread { [self] in
                let facts = SystemDefinedEvent.read(self.event, timeout: timeout) { input in
                    self.lock.withLock {
                        self.result.calls += 1
                        self.result.onMain = Thread.isMainThread
                    }
                    return SystemDefinedEvent.convert(input)
                }
                self.lock.withLock { self.result.facts = facts }
                self.finished.signal()
            }.start()
        }
    }
}
