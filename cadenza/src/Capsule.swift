import AppKit
import QuartzCore
import AVFoundation
import Speech
import Security

// MARK: - 设计令牌（随言 Suiyan 设计令牌）

enum DesignTokens {
    static let jade = NSColor(srgbRed: 0x18 / 255.0, green: 0x5C / 255.0, blue: 0x53 / 255.0, alpha: 1)          // 玉绿
    static let ink = NSColor(srgbRed: 0x20 / 255.0, green: 0x27 / 255.0, blue: 0x24 / 255.0, alpha: 1)           // 墨黑
    static let warmWhite = NSColor(srgbRed: 0xF5 / 255.0, green: 0xF1 / 255.0, blue: 0xE8 / 255.0, alpha: 1)     // 暖白
    static let deepJade = NSColor(srgbRed: 0x17 / 255.0, green: 0x2A / 255.0, blue: 0x25 / 255.0, alpha: 1)      // 深墨绿（胶囊底）
    static let capsuleText = NSColor(srgbRed: 0xF5 / 255.0, green: 0xF7 / 255.0, blue: 0xF6 / 255.0, alpha: 1)
    static let waveform = NSColor(srgbRed: 0x8B / 255.0, green: 0xE0 / 255.0, blue: 0xC1 / 255.0, alpha: 1)      // 浅绿波形
    static let cinnabar = NSColor(srgbRed: 0xD4 / 255.0, green: 0x5B / 255.0, blue: 0x50 / 255.0, alpha: 1)      // 朱红录音点
    static let amber = NSColor(srgbRed: 0xD8 / 255.0, green: 0xA2 / 255.0, blue: 0x4A / 255.0, alpha: 1)         // 琥珀警告
    static let capsuleSize = NSSize(width: 320, height: 56)
    static let accent=adaptive((161,215,186),jade)
    static var hudBackground: NSColor {
        AppearanceController.highContrast ? adaptive((35, 35, 37), .white) : PlushTheme.shared.skin.hud
    }
    static let hudOutline = NSColor(name: nil) { appearance in
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let ink: NSColor = dark ? .white : .black
        return ink.withAlphaComponent(AppearanceController.highContrast ? 0.72 : 0.17)
    }
    static var hudGlassTint: NSColor {
        let skin = PlushTheme.shared.skin
        return adaptive((CGFloat(skin.palette.dusk >> 16), CGFloat(skin.palette.dusk >> 8 & 255),
                         CGFloat(skin.palette.dusk & 255)), PlushSkin.rgb(skin.palette.paper).withAlphaComponent(0.46))
    }
    static let outline=NSColor(name:nil){appearance in
        let dark=appearance.bestMatch(from:[.aqua,.darkAqua]) == .darkAqua
        if AppearanceController.highContrast {return dark ? NSColor(srgbRed:0.55,green:0.60,blue:0.56,alpha:1):NSColor(srgbRed:0.40,green:0.44,blue:0.41,alpha:1)}
        return dark ? NSColor(srgbRed:57/255,green:66/255,blue:61/255,alpha:1):NSColor(srgbRed:0.86,green:0.85,blue:0.81,alpha:1)
    }
    // 兼容别名（设置窗口使用）
    static let primary = jade
    static let warning = amber
    static func adaptive(_ dark:(CGFloat,CGFloat,CGFloat),_ light:NSColor)->NSColor {
        NSColor(name:nil){appearance in
            return appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? NSColor(srgbRed:dark.0/255,green:dark.1/255,blue:dark.2/255,alpha:1):light
        }
    }
    static let sidebarBackground=adaptive((20,24,23),NSColor(srgbRed:0.95,green:0.94,blue:0.92,alpha:1))
    static let groupBackground=adaptive((33,38,35),NSColor(srgbRed:1,green:0.996,blue:0.986,alpha:1))
    static let settingsBackground = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed:27/255,green:31/255,blue:29/255,alpha:1)
            : NSColor(srgbRed: 250/255, green: 248/255, blue: 243/255, alpha: 1)
    }
}

// MARK: - 钥匙串存储（凭据不入配置文件/日志）

enum KeychainStore {
    /// Saved credentials live under this Keychain service. Items saved before the rename are moved by `LegacyMigration`.
    static let service = "Cadenza"
    private(set) static var lastStatus: OSStatus = errSecSuccess

    /// Self-tests, previews and a process with its own `--data-dir` never touch the real Keychain: a read of an item made by
    /// another build can stop on a system prompt that nobody sees, and a write would change the credentials of the installed
    /// app. They get a private in-memory store, which is empty at each launch.
    static func keepsInMemory(isolated: Bool, customFolder: URL?) -> Bool { isolated || customFolder != nil }
    static let inMemory = keepsInMemory(isolated: TCC.isolated, customFolder: DataDirectory.customURL)
    private static let memoryLock = NSLock()
    private static var memory: [String: String] = [:]

    /// The name macOS shows when it asks to open a saved credential. If the text cannot be found (a build or a process without
    /// the language files), the raw lookup key would end up in the item and in the system prompt; use a plain name instead.
    static var itemLabel: String {
        let text = L10n.format("ui.5b50196b3cb3", String(describing: Brand.name))
        return isRawKey(text) ? String(describing: Brand.name) + " · Credentials" : text
    }
    /// A lookup key shown as if it were text ("ui.5b50196b3cb3").
    static func isRawKey(_ s: String) -> Bool { s.range(of: "^ui\\.[0-9a-f]{6,16}$", options: .regularExpression) != nil }

    @discardableResult
    static func set(_ value: String, for key: String) -> Bool {
        defer { forgetPresence(key) }
        if inMemory { memoryLock.lock(); memory[key] = value; memoryLock.unlock(); lastStatus = errSecSuccess; return true }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        let update = SecItemUpdate(query as CFDictionary,
                                  [kSecValueData as String: Data(value.utf8), kSecAttrLabel as String: KeychainStore.itemLabel] as CFDictionary)
        lastStatus = update
        if update == errSecSuccess { return true }
        guard update == errSecItemNotFound else { return false }
        var attrs = query
        attrs[kSecAttrLabel as String] = KeychainStore.itemLabel
        attrs[kSecValueData as String] = Data(value.utf8)
        lastStatus = SecItemAdd(attrs as CFDictionary, nil)
        return lastStatus == errSecSuccess
    }

    static func get(_ key: String) -> String? {
        read(key)
    }

    /// Removes one stored item. A missing item counts as removed.
    @discardableResult
    static func delete(_ key: String) -> Bool {
        defer { forgetPresence(key) }
        if inMemory { memoryLock.lock(); memory[key] = nil; memoryLock.unlock(); lastStatus = errSecSuccess; return true }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
        ]
        lastStatus = SecItemDelete(query as CFDictionary)
        return lastStatus == errSecSuccess || lastStatus == errSecItemNotFound
    }

    /// Whether a non-empty secret is saved under `key`, remembered for a few seconds: settings pages ask this for every
    /// service they list, and each real lookup is a round trip to the Keychain. Only the yes or no is kept, never the secret.
    /// Saving or deleting here forgets the answer at once.
    static let presenceLifetime: TimeInterval = 10
    private static let presenceLock = NSLock()
    private static var presence: [String: (at: TimeInterval, saved: Bool)] = [:]
    /// Counts the times answers were dropped; one read across such a moment may be from before the change and is not kept.
    private static var presenceGeneration = 0

    /// `afterRead` lets a self-check change the item between the lookup and the remembering of its answer.
    static func present(_ key: String, afterRead: () -> Void = {}) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        presenceLock.lock(); let known = presence[key], generation = presenceGeneration; presenceLock.unlock()
        if let known, now - known.at < presenceLifetime { return known.saved }
        let value = read(key)
        afterRead()
        let saved = !(value ?? "").isEmpty
        // A locked or refused Keychain is not an answer; ask again next time.
        if inMemory || value != nil || lastStatus == errSecItemNotFound {
            presenceLock.lock(); if generation == presenceGeneration { presence[key] = (now, saved) }; presenceLock.unlock()
        }
        return saved
    }
    private static func forgetPresence(_ key: String) { presenceLock.lock(); presenceGeneration += 1; presence[key] = nil; presenceLock.unlock() }
    /// For changes made around `set` and `delete` (the move of old credentials at launch).
    static func forgetAllPresence() { presenceLock.lock(); presenceGeneration += 1; presence = [:]; presenceLock.unlock() }

    private static func read(_ key: String) -> String? {
        if inMemory { memoryLock.lock(); defer { memoryLock.unlock() }; return memory[key] }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
        ]
        var out: AnyObject?
        lastStatus = SecItemCopyMatching(query as CFDictionary, &out)
        guard lastStatus == errSecSuccess, let d = out as? Data else { return nil }
        migrateLegacyLabel(for: key)
        return String(data: d, encoding: .utf8)
    }

    /// Attribute-only migration. Never change secrets, ACLs or prompt for authentication.
    @discardableResult
    static func migrateLegacyLabels() -> (renamed: Int, pending: Int) {
        if inMemory { return (0, 0) }
        var renamed=0, pending=0
        for engine in ASREngine.allCases {
            for field in engine.credentialFields {
                let result=migrateLegacyLabel(for: engine.rawValue + "." + field.0)
                if result == 1 { renamed += 1 }; if result == -1 { pending += 1 }
            }
        }
        return (renamed,pending)
    }

    @discardableResult
    private static func migrateLegacyLabel(for key: String) -> Int {
        if inMemory { return 0 }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
        ]
        var lookup = query
        lookup[kSecReturnAttributes as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let lookupStatus=SecItemCopyMatching(lookup as CFDictionary, &result)
        if lookupStatus == errSecItemNotFound { return 0 }
        guard lookupStatus == errSecSuccess else { return -1 }
        guard let attributes = result as? [String: Any],
              let label = attributes[kSecAttrLabel as String] as? String,
              ["言随","随言","VoiceBridge","Cadenza"].contains(where:{label.hasPrefix($0)}) || isRawKey(label),
              label != KeychainStore.itemLabel else { return 0 }
        let status = SecItemUpdate(query as CFDictionary,
                                   [kSecAttrLabel as String: KeychainStore.itemLabel] as CFDictionary)
        Log.write("keychain-label-migration status=\(status) attributes-only=true")
        return status == errSecSuccess ? 1 : -1
    }

    /// Legacy login-keychain prompts use ACL descriptions, not kSecAttrLabel.
    /// Only human-readable descriptions change; trusted apps, authorizations,
    /// partition entries and prompt flags are preserved exactly.
    static func migrateAccessDescriptions() -> (renamed:Int,pending:Int) {
        if inMemory { return (0, 0) }
        var allowed:DarwinBoolean=false
        guard SecKeychainGetUserInteractionAllowed(&allowed) == errSecSuccess else{return(0,1)}
        guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else{return(0,1)}
        defer {_ = SecKeychainSetUserInteractionAllowed(allowed.boolValue)}
        var renamed=0,pending=0
        let name=KeychainStore.itemLabel
        for engine in ASREngine.allCases {for field in engine.credentialFields {
            let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:engine.rawValue+"."+field.0,kSecReturnRef as String:true,kSecUseAuthenticationUI as String:kSecUseAuthenticationUIFail]
            var result:CFTypeRef?
            let lookup=SecItemCopyMatching(q as CFDictionary,&result)
            if lookup == errSecItemNotFound {continue}
            guard lookup == 0,let result=result,CFGetTypeID(result)==SecKeychainItemGetTypeID() else{pending+=1;continue}
            let item=result as! SecKeychainItem
            var access:SecAccess?,list:CFArray?
            guard SecKeychainItemCopyAccess(item,&access)==0,let access=access,
                  SecAccessCopyACLList(access,&list)==0,let acls=list as? [SecACL] else{pending+=1;continue}
            var changed=false,failed=false
            for acl in acls {
                var apps:CFArray?,description:CFString?,selector=SecKeychainPromptSelector(rawValue:0)
                guard SecACLCopyContents(acl,&apps,&description,&selector)==0 else{failed=true;break}
                guard let old=description as String?, Self.legacyAccessDescription(old,current:name) else{continue}
                // Use the very same application array and selector. Never create a
                // replacement access list or change authorizations/partition strings.
                guard SecACLSetContents(acl,apps,name as CFString,selector)==0 else{failed=true;break}
                changed=true
            }
            if failed{pending+=1;continue}
            if changed {
                let status=SecKeychainItemSetAccess(item,access)
                Log.write("keychain-prompt-name-migration status=\(status) description-only=true interaction-disabled=true")
                if status == 0 {renamed+=1}else{pending+=1}
            }
        }}
        return(renamed,pending)
    }
    static func legacyAccessDescription(_ description:String,current:String)->Bool {
        description != current && (["言随 ·","随言 ·","VoiceBridge","Cadenza ·"].contains(where:{description.hasPrefix($0)}) || isRawKey(description))
    }

    static func has(_ key: String) -> Bool {
        if inMemory { memoryLock.lock(); defer { memoryLock.unlock() }; return memory[key] != nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnAttributes as String: true,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }


}

// MARK: - Live voice meter

enum WaveformAppearance {
    static let barCount = 21
    static let microphone = "mic.fill"

    static var ink: NSColor {
        AppearanceController.highContrast ? .labelColor : PlushTheme.shared.skin.accentNS
    }

    /// Display-only soft noise floor. Capture and recognition keep the original audio.
    static func displayLevel(_ level: Float) -> Float {
        guard level.isFinite else { return 0 }
        let clamped = max(0, min(1, level))
        return clamped <= 0.08 ? 0 : (clamped - 0.08) / 0.92
    }
}

/// One column of the bundled plush wave supplies the fibre and lighting detail for all
/// three colours. Only a few tiny textures are needed, regardless of the display scale.
enum PlushWaveform {
    static let count = (WaveformAppearance.barCount + 1) / 2
    private static var cache: [PlushSkin: [CGImage]] = [:]
    static var textures: [CGImage] { textures(for: PlushTheme.shared.skin) }

    static func textures(for skin: PlushSkin) -> [CGImage] {
        if let cached = cache[skin] { return cached }
        let images = makeTextures(for: skin)
        cache[skin] = images
        return images
    }

    private static func makeTextures(for skin: PlushSkin) -> [CGImage] {
        guard let art = SettingsArtwork.images[.wave]?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              art.width == 317, art.height == 325,
              let stem = art.cropping(to: CGRect(x: 128, y: 50, width: 64, height: 243)) else { return [] }
        let width = 32, height = 112
        let space = CGColorSpaceCreateDeviceRGB()
        let format = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: format),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        context.interpolationQuality = .high
        context.draw(stem, in: CGRect(x: 0, y: 0, width: width, height: height))
        let source = Array(UnsafeBufferPointer(start: data, count: width * height * 4))
        // Preserve the fuzzy silhouette and boost the nap just enough to read at 7 points.
        let palette = skin.palette
        return [palette.thread, palette.soft, palette.trim].compactMap { rgb in
            let tint = [rgb >> 16, (rgb >> 8) & 255, rgb & 255]
            // Independent pixel buffers keep a later colour from overwriting an earlier image.
            var pixels = source
            for y in 0..<height {
                for x in 0..<width {
                    let p = (y * width + x) * 4
                    let alpha = Int(source[p + 3])
                    guard alpha > 0 else { continue }
                    let luma = Int(source[p + 1]) * 255 / alpha
                    let grain = ((x * 97 + y * 17 + x * y * 29) % 31) - 15
                    let edge = abs(2 * x - width + 1)
                    let shade = (luma - 106) * 5 / 4 + grain + 15 - edge * edge / 23
                    for c in 0..<3 {
                        pixels[p + c] = UInt8(max(0, min(255, tint[c] + shade)) * alpha / 255)
                    }
                }
            }
            guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: format),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    static func height(level: CGFloat, index: Int, width: CGFloat, limit: CGFloat) -> CGFloat {
        // A soft taper gives sustained tones a natural silhouette. Silence remains still.
        let distance = abs(CGFloat(index) - CGFloat(count - 1) / 2) / CGFloat(count / 2)
        let envelope = 1 - 0.34 * distance * distance
        return width + max(0, limit - width) * sqrt(level) * envelope
    }
}

final class WaveformView: NSView {
    private var samples = Array(repeating: CGFloat.zero, count: WaveformAppearance.barCount)
    private var bars: [CALayer] = []
    var plush = false { didSet { if oldValue != plush { refreshAppearance() } } }
    // SwiftUI can set the style and submit samples while the host still has zero width.
    // The stride and count must agree even if layout has not yet built the visible geometry.
    private var sampleStride: Int { plush ? 2 : 1 }
    var visibleCount: Int { (samples.count + sampleStride - 1) / sampleStride }
    var levels: [CGFloat] {
        get { samples }
        set { display(newValue, animated: false) }
    }

    override init(frame: NSRect) { super.init(frame: frame); setup() }
    required init?(coder: NSCoder) { super.init(coder: coder); setup() }

    private func setup() {
        NotificationCenter.default.addObserver(self, selector: #selector(skinChanged(_:)),
                                               name: PlushTheme.changed, object: nil)
        wantsLayer = true
        bars = samples.map { _ in
            let bar = CALayer()
            bar.cornerCurve = .continuous
            layer?.addSublayer(bar)
            return bar
        }
        refreshAppearance()
    }

    func push(_ value: CGFloat) {
        let sample = value.isFinite ? max(0, min(1, value)) : 0
        if samples.last == sample && samples.allSatisfy({ $0 == sample }) { return }
        // Publish one complete history per sample. Publishing the intermediate 20 bars used
        // to consume the animation flag before the full waveform could be displayed.
        if AppearanceController.reduceMotion {
            display(Array(repeating: sample, count: samples.count), animated: false)
        } else {
            samples.removeFirst()
            samples.append(sample)
            updateHeights(animated: true)
        }
    }

    private func display(_ values: [CGFloat], animated: Bool) {
        guard values.count == bars.count, values != samples else { return }
        samples = values
        updateHeights(animated: animated)
    }

    @objc private func skinChanged(_ notification: Notification) { refreshAppearance() }
    override func layout() { super.layout(); refreshAppearance() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refreshAppearance() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); refreshAppearance() }

    /// Keep geometry and colours out of the per-sample path.
    func refreshAppearance() {
        guard !bars.isEmpty, bounds.width > 0 else { return }
        let contrast = AppearanceController.highContrast
        let skin = PlushTheme.shared.skin
        let textures = plush && !contrast ? PlushWaveform.textures(for: skin) : []
        let slot = bounds.width / CGFloat(visibleCount)
        let width = max(2.5, slot * (plush ? 0.90 : 0.55))
        let centre = CGFloat(visibleCount - 1) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let ink = WaveformAppearance.ink
            for (i, bar) in bars.enumerated() {
                bar.removeAnimation(forKey: "amplitude")
                bar.isHidden = i >= visibleCount
                guard !bar.isHidden else { continue }
                let offset = abs(Int(centre) - i)
                bar.bounds.size.width = width
                bar.position = CGPoint(x: (CGFloat(i) + 0.5) * slot, y: bounds.midY)
                if textures.count == 3 {
                    let index = skin.yarn(at: offset)
                    let texture = textures[index]
                    bar.backgroundColor = nil
                    bar.cornerRadius = 0
                    bar.contents = texture
                    bar.contentsScale = CGFloat(texture.width) / width
                    // Stretch only the centre pile so the domed ends stay round at any level.
                    bar.contentsCenter = CGRect(x: 0, y: 0.10, width: 1, height: 0.80)
                } else {
                    bar.contents = nil
                    bar.cornerRadius = width / 2
                    let distance = CGFloat(offset) / centre
                    bar.backgroundColor = ink.withAlphaComponent(contrast ? 1 : 1 - 0.35 * distance * distance).cgColor
                }
            }
        }
        CATransaction.commit()
        updateHeights(animated: false)
    }

    private func updateHeights(animated: Bool) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let stride = sampleStride
        for i in 0..<min(visibleCount, bars.count) {
            let bar = bars[i]
            let j = stride * i
            let sample = plush && j > 0 ? max(samples[j], samples[j - 1]) : samples[j]
            let amplitude = min(1, max(0, sample.isFinite ? sample : 0))
            let target = plush
                ? PlushWaveform.height(level: amplitude, index: i, width: bar.bounds.width, limit: bounds.height)
                : amplitude * bounds.height * 0.96
            let height = max(bar.bounds.width, (target * scale).rounded() / scale)
            guard height != bar.bounds.height else { continue }
            if animated {
                // Resume from the onscreen height when a new level arrives mid-transition.
                let change = CABasicAnimation(keyPath: "bounds.size.height")
                change.fromValue = bar.presentation()?.bounds.height ?? bar.bounds.height
                change.toValue = height
                change.duration = 0.065
                change.timingFunction = CAMediaTimingFunction(name: .easeOut)
                bar.add(change, forKey: "amplitude")
            } else {
                bar.removeAnimation(forKey: "amplitude")
            }
            bar.bounds.size.height = height
        }
        CATransaction.commit()
    }
}

// MARK: - 按住说话按钮（mouseDown 开始 / mouseUp 结束；AXPress = 1.5 秒演示）

final class HoldButton: NSButton {
    var onPressStart: (() -> Void)?
    var onPressEnd: (() -> Void)?
    private var pressed = false

    override func draw(_ dirtyRect: NSRect) {
        DesignTokens.jade.withAlphaComponent(isEnabled ? 1 : 0.5).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 9, yRadius: 9).fill()
        super.draw(dirtyRect)
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
        onPressStart?()
        while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp { break }
        }
        pressed = false
        onPressEnd?()
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressed = false
        onPressEnd?()
    }

    override func accessibilityPerformPress() -> Bool {
        doHold()
        return true
    }

    override func performClick(_ sender: Any?) {
        doHold()
    }

    private func doHold() {
        onPressStart?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.onPressEnd?()
        }
    }
}

// MARK: - 轻量内存诊断环（仅状态/错误/时间，不含音频、识别文本、凭据）

enum Diagnostics {
    private static var ring: [String] = []
    private static let lock = NSLock()

    static func append(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        ring.append(line)
        if ring.count > 30 { ring.removeFirst(ring.count - 30) }
    }

    static func recent(_ n: Int) -> [String] {
        lock.lock(); defer { lock.unlock() }
        return ring.suffix(n)
    }
}

// MARK: - Recording, recognition, hover controls and failure feedback
private final class CapsuleContentView:NSView {
    var onHover:((Bool)->Void)?
    private var tracking:NSTrackingArea?
    override var wantsUpdateLayer:Bool {true}
    /// The glass behind this view. Its tint is set here from the app's appearance: a dynamic colour handed over once can
    /// stay on the value it had when the bar was built, which left a light tint (and an invisible wave) after switching to dark.
    weak var glassHost:NSView?
    override func updateLayer(){effectiveAppearance.performAsCurrentDrawingAppearance {
        if glassHost != nil && !AppearanceController.highContrast && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            // The glass carries the background. In light mode a hairline white highlight gives it a defined, glassy edge.
            let dark=NSApp.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
            if #available(macOS 26.0, *), let glass=glassHost as? NSGlassEffectView { glass.tintColor = DesignTokens.hudGlassTint }
            // Dark mode matches the preview in Settings: a dark bar with a legible accent wave. The glass alone turned bright over a light
            // desktop and hid the wave. Light mode stays see-through glass with a hairline highlight.
            layer?.backgroundColor = DesignTokens.hudBackground.withAlphaComponent(dark ? 0.94 : 0.68).cgColor
            layer?.borderColor=NSColor.white.withAlphaComponent(dark ? 0.12:0.6).cgColor;layer?.borderWidth=dark ? 1:0.5
        }
        else { layer?.backgroundColor=DesignTokens.hudBackground.cgColor;layer?.borderColor=DesignTokens.hudOutline.cgColor;layer?.borderWidth=AppearanceController.highContrast ? 1.5:1 }
    }}
    override func viewDidChangeEffectiveAppearance(){super.viewDidChangeEffectiveAppearance();needsDisplay=true}
    override func updateTrackingAreas(){super.updateTrackingAreas();if let tracking=tracking{removeTrackingArea(tracking)};let next=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(next);tracking=next}
    override func mouseEntered(with event:NSEvent){onHover?(true)}
    override func mouseExited(with event:NSEvent){onHover?(false)}
}

/// Transparent root of the panel: owns hover tracking, the glass/pill chrome and the optional character above it.
private final class CapsuleRootView:NSView {
    var onHover:((Bool)->Void)?
    private var tracking:NSTrackingArea?
    override func updateTrackingAreas(){super.updateTrackingAreas();if let tracking=tracking{removeTrackingArea(tracking)};let next=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil);addTrackingArea(next);tracking=next}
    override func mouseEntered(with event:NSEvent){onHover?(true)}
    override func mouseExited(with event:NSEvent){onHover?(false)}
}

enum RecordingHUDPlacement {
    static func origin(size:NSSize,frame:NSRect,visible:NSRect)->NSPoint {
        let x=min(max(frame.midX-size.width/2,visible.minX+12),visible.maxX-size.width-12)
        let y=min(max(frame.minY+80,visible.minY+24),visible.maxY-size.height-12)
        return NSPoint(x:x,y:y)
    }
}

final class CapsuleWindowController:NSObject {
    var onCancel:(()->Void)?,onStop:(()->Void)?,onRetry:(()->Void)?,onOpenResult:(()->Void)?,onPrivacy:(()->Void)?,onTargetHelp:(()->Void)?
    private enum Mode {case hidden,record,recognize,error}
    private var mode:Mode = .hidden
    private var panel:NSPanel?,content:CapsuleContentView?,waveform:WaveformView?,character:CharacterView?,chrome:NSView?
    private var anchorScreen:NSScreen?
    private var characterControls:NSView?
    private var statusCaption:NSTextField?,captionBackground:NSVisualEffectView?
    private var phaseIcon: NSImageView?, recognitionLabel: NSTextField?
    private let listeningGlyph = NSImage(systemSymbolName: WaveformAppearance.microphone, accessibilityDescription: nil)
    private let recognizingGlyph = NSImage(systemSymbolName: "ellipsis.bubble.fill", accessibilityDescription: nil)
    private var stopButton:NSButton?,cancelButton:NSButton?,reasonLabel:NSTextField?,errorIcon:NSImageView?
    private var action:ResultAction = .retry
    private var hovered=false
    private var manualStop=false
    private var levelTimer:Timer?,hideTimer:Timer?
    private var latest:Float=0,smooth:Float=0
    private var lastInput=ProcessInfo.processInfo.systemUptime,lastTick=ProcessInfo.processInfo.systemUptime
    private var hideAt=Date.distantPast
    private let waveSize=NSSize(width:180,height:40)
    private var reduceMotion:Bool {AppearanceController.reduceMotion}

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshSkin(_:)),
                                               name: PlushTheme.changed, object: nil)
    }

    @objc private func refreshSkin(_ notification: Notification) {
        content?.needsDisplay = true
        if mode == .record || mode == .recognize { layoutWave() }
    }

    func showRecord(elapsed:TimeInterval?,manual:Bool=false,shortcut:String?=nil,retentionHint:String?=nil,toggled:Bool=false) {
        prepare(.record)
        manualStop=manual
        let instruction=toggled ? L10n.tr("ui.21757b6df4d1"):manual ? L10n.tr("ui.e2feb8788c64"):shortcut.map{L10n.format("ui.d7a22f0e0119", String(describing: $0))} ?? L10n.tr("ui.fd76904dc4b3")
        content?.toolTip = instruction + (retentionHint.map { " · " + $0 } ?? "")
        content?.setAccessibilityLabel(L10n.tr("ui.9a02ff477cd0")+instruction)
        content?.setAccessibilityCustomActions([NSAccessibilityCustomAction(name:L10n.tr("ui.84e3135a0e30"),handler:{[weak self] in self?.onStop?();return true}),NSAccessibilityCustomAction(name:L10n.tr("ui.dd9db147a322"),handler:{[weak self] in self?.onCancel?();return true})])
        layoutWave();present()
    }
    func tick(elapsed:TimeInterval?,level:Float){guard mode == .record else{return};latest=level.isFinite ? max(0,min(1,level)):0;lastInput=ProcessInfo.processInfo.systemUptime}
    private func startLevels() {
        levelTimer?.invalidate()
        levelTimer = nil
        guard mode == .record, waveform?.isHidden == false else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let reduced = reduceMotion
        let timer = Timer(timeInterval: reduced ? 0.08 : 0.04, repeats: true) { [weak self] timer in
            guard let self, self.mode == .record else { timer.invalidate(); return }
            let now = ProcessInfo.processInfo.systemUptime
            let dt = now - self.lastTick
            self.lastTick = now
            if now - self.lastInput > 0.45 { self.latest = 0 }
            let displayed = WaveformAppearance.displayLevel(self.latest)
            if reduced {
                self.smooth = displayed
            } else {
                let response = 1 - exp(-dt / (displayed > self.smooth ? 0.07 : 0.18))
                self.smooth += Float(response) * (displayed - self.smooth)
                if self.smooth < 0.001 { self.smooth = 0 }
            }
            self.waveform?.push(CGFloat(self.smooth))
        }
        levelTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func showRecognize() {
        prepare(.recognize)
        content?.setAccessibilityLabel(L10n.tr("ui.72780546b970"))
        content?.toolTip = L10n.tr("ui.c92c7ce4d76a")
        content?.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: L10n.tr("ui.3eec34007c80"), handler: { [weak self] in
            self?.onCancel?()
            return true
        })])
        layoutWave()
        present()
    }

    /// Once capture ends, the meter gives way to a caption. This distinguishes recognition
    /// from a quiet recording even with motion disabled or the microphone level at zero.
    private func layoutPhase(visible: Bool, width: CGFloat, plush: Bool) {
        guard let wave = waveform, let icon = phaseIcon, let label = recognitionLabel else { return }
        let recording = mode == .record
        let showWave = visible && recording
        let enteringRecognition = label.isHidden && visible && !recording
        icon.isHidden = !visible
        label.isHidden = !visible || recording
        wave.isHidden = !showWave
        if showWave != (levelTimer != nil) {
            if !showWave { smooth = 0; wave.levels = Array(repeating: 0, count: WaveformAppearance.barCount) }
            startLevels()
        }
        guard visible else { return }

        wave.plush = plush
        let symbol: SettingsArtwork = recording ? .microphone : .wave
        let art = plush && !AppearanceController.highContrast ? symbol.image(for: PlushTheme.shared.skin, compact: true) : nil
        icon.image = art ?? (recording ? listeningGlyph : recognizingGlyph)
        icon.contentTintColor = art == nil ? WaveformAppearance.ink : nil
        icon.imageScaling = .scaleProportionallyUpOrDown
        if recording {
            // Leave room for the Stop button in the manual variant.
            let x: CGFloat = manualStop ? 24 : 14
            icon.frame = plush ? NSRect(x: x - 6, y: 5, width: 30, height: 30) : NSRect(x: x, y: 11, width: 16, height: 18)
            wave.frame = plush ? NSRect(x: x + 28, y: 6, width: 90, height: 28) : NSRect(x: x + 24, y: 9, width: 92, height: 22)
        } else {
            let textWidth = recognitionTextWidth
            let iconWidth: CGFloat = plush ? 26 : 16
            let x = floor((width - textWidth - iconWidth - 7) / 2)
            icon.frame = NSRect(x: x, y: 20 - iconWidth / 2, width: iconWidth, height: iconWidth)
            label.frame = NSRect(x: x + iconWidth + 7, y: 11, width: textWidth, height: 18)
            if enteringRecognition && !reduceMotion && !AppearanceController.highContrast {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0.55
                fade.toValue = 1
                fade.duration = 0.14
                label.layer?.add(fade, forKey: "recognition")
            }
        }
    }
    // AppKit can truncate a CJK label at its exact intrinsic width, especially in a glass view.
    // Account for the cell's drawing insets and allow longer translations to enlarge the pill.
    private var recognitionTextWidth: CGFloat {
        guard let label = recognitionLabel else { return 0 }
        return ceil(max(label.intrinsicContentSize.width, label.attributedStringValue.size().width)) + 12
    }

    func inspectRecognitionCaption() -> Bool {
        guard let label = recognitionLabel, !label.isHidden, let icon = phaseIcon, let root = content else { return false }
        return label.frame.minX > icon.frame.maxX && label.frame.maxX <= root.bounds.maxX - 6 &&
            label.bounds.width >= ceil(label.attributedStringValue.size().width) + 8
    }

    private func layoutWave(){guard mode == .record || mode == .recognize else{return};let showManualStop=mode == .record && manualStop && !hovered
        let style = IndicatorStyle.current
        let useCharacter = style == .character && CharacterAssets.ready
        // Character style: while speaking or recognizing only the character is shown, with no pill, border or shadow.
        // Character controls use a compact solid surface, without the glass pill or its shadow.
        let bare=useCharacter && !hovered && !showManualStop
        if mode == .recognize { recognitionLabel?.stringValue = L10n.tr("indicator.state.recognizing") }
        let recognitionWidth = mode == .recognize ? recognitionTextWidth + (style == .plush ? 26 : 16) + 7 + 16 : 0
        let pillWidth: CGFloat = showManualStop ? 256 : max(144, recognitionWidth)
        let size=useCharacter ? NSSize(width:128,height:112):NSSize(width:pillWidth,height:40)
        panel?.setContentSize(size);panel?.hasShadow = !useCharacter;content?.layer?.cornerRadius=20
        chrome?.isHidden=useCharacter;chrome?.frame=NSRect(x:0,y:useCharacter ? 4:0,width:size.width,height:40)
        layoutPhase(visible: !hovered && !useCharacter, width: size.width, plush: style == .plush)
        character?.frame=NSRect(x:(size.width-CharacterAssets.displaySize)/2,y:36,width:CharacterAssets.displaySize,height:CharacterAssets.displaySize);character?.isHidden = !useCharacter
        statusCaption?.stringValue=L10n.tr(mode == .record ? "indicator.state.recording":"indicator.state.recognizing")
        captionBackground?.frame=NSRect(x:8,y:4,width:112,height:24)
        captionBackground?.isHidden = !bare
        if useCharacter {character?.play(mode == .record ? .write:.think)} else {character?.stop()}
        stopButton?.isHidden = (!hovered && !showManualStop) || mode == .recognize;cancelButton?.isHidden = !hovered || (useCharacter && mode == .record)
        stopButton?.title = L10n.tr("ui.ca4d973c0b00")
        stopButton?.frame = NSRect(x: showManualStop ? 174 : 6, y: 4, width: showManualStop ? 70 : 54, height: 32)
        cancelButton?.title = L10n.tr("ui.2cd0f3be8738")
        cancelButton?.frame = NSRect(x: mode == .record ? 64 : 28, y: 4, width: mode == .record ? 74 : 88, height: 32)
        characterControls?.isHidden = !useCharacter || bare
        if let controls=characterControls,let content=content {
            let parent:NSView=useCharacter ? controls:content
            for button in [stopButton,cancelButton].compactMap({$0}) {
                if button.superview !== parent {button.removeFromSuperview();parent.addSubview(button)}
                button.font = .systemFont(ofSize: 12, weight: .medium)
            }
            stopButton?.contentTintColor = WaveformAppearance.ink
            cancelButton?.contentTintColor = .labelColor
            if useCharacter {
                controls.frame=NSRect(x:(size.width-88)/2,y:4,width:88,height:30)
                controls.effectiveAppearance.performAsCurrentDrawingAppearance {
                    controls.layer?.backgroundColor = DesignTokens.hudBackground.cgColor
                    controls.layer?.borderColor = DesignTokens.hudOutline.cgColor
                }
                stopButton?.frame = NSRect(x: 6, y: 1, width: 76, height: 28)
                cancelButton?.frame = NSRect(x: 6, y: 1, width: 76, height: 28)
            }
        }
        reasonLabel?.isHidden=true;errorIcon?.isHidden=true;position()
    }
    func accessibilityChanged() {
        content?.needsDisplay = true
        waveform?.refreshAppearance()
        if reduceMotion || AppearanceController.highContrast {
            recognitionLabel?.layer?.removeAnimation(forKey: "recognition")
        }
        if let state = character?.state { character?.play(state) }
        if mode == .record { startLevels() }
        if mode == .record || mode == .recognize { layoutWave() }
        Log.write("wave-accessibility-refresh reduced-motion=\(reduceMotion) high-contrast=\(AppearanceController.highContrast) mode-record=\(mode == .record)")
    }
    func inspectRecordingHover(){hovered=true;layoutWave()}
    func inspectWave(_ stage:String){
        if stage == "record" {
            showRecord(elapsed: 0)
            // The static UI inspection captures after the live meter would have returned to silence.
            levelTimer?.invalidate()
            levelTimer = nil
            waveform?.levels = [0,0.03,0.15,0.35,0.8,0.55,0.22,0.1,0.05,0.15,0.3,0.6,1,0.7,0.35,0.2,0.08,0.05,0.02,0,0]
        }
        else if stage == "silence" {showRecord(elapsed:0);latest=0;smooth=0;waveform?.levels=Array(repeating:0,count:WaveformAppearance.barCount)}
        else if stage == "recognize" {showRecognize()}
        else if stage == "error" {showError(L10n.format("ui.f70272ab7eab", String(describing: Brand.name)),action:.result)}
        else {hide()}
        Log.write("wave-ui-check stage=\(stage) synthetic=true timer-active=\(levelTimer != nil) no-time-label=true reduce-motion=\(reduceMotion) visible=\(mode != .hidden)")
    }
    private var inspectionTimer:Timer?
    func inspectSequence(_ done:@escaping()->Void){
        let started=ProcessInfo.processInfo.systemUptime;var stage=""
        showRecord(elapsed:0)
        let timer=Timer(timeInterval:0.04,repeats:true){[weak self] timer in
            guard let self=self else{timer.invalidate();return};let t=ProcessInfo.processInfo.systemUptime-started
            let next=t<3 ? "signal":t<5 ? "silence":t<7 ? "recognize":t<8 ? "success-hidden":t<9.5 ? "restart":t<10.5 ? "cancel-hidden":t<12 ? "error":"complete"
            if next != stage {stage=next
                switch stage {case "recognize":self.showRecognize();case "success-hidden","cancel-hidden":self.hide();case "restart":self.showRecord(elapsed:0);case "error":self.showError(L10n.format("ui.4fa68fee49b2", String(describing: Brand.name)),action:.result);case "complete":self.hide();timer.invalidate();self.inspectionTimer=nil;done();default:break}
                Log.write("wave-sequence stage=\(stage) synthetic-audio=true level-timer=\(self.levelTimer != nil) recognition-caption=\(self.recognitionLabel?.isHidden == false) reduced-motion=\(self.reduceMotion) panel-visible=\(self.panel?.isVisible == true)")
            }
            if stage == "signal" || stage == "restart" {self.tick(elapsed:nil,level:Float(0.3+0.6*abs(sin(t*6))))} else if stage == "silence" {self.tick(elapsed:nil,level:0)}
        };inspectionTimer=timer;RunLoop.main.add(timer,forMode:.common)
    }
    func showError(_ reason:String,action:ResultAction?=nil){if mode == .error,reasonLabel?.toolTip==reason {return};prepare(.error);self.action=action ?? (reason.contains(L10n.tr("ui.9820e855a6c6")) ? .result:.retry)
        let message=self.action == .result ? L10n.tr("ui.a193c59bb0c6"):reason
        reasonLabel?.stringValue=message
        let natural = ceil(reasonLabel?.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: 2000, height: 30)).width ?? 200)
        let actionTitle: String
        switch self.action {
        case .result: actionTitle = L10n.tr("ui.db8db0530432")
        case .privacy: actionTitle = L10n.tr("ui.63f31192ff46")
        case .targetHelp: actionTitle = L10n.tr("ui.527af7c279ac")
        case .retry: actionTitle = L10n.tr("ui.b8784c8dd563")
        }
        let actionFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let actionWidth = min(208, max(64, ceil((actionTitle as NSString).size(withAttributes: [.font: actionFont]).width) + 18))
        errorWidth = min(560, max(360, (CharacterAssets.active ? 54 : 42) + natural + 12 + actionWidth + 14 + 4))
        panel?.setContentSize(NSSize(width:errorWidth,height:Self.errorHeight));panel?.hasShadow=true;chrome?.isHidden=false;chrome?.frame=NSRect(x:0,y:0,width:errorWidth,height:Self.errorHeight);content?.layer?.cornerRadius=16;waveform?.isHidden=true;reasonLabel?.isHidden=false
        captionBackground?.isHidden=true
        phaseIcon?.isHidden = true
        recognitionLabel?.isHidden = true
        characterControls?.isHidden=true
        if let content=content {
            for button in [stopButton,cancelButton].compactMap({$0}) {
                if button.superview !== content {button.removeFromSuperview();content.addSubview(button)}
                button.font = actionFont
                button.contentTintColor = WaveformAppearance.ink
            }
        }
        let useCharacter=CharacterAssets.active
        errorIcon?.isHidden=useCharacter;character?.isHidden = !useCharacter;character?.frame=NSRect(x:10,y:8,width:36,height:36)
        if useCharacter {character?.play(self.action == .retry ? .error:.alert)} else {character?.stop()}
        reasonLabel?.toolTip = reason
        content?.toolTip = nil
        layoutErrorRow(useCharacter: useCharacter, actionWidth: actionWidth)
        content?.setAccessibilityLabel(reason);content?.setAccessibilityCustomActions(nil);stopButton?.isHidden=false;cancelButton?.isHidden=true
        stopButton?.title = actionTitle
        stopButton?.frame = NSRect(x: errorWidth - 14 - actionWidth, y: (Self.errorHeight - 32) / 2, width: actionWidth, height: 32)
        present();hideAt=Date().addingTimeInterval(6);hideTimer=Timer.scheduledTimer(withTimeInterval:6.2,repeats:false){[weak self] _ in self?.hideIfExpired()}
    }
    static let errorHeight:CGFloat=52
    /// Sized to the message (within limits) so it is not cut off while the button stays at the right edge.
    private var errorWidth:CGFloat=400
    /// Icon (or character), message and button share one vertical centre. The message height is measured, not guessed,
    /// because a fixed frame taller than the text makes the text ride high against the button.
    private func layoutErrorRow(useCharacter: Bool, actionWidth: CGFloat) {
        let h = Self.errorHeight, x: CGFloat = useCharacter ? 54 : 42, width = errorWidth - 14 - actionWidth - 12 - x
        errorIcon?.frame=NSRect(x:14,y:(h-18)/2,width:18,height:18)
        character?.frame=NSRect(x:10,y:(h-36)/2,width:36,height:36)
        guard let label=reasonLabel else{return}
        let text=ceil(label.cell?.cellSize(forBounds:NSRect(x:0,y:0,width:width,height:200)).height ?? 16)
        label.frame=NSRect(x:x,y:((h-text)/2).rounded(),width:width,height:text)
    }
    /// Vertical centres of the error row, for the layout checks.
    func inspectErrorRow()->(panel:CGFloat,icon:CGFloat,character:CGFloat,label:CGFloat,button:CGFloat,labelMaxX:CGFloat,buttonMinX:CGFloat,labelHeight:CGFloat,textHeight:CGFloat)? {
        guard let panel=panel,let label=reasonLabel,let button=stopButton,let icon=errorIcon,let character=character else{return nil}
        let text=ceil(label.cell?.cellSize(forBounds:NSRect(x:0,y:0,width:label.frame.width,height:200)).height ?? 0)
        return(panel.contentView?.bounds.midY ?? 0,icon.frame.midY,character.frame.midY,label.frame.midY,button.frame.midY,label.frame.maxX,button.frame.minX,label.frame.height,text)
    }
    var inspectionContentView:NSView? {panel?.contentView}
    var suppressPresentation=false
    func hideIfExpired(){if mode == .error,Date()>=hideAt {hide()}}
    func hide() {
        guard mode != .hidden else { return }
        character?.stop()
        levelTimer?.invalidate(); levelTimer = nil
        hideTimer?.invalidate(); hideTimer = nil
        latest = 0; smooth = 0
        waveform?.levels = Array(repeating: 0, count: WaveformAppearance.barCount)
        recognitionLabel?.layer?.removeAnimation(forKey: "recognition")
        recognitionLabel?.isHidden = true
        content?.layer?.removeAllAnimations()
        mode = .hidden
        anchorScreen = nil
        panel?.orderOut(nil)
    }
    private func prepare(_ next: Mode) {
        if panel == nil { build() }
        if mode != next {
            hideTimer?.invalidate(); hideTimer = nil
            recognitionLabel?.layer?.removeAnimation(forKey: "recognition")
            recognitionLabel?.isHidden = true
            hovered = false
            waveform?.levels = Array(repeating: 0, count: WaveformAppearance.barCount)
            content?.setAccessibilityCustomActions(nil)
        }
        if next != .record {levelTimer?.invalidate();levelTimer=nil;latest=0;smooth=0}
        if mode == .hidden {
            anchorScreen=NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)}) ?? NSScreen.main
        }
        mode = next
    }
    private func present(){guard !suppressPresentation,let panel=panel else{return};content?.needsDisplay=true;position();panel.alphaValue=1;panel.orderFrontRegardless()}
    private func position(){guard let panel=panel,let screen=anchorScreen ?? NSScreen.main else{return};panel.setFrameOrigin(RecordingHUDPlacement.origin(size:panel.frame.size,frame:screen.frame,visible:screen.visibleFrame))}
    @objc private func performAction(){if mode == .record {onStop?()} else if mode == .recognize {onCancel?()} else if mode == .error {switch action {case .retry:onRetry?();case .result:onOpenResult?();case .privacy:onPrivacy?();case .targetHelp:onTargetHelp?()}}}
    @objc private func cancel(){onCancel?()}
    private func build(){let p=NSPanel(contentRect:NSRect(origin:.zero,size:waveSize),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false);p.isOpaque=false;p.backgroundColor = .clear;p.level = .floating;p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];p.becomesKeyOnlyIfNeeded=true
        let c=CapsuleContentView(frame:NSRect(origin:.zero,size:waveSize));c.wantsLayer=true;c.layer?.cornerRadius=20;c.onHover={[weak self] hover in self?.hovered=hover;self?.layoutWave()};c.setAccessibilityElement(true);c.setAccessibilityRole(.group)
        let wf=WaveformView(frame:NSRect(x:38,y:9,width:92,height:22));wf.wantsLayer=true;wf.setAccessibilityElement(false);c.addSubview(wf);waveform=wf
        let glyph = NSImageView(frame: .zero)
        glyph.symbolConfiguration = .init(pointSize: 13, weight: .medium)
        glyph.contentTintColor = WaveformAppearance.ink
        glyph.setAccessibilityElement(false)
        glyph.isHidden = true
        c.addSubview(glyph)
        phaseIcon = glyph
        let processing = NSTextField(labelWithString: "")
        processing.font = .systemFont(ofSize: 12, weight: .medium)
        processing.textColor = .labelColor
        processing.maximumNumberOfLines = 1
        processing.alignment = .center
        processing.lineBreakMode = .byTruncatingTail
        processing.wantsLayer = true
        processing.setAccessibilityElement(false)
        processing.isHidden = true
        c.addSubview(processing)
        recognitionLabel = processing
        let stop=NSButton(title:L10n.tr("ui.ca4d973c0b00"),target:self,action:#selector(performAction));stop.isBordered=false;stop.contentTintColor=WaveformAppearance.ink;stop.isHidden=true;c.addSubview(stop);stopButton=stop
        let cancel=NSButton(title:L10n.tr("ui.2cd0f3be8738"),target:self,action:#selector(cancel));cancel.isBordered=false;cancel.contentTintColor = .labelColor;cancel.isHidden=true;c.addSubview(cancel);cancelButton=cancel
        let label=NSTextField(labelWithString:"");label.font = .systemFont(ofSize:12);label.lineBreakMode = .byTruncatingTail;label.isHidden=true;c.addSubview(label);reasonLabel=label
        let icon=NSImageView(frame:NSRect(x:14,y:16,width:18,height:18));icon.image=NSImage(systemSymbolName:"exclamationmark.circle.fill",accessibilityDescription:L10n.tr("ui.f56c6c82203b"));icon.contentTintColor = .systemOrange;icon.isHidden=true;c.addSubview(icon);errorIcon=icon
        let root=CapsuleRootView(frame:NSRect(origin:.zero,size:waveSize));root.onHover={[weak self] hover in self?.hovered=hover;self?.layoutWave()}
        var pill:NSView=c
        if #available(macOS 26.0, *), !AppearanceController.highContrast {
            let glass=NSGlassEffectView(frame:NSRect(origin:.zero,size:waveSize));glass.cornerRadius=20;glass.tintColor=DesignTokens.hudGlassTint;glass.contentView=c;c.glassHost=glass
            pill=glass
        }
        pill.frame=root.bounds;pill.autoresizingMask=[];root.addSubview(pill);chrome=pill
        let controls=NSView(frame:.zero);controls.wantsLayer=true
        controls.layer?.cornerRadius=11;controls.layer?.borderWidth=1;controls.isHidden=true
        root.addSubview(controls);characterControls=controls
        let ch=CharacterView(frame:.zero);ch.isHidden=true;root.addSubview(ch);character=ch
        let caption=NSVisualEffectView(frame:NSRect(x:8,y:4,width:112,height:24))
        caption.material = .hudWindow;caption.blendingMode = .behindWindow;caption.state = .active
        caption.wantsLayer=true;caption.layer?.cornerRadius=12;caption.layer?.masksToBounds=true;caption.isHidden=true
        let status=NSTextField(labelWithString:"");status.font = .systemFont(ofSize:12,weight:.semibold)
        status.textColor = .labelColor;status.alignment = .center;status.frame=NSRect(x:4,y:4,width:104,height:16)
        caption.addSubview(status);root.addSubview(caption);statusCaption=status;captionBackground=caption
        p.contentView=root
        content=c;panel=p
    }
}
