import SwiftUI
import AppKit
import AVFoundation
import Speech

// MARK: - 模型

enum MainTab: String, CaseIterable, Identifiable, Hashable {
    case input, engines, ocr, aiModels, translate, shortcuts, hardware, vocabulary, general, privacy, developer, about
    var id: String { rawValue }
    /// The Developer page is for people who ask for it (Settings → General → Advanced).
    static func visible(showDeveloper: Bool) -> [MainTab] { allCases.filter { $0 != .developer || showDeveloper } }
    var title: String { switch self { case .input: L10n.tr("ui.2087c777c06f"); case .engines: L10n.tr("ui.8545bbfc5af9"); case .ocr: L10n.tr("ocr.title"); case .aiModels: L10n.tr("ai.title"); case .translate: L10n.tr("translate.title"); case .shortcuts: L10n.tr("ui.ee2638183d3e"); case .hardware: L10n.tr("hardware.title"); case .vocabulary: L10n.tr("vocab.title"); case .general: L10n.tr("general.title"); case .privacy: L10n.tr("ui.86651d17a401"); case .developer: L10n.tr("developer.title"); case .about: L10n.tr("ui.52d25a9e30ba") } }
    var icon: String { switch self { case .input: "mic.fill"; case .engines: "waveform"; case .ocr: "text.viewfinder"; case .aiModels: "sparkles"; case .translate: "character.bubble.fill"; case .shortcuts: "keyboard.fill"; case .hardware: "av.remote.fill"; case .vocabulary: "character.book.closed.fill"; case .general: "gearshape.fill"; case .privacy: "hand.raised.fill"; case .developer: "curlybraces"; case .about: "info" } }
}

/// Size of the settings window: opens at the default, never shrinks below the minimum.
enum MainWindowLayout {
    static let defaultSize = NSSize(width: 900, height: 640)
    static let minimumSize = NSSize(width: 760, height: 520)
}

enum EngineScope: String, CaseIterable, Identifiable {
    case system, local, cloud
    var id:String{rawValue}
    var title:String{L10n.tr("engine."+rawValue)}
}

extension ASREngine: Identifiable { public var id: String { rawValue } }

enum TryState { case idle, listening, recognizing, result, error }

@Observable
final class SettingsModel {
    var tab: MainTab = .input
    var scope: EngineScope = .system
    /// Set by the preview renderer to show a specific tab; the page reads it once.
    var requestedEngineTab: EngineTab?
    var compare: VoiceCompare?
    var showingCompare = false
    /// Ways of recognizing speech that the voice comparison can use: installed local models that cover the app's language,
    /// cloud services with saved credentials and upload consent, and the Mac's built-in recognition when it runs on the device.
    /// Looked up at most every few seconds: it reads saved credentials, and the settings page redraws twice a second.
    var compareCandidates: [CompareCandidate] {
        guard let config = store?.config else { return [] }
        if let cached = compareCache, Date().timeIntervalSince(cached.at) < 3, cached.locale == config.recognitionLocale { return cached.list }
        let list = CompareCandidates.available(config: config, locale: config.recognitionLocale)
        compareCache = (Date(), config.recognitionLocale, list)
        return list
    }
    @ObservationIgnored private var compareCache: (at: Date, locale: String, list: [CompareCandidate])?
    func openCompare() {
        guard !listening, !recognizing else { return }
        let cfg = store?.config
        let locale = cfg?.recognitionLocale ?? "zh-CN"
        let candidates = compareCandidates
        guard let cfg, !candidates.isEmpty else { return }
        compare = VoiceCompare(prompts: VoiceCompare.prompts(forLocale: locale), candidates: candidates, microphoneUID: cfg.microphoneUID,
                               recognizer: VoiceCompareRecognizer.make(config: cfg, locale: locale))
        showingCompare = true
    }
    var engine: ASREngine = .apple
    var languageIndex = 0
    var allowCloud = false
    var recognitionLocale = ""
    /// Set when a change of recognition language left the recognition in use without a local model: the language before it.
    var languageBeforeModelLoss: String?
    var consent = false
    var credentialsConfigured = false
    var localSettings = LocalModelSettings()
    var micAuthorized = false
    var axAuthorized = false
    var level: Float = 0
    var listening = false
    var recognizing = false
    var elapsed: TimeInterval = 0
    var resultText = ""
    var hasResult = false
    var lastMessage = ""
    var lastIsError = false
    var testResult = ""
    var copied = false
    var holdBinding = ""
    var toggleBinding = ""
    var inputModeIndex = 0
    /// The two shortcuts are independent: either, both or neither can be on.
    var holdShortcutOn = true
    /// The display text of the translation shortcut; empty when it is not set.
    var translateBinding = ""
    var toggleShortcutOn = false
    var shortcutsMaster = true
    let previewReadOnly=CommandLine.arguments.contains(where:{$0.hasPrefix("--preview-brand-page=")})
    var configuring: ASREngine?
    var onSettingsChanged: (() -> Void)?
    var speechAuthorized = false
    var monitorAuthorized = false
    var monitorStale = false
    var screenAuthorized = false
    var screenshotBinding = ""
    var screenshotSettings = ScreenshotSettings()
    var configuringOCR: OCRProvider?
    /// 预览/自检时替换配置草稿
    @ObservationIgnored var ocrDraftFactory: ((OCRProvider) -> OCRProviderDraft)?
    var ocrBinding = ""
    var onStartScreenshot: (() -> Void)?
    /// true = 开始录制新的截图快捷键（暂停旧热键），false = 结束
    var onScreenshotRecording: ((Bool) -> Void)?
    var appearanceMode="system"
    var showDockIcon=false
    var polish=TextPolishSettings()
    var refine=TextRefineSettings()
    var showingCloudPolishNotice = false
    var showingOriginalResult = false
    var originalResultSelected = false
    private var pendingPolishProfile: String?
    private var pendingPolishEnable = false
    var vocabulary=VocabularySettings()
    var translate=TranslateSettings()
    var llmProfiles:[LLMProfile]=[]
    var engineAvailable = true
    var shortcutEnabled = true
    var toggleAvailable = false
    var onOpenEngineSettings: ((ASREngine) -> Void)?
    var onEditShortcut:((String)->Void)?
    var providerDraftFactory:((ASREngine)->ProviderSettingsDraft)?
    weak var store: ConfigStore?
    weak var pipeline: VoicePipeline?
    var localAPI: LocalAPIService?
    /// Bumped when the app language changes so every view re-reads its text.
    var languageRevision = 0
    private var languageObserver: NSObjectProtocol?

    init(store: ConfigStore, pipeline: VoicePipeline) {
        self.store = store; self.pipeline = pipeline
        sync(); scope = engine == .apple ? .system : (engine == .local ? .local : .cloud)
        languageObserver = NotificationCenter.default.addObserver(forName: .appLanguageChanged, object: nil, queue: .main) { [weak self] _ in self?.languageRevision += 1 }
        // A permission switched in System Settings shows at once instead of after the probes expire.
        permissionObservers = [Notification.Name.permissionsChanged, NSApplication.didBecomeActiveNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.sync() }
        }
    }
    @ObservationIgnored private var permissionObservers: [NSObjectProtocol] = []
    deinit { (permissionObservers + [languageObserver].compactMap { $0 }).forEach { NotificationCenter.default.removeObserver($0) } }

    /// Answers that cost a system call, a disk read or a Keychain read each. The page's half-second refresh reuses them for a
    /// few seconds; `sync()` (an explicit action, a saved setting, a permission notification, the app becoming active) asks again.
    struct Probes: Equatable {
        var microphone = false, accessibility = false, speech = false, screen = false, credentials = false, available = false
        var monitor = MonitorPermission.denied
    }
    static let probeLifetime: TimeInterval = 5
    @ObservationIgnored private var probed: (key: String, at: TimeInterval, value: Probes)?
    /// How often the probes were really asked (tests and timing).
    @ObservationIgnored private(set) var probeCount = 0

    private func probes(_ cfg: BridgeConfig, engine: ASREngine, reuse: Bool) -> Probes {
        let key = [engine.rawValue, cfg.recognitionLocale, cfg.allowCloudRecognition ? "1" : "0"].joined(separator: "|")
        let now = ProcessInfo.processInfo.systemUptime
        if reuse, let probed, probed.key == key, now - probed.at < Self.probeLifetime { return probed.value }
        var p = Probes()
        p.microphone = HoldNativeEngine.micAuthorized()
        p.accessibility = FocusProbe.accessibilityTrusted
        p.speech = HoldNativeEngine.speechAuthorized()
        p.monitor = PermissionProbe.monitor()
        p.screen = ScreenCapturePermission.granted
        p.credentials = engine.configured
        if engine == .apple {
            let recognizer = SFSpeechRecognizer(locale: Locale(identifier: cfg.recognitionLocale))
            p.available = recognizer?.isAvailable == true && (cfg.allowCloudRecognition || recognizer?.supportsOnDeviceRecognition == true)
        } else { p.available = engine != .local || LocalTranscriberLoader.supported }
        probed = (key, now, p); probeCount += 1
        return p
    }

    /// Assigns only what changed, so a refresh that finds nothing new redraws nothing.
    private func put<T: Equatable>(_ path: ReferenceWritableKeyPath<SettingsModel, T>, _ value: T) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    /// 从真实配置/管线同步
    func sync() { refresh(reusingProbes: false) }

    /// The visible page's half-second refresh: configuration and dictation state every time, probes every few seconds.
    func poll() { refresh(reusingProbes: true) }

    private func refresh(reusingProbes: Bool) {
        guard let store else { return }
        let cfg = store.config
        put(\.appearanceMode, cfg.appearanceMode)
        put(\.showDockIcon, cfg.showDockIcon)
        put(\.polish, cfg.polish)
        put(\.refine, cfg.refine)
        put(\.vocabulary, cfg.vocabulary)
        put(\.translate, cfg.translate)
        put(\.llmProfiles, cfg.llmProfiles)
        put(\.engine, ASREngine(rawValue: cfg.engine) ?? .apple)
        put(\.localOnlyOn, LocalOnlyMode.enabled)
        if engine != .apple && engine != .local, DataDirectory.defaults.string(forKey: Self.lastCloudKey) != engine.rawValue { DataDirectory.defaults.set(engine.rawValue, forKey: Self.lastCloudKey) }
        put(\.allowCloud, cfg.allowCloudRecognition)
        put(\.recognitionLocale, RecognitionLanguage.normalized(cfg.recognitionLocale))
        put(\.localSettings, cfg.localModel)
        put(\.consent, cfg.options(engine).consent)
        let probe = probes(cfg, engine: engine, reuse: reusingProbes)
        put(\.credentialsConfigured, probe.credentials)
        put(\.languageIndex, cfg.iflytekLanguage == "en_us" ? 1 : (cfg.iflytekLanguage == "auto" ? 2 : 0))
        put(\.inputModeIndex, cfg.primaryIsToggle ? 1 : 0)
        put(\.holdShortcutOn, cfg.holdShortcutEnabled)
        put(\.translateBinding, cfg.translate.trigger.map { HotkeySpecDisplay.string($0) } ?? "")
        put(\.toggleShortcutOn, cfg.toggleActive)
        put(\.shortcutsMaster, cfg.enabled)
        put(\.holdBinding, HotkeySpecDisplay.string(cfg.trigger))
        put(\.toggleBinding, cfg.toggleTrigger.map { HotkeySpecDisplay.string($0) } ?? L10n.tr("ui.2f5f1d6fbfb0"))
        let t = pipeline?.lastTranscript ?? ""
        put(\.resultText, t)
        put(\.originalResultSelected, pipeline?.showingOriginalTranscript == true)
        put(\.hasResult, !t.isEmpty)
        put(\.lastMessage, pipeline?.lastResult ?? "")
        put(\.lastIsError, pipeline?.lastIsError ?? false)
        put(\.listening, pipeline?.session?.state == .voiceStarted)
        put(\.recognizing, pipeline?.session?.state == .awaitingConfirm)
        put(\.micAuthorized, probe.microphone)
        put(\.axAuthorized, probe.accessibility)
        put(\.speechAuthorized, probe.speech)
        put(\.monitorAuthorized, probe.monitor == .granted)
        put(\.monitorStale, probe.monitor == .stale)
        put(\.screenAuthorized, probe.screen)
        put(\.screenshotBinding, cfg.screenshot.trigger.map { HotkeySpecDisplay.string($0) } ?? "")
        put(\.screenshotSettings, cfg.screenshot)
        put(\.ocrBinding, cfg.screenshot.ocrTrigger.map { HotkeySpecDisplay.string($0) } ?? "")
        put(\.engineAvailable, probe.available)
        put(\.shortcutEnabled, cfg.enabled && cfg.anyShortcutOn)
        put(\.toggleAvailable, cfg.toggleTrigger != nil)
    }

    func tick() {
        if listening, let s = pipeline?.session { elapsed = ProcessInfo.processInfo.systemUptime - s.startedUptime }
    }

    var pageState: TryState {
        if listening { return .listening }
        if recognizing { return .recognizing }
        if hasResult { return .result }
        if lastIsError { return .error }
        return .idle
    }

    func persist(_ change:(inout BridgeConfig)->Void) {
        guard !previewReadOnly,let store,pipeline?.hasActiveSession != true else{return}
        let original=store.config
        guard store.mutate(change),store.save() else{_=store.mutate{$0=original};lastMessage=L10n.tr("ui.bcd8e5694934");lastIsError=true;return}
        onSettingsChanged?();sync()
    }
    var polishPrivacyHint: String {
        guard let service = store?.config.llmService(.polish), service.configured else { return L10n.tr("refine.privacy.unconfigured") }
        return L10n.tr(service.isLocal ? "refine.privacy.local" : "refine.privacy.cloud")
    }
    func setPolishEnabled(_ enabled: Bool) {
        guard !previewReadOnly, !listening, !recognizing else { return }
        if enabled, let service = store?.config.llmService(.polish), service.configured, !service.isLocal, !refine.cloudNoticeAcknowledged {
            pendingPolishEnable = true; pendingPolishProfile = nil; showingCloudPolishNotice = true
        } else { persist { $0.refine.enabled = enabled } }
    }
    func selectPolishProfile(_ id: String) {
        guard !previewReadOnly, !listening, !recognizing else { return }
        if refine.enabled, !refine.cloudNoticeAcknowledged, let profile = store?.config.llmProfile(id), profile.usable, !profile.isLocal {
            pendingPolishEnable = false; pendingPolishProfile = id; showingCloudPolishNotice = true
        } else { persist { $0.refine.profileID = id } }
    }
    func confirmCloudPolishNotice() {
        let enable = pendingPolishEnable, profile = pendingPolishProfile
        persist { c in
            c.refine.cloudNoticeAcknowledged = true
            if enable { c.refine.enabled = true }
            if let profile { c.refine.profileID = profile }
        }
        cancelCloudPolishNotice()
    }
    func cancelCloudPolishNotice() {
        pendingPolishEnable = false; pendingPolishProfile = nil; showingCloudPolishNotice = false
    }
    func selectOriginalResult(_ original: Bool) {
        guard !previewReadOnly, pipeline?.selectOriginalTranscript(original) == true else { return }
        copied = false; sync()
    }
    /// The lock for people who never want audio to leave this Mac.
    func setLocalOnly(_ on: Bool) {
        guard !listening, !recognizing else { return }
        if on {
            let ready = LocalModelCenter.shared.installedEntries.filter { LocalModelCatalog.usable($0) }
            let pick = FallbackPolicy.resolvePrimary(settings: localSettings, ready: ready, recognitionLocale: store?.config.recognitionLocale ?? "en-US") ?? ready.first
            guard LocalTranscriberLoader.supported, let pick else { localOnlyMessage = L10n.tr("localonly.needModel"); localOnlyOn = false; return }
            LocalOnlyMode.enabled = true; localOnlyOn = true; localOnlyMessage = ""
            persist { $0.engine = ASREngine.local.rawValue; $0.localModel.primaryModelID = pick.id; $0.allowCloudRecognition = false }
            scope = .local
        } else {
            LocalOnlyMode.enabled = false; localOnlyOn = false; localOnlyMessage = ""
        }
    }
    func selectEngine(_ e: ASREngine) {
        if LocalOnlyMode.enabled && e != .local { return }
        guard e.configured else{openEngineSettings(e);return}
        guard e != engine else{return}
        persist{$0.engine=e.rawValue}
    }
    var engineScope: EngineScope { engine == .apple ? .system : (engine == .local ? .local : .cloud) }
    /// One sentence that says where audio goes and what happens if recognition fails.
    var recognitionSummary: String {
        switch engine {
        case .apple: return L10n.tr("mode.system")
        case .local:
            let ready = LocalModelCenter.shared.installedEntries.filter { LocalModelCatalog.usable($0) }
            let selected = FallbackPolicy.resolvePrimary(settings: localSettings, ready: ready, recognitionLocale: store?.config.recognitionLocale ?? "en-US")
            return L10n.format("mode.local", selected?.name() ?? L10n.tr("local.primary.unavailable"))
        default:
            let hasModel = LocalModelCenter.shared.installedEntries.contains { LocalModelCatalog.usable($0) }
            return L10n.format(localSettings.enabled && hasModel ? "mode.cloud.fallback" : "mode.cloud", engine.title)
        }
    }
    var primaryModelName: String {
        guard engine == .local else { return engine.title }
        let ready = LocalModelCenter.shared.installedEntries.filter { LocalModelCatalog.usable($0) }
        let selected = FallbackPolicy.resolvePrimary(settings: localSettings, ready: ready, recognitionLocale: store?.config.recognitionLocale ?? "en-US")
        return L10n.format("local.primary.name", selected?.name() ?? L10n.tr("local.primary.unavailable"))
    }
    func selectLocalModel(_ id: String, ready: [LocalModelEntry]) {
        guard !listening, !recognizing, LocalTranscriberLoader.supported,
              ready.contains(where: { $0.id == id && LocalModelCatalog.usable($0) }) else { return }
        persist { $0.engine = ASREngine.local.rawValue; $0.localModel.primaryModelID = id }
    }
    func setScope(_ s: EngineScope) { scope = s }
    /// 选择文字识别引擎；云端引擎必须先配置密钥并允许上传，否则打开配置窗口
    func selectOCREngine(_ id: String, hasCredentials: (OCRProvider) -> Bool = OCRCredentialStore.has) {
        if let provider = OCRProvider(rawValue: id), !(hasCredentials(provider) && screenshotSettings.ocrConsent[id] == true) { configuringOCR = provider; return }
        persist { $0.screenshot.ocrEngine = id }
    }
    /// 选择本机文字识别模型：只有已安装且本版本能运行的模型才能选
    func selectLocalOCRModel(_ id: String, ready: [LocalModelEntry] = LocalModelCenter.shared.installedEntries) {
        guard ready.contains(where: { $0.id == id && LocalModelCatalog.usableOCR($0) }) else { return }
        persist { $0.screenshot.ocrEngine = PaddleOCREngine.engineID; $0.screenshot.ocrLocalModel = id }
    }
    func ocrDraft(_ provider: OCRProvider) -> OCRProviderDraft {
        if let factory = ocrDraftFactory { return factory(provider) }
        return OCRProviderDraft(provider: provider, settings: screenshotSettings, persist: { [weak self] p, consent, accurate, region in
            guard let self, let store = self.store, !self.previewReadOnly else { return false }
            let original = store.config
            guard store.mutate({ $0.screenshot.ocrConsent[p.rawValue] = consent; $0.screenshot.ocrAccurate[p.rawValue] = accurate; if p == .tencent { $0.screenshot.ocrTencentRegion = region }; if p == .azure { $0.screenshot.ocrAzurePlace = region } }), store.save() else { _ = store.mutate { $0 = original }; return false }
            self.onSettingsChanged?(); self.sync(); return true
        })
    }
    /// The recognition method picker: choosing a method switches the engine when it can (a configured provider,
    /// an installed local model). Otherwise the page shows what is needed, and local recognition turns on by itself
    /// once the model the user asked for is installed.
    var pendingLocalActivation = false
    var localOnlyOn = LocalOnlyMode.enabled
    var showDeveloper = DeveloperPageVisibility.current
    /// Turns the Dock icon on or off right away. The setting is saved first; the activation policy only follows when it was saved.
    func setShowDockIcon(_ on: Bool) {
        persist { $0.showDockIcon = on }
        guard store?.config.showDockIcon == on else { return }
        DockPresence.apply(showIcon: on)
    }
    func setShowDeveloper(_ on: Bool) {
        DeveloperPageVisibility.set(on); showDeveloper = on
        if !on && tab == .developer { tab = .general }
    }
    var localOnlyMessage = ""
    private static let lastCloudKey = "lastCloudEngine"
    var lastCloudEngine: ASREngine? {
        DataDirectory.defaults.string(forKey: Self.lastCloudKey).flatMap(ASREngine.init(rawValue:)).flatMap { $0 != .apple && $0 != .local ? $0 : nil }
    }
    func chooseScope(_ s: EngineScope) {
        if LocalOnlyMode.enabled && s != .local { return } // locked to local recognition
        scope = s
        guard !listening, !recognizing else { return }
        pendingLocalActivation = false
        switch s {
        case .system:
            if engine != .apple { persist { $0.engine = ASREngine.apple.rawValue } }
        case .cloud:
            guard engineScope != .cloud else { return }
            let target = lastCloudEngine.flatMap { $0.configured ? $0 : nil } ?? ASREngine.allCases.first { $0 != .apple && $0 != .local && $0.configured }
            if let target { persist { $0.engine = target.rawValue } }
        case .local:
            guard engine != .local else { return }
            let ready = LocalModelCenter.shared.installedEntries.filter { LocalModelCatalog.usable($0) }
            let pick = FallbackPolicy.resolvePrimary(settings: localSettings, ready: ready, recognitionLocale: store?.config.recognitionLocale ?? "en-US") ?? ready.first
            if LocalTranscriberLoader.supported, let pick { selectLocalModel(pick.id, ready: ready) }
            else if LocalTranscriberLoader.supported { pendingLocalActivation = true }
        }
    }
    func activatePendingLocal(ready: [LocalModelEntry]) {
        guard pendingLocalActivation, scope == .local, engine != .local, let first = ready.first else { return }
        pendingLocalActivation = false
        selectLocalModel(first.id, ready: ready)
    }
    func setLanguage(_ i: Int) {
        _ = store?.mutate { c in
            c.iflytekLanguage = ["zh_cn", "en_us", "auto"][max(0, min(2, i))]
            if i < 2 { c.recognitionLocale = i == 0 ? "zh-CN" : "en-US" }
        }; store?.save(); sync()
    }
    /// The iFLYTEK service has a language setting of its own; Chinese and English keep it in step, other languages leave it.
    func setRecognitionLocale(_ identifier: String, ready: [LocalModelEntry] = LocalModelCenter.shared.installedEntries.filter { LocalModelCatalog.usable($0) }, supported: Bool = LocalTranscriberLoader.supported) {
        guard let store, !identifier.isEmpty, identifier != recognitionLocale else { return }
        let previous = recognitionLocale, had = RecognitionLanguage.hasLocalModel(store.config, ready: ready, supported: supported)
        persist { c in
            c.recognitionLocale = identifier
            if c.iflytekLanguage != "auto" {
                if identifier.hasPrefix("en-") { c.iflytekLanguage = "en_us" } else if identifier.hasPrefix("zh-") { c.iflytekLanguage = "zh_cn" }
            }
        }
        guard recognitionLocale != previous else { return }
        if RecognitionLanguage.hasLocalModel(store.config, ready: ready, supported: supported) { languageBeforeModelLoss = nil }
        else if had { languageBeforeModelLoss = previous }
    }
    /// The language to offer going back to, for as long as the change that lost the local model still has that effect.
    func languageToReturnTo(ready: [LocalModelEntry], supported: Bool = LocalTranscriberLoader.supported) -> String? {
        guard let previous = languageBeforeModelLoss, let config = store?.config, engine != .apple,
              !RecognitionLanguage.hasLocalModel(config, ready: ready, supported: supported) else { return nil }
        return previous
    }
    func setAllowCloud(_ on: Bool) { _ = store?.mutate { $0.allowCloudRecognition = on }; store?.save(); sync() }
    /// "Hold ⌥ · Tap ⌃⌥D": what is on, in words for the summary.
    var shortcutSummary: String {
        var parts: [String] = []
        if holdShortcutOn { parts.append(L10n.format("shortcut.summary.hold", holdBinding)) }
        if toggleShortcutOn { parts.append(L10n.format("shortcut.summary.tap", toggleBinding)) }
        return parts.isEmpty ? L10n.tr("shortcut.summary.none") : parts.joined(separator: " · ")
    }
    var readyText: String {
        if holdShortcutOn && toggleShortcutOn { return L10n.format("ready.both", holdBinding, toggleBinding) }
        return L10n.format(toggleShortcutOn && !holdShortcutOn ? "ready.toggle" : "ready.hold", toggleShortcutOn && !holdShortcutOn ? toggleBinding : holdBinding)
    }
    var trialHint: String {
        if holdShortcutOn && toggleShortcutOn { return L10n.format("trial.empty.both", holdBinding, toggleBinding) }
        return L10n.format(toggleShortcutOn && !holdShortcutOn ? "trial.empty.toggle" : "trial.empty.hold", toggleShortcutOn && !holdShortcutOn ? toggleBinding : holdBinding)
    }
    func removeTranslateShortcut() { persist { $0.translate.trigger = nil } }
    func setHoldShortcut(_ on: Bool) { persist { $0.holdShortcutEnabled = on; $0.syncInputMode() } }
    func setToggleShortcut(_ on: Bool) { persist { $0.toggleShortcutEnabled = on && $0.toggleTrigger != nil; $0.syncInputMode() } }
    /// Takes the tap shortcut away; setting one again (the Set button) turns it back on.
    func removeToggleShortcut() { persist { $0.toggleTrigger = nil; $0.toggleShortcutEnabled = false; $0.syncInputMode() } }
    func copy() {
        guard !previewReadOnly,let t = pipeline?.lastTranscript, !t.isEmpty else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.copied = false }
    }
    func clear() {guard !previewReadOnly else{return};pipeline?.clearTranscript();sync()}
    func cancelTry() {
        if pipeline?.session?.state == .voiceStarted { pipeline?.holdChord(reason: L10n.tr("ui.517daccd5094")) }
        else { pipeline?.forceEnd(reason: L10n.tr("ui.517daccd5094")) }
        sync()
    }
    func holdStart() {guard !previewReadOnly else{return};pipeline?.holdStarted(source:.button)}
    func holdEnd() { pipeline?.holdEnded() }
    func openEngineSettings(_ engine: ASREngine? = nil) { configuring = engine ?? self.engine }
    func providerDraft(_ engine:ASREngine)->ProviderSettingsDraft? {
        if let factory=providerDraftFactory{return factory(engine)}
        guard let store else{return nil}
        return ProviderSettingsDraft(store:store,engine:engine,busy:{[weak self] in self?.pipeline?.hasActiveSession == true},changed:{[weak self] in self?.onSettingsChanged?();self?.sync()})
    }


}

// MARK: - 公共组件

struct StatusBadge: View {
    enum Status { case active, configured, missing, attention }
    let status: Status
    var body: some View {
        switch status {
        case .active:
            Text(L10n.tr("ui.fa48e8938940")).font(.caption.weight(.medium))
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Color.accentColor, in: .capsule)
                .foregroundStyle(.white)
        case .configured:
            Label(L10n.tr("ui.de8184da1ef8"), systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
        case .missing:
            Text(L10n.tr("ui.80a57e03f071")).font(.callout).foregroundStyle(.secondary)
        case .attention:
            Label(L10n.tr("ui.b7e3e715f18b"), systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
        }
    }
}

struct ProviderRow: View {
    let name: String
    let status: StatusBadge.Status
    let isSelected: Bool
    var showsConfigure: Bool = true
    var isConfigured:Bool {if case .missing=status{return false};return true}
    var onConfigure: () -> Void = {}
    var onSelect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment:.leading,spacing:4){
                Text(name).font(.body)
                Text(L10n.tr(isConfigured ? "ui.de8184da1ef8":"ui.80a57e03f071")).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if showsConfigure {
                Button(L10n.tr(isConfigured ? "ui.41eacd289721":"engine.configure"), action:onConfigure).buttonStyle(.bordered)
            }
            Button { onSelect() } label: {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
            }
            .buttonStyle(.plain).disabled(!isConfigured)
            .accessibilityLabel(L10n.format("engine.select",name)).accessibilityValue(isSelected ? L10n.tr("ui.fa48e8938940"):L10n.tr("engine.notSelected"))
            .help(L10n.tr("ui.9bbf329aa127"))
        }
        .frame(minHeight: 32)
    }
}

// MARK: - 主视图（NavigationSplitView 左侧栏）

/// Shows the `--data-dir` folder name as the window subtitle. The page title replaces the window title, so the name cannot
/// go there. Without `--data-dir` the window has no subtitle, as before.
private struct DataDirectorySubtitle: ViewModifier {
    let name: String?
    @ViewBuilder func body(content: Content) -> some View {
        if let name { content.navigationSubtitle(name) } else { content }
    }
}

struct MainSettingsView: View {
    @Bindable var model: SettingsModel
    @State private var parentHeight:CGFloat=640

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<MainTab?>(get: { model.tab }, set: { if let tab = $0 { model.tab = tab } })) {
                ForEach(MainTabSection.visible(showDeveloper: model.showDeveloper)) { section in
                    Section {
                        ForEach(section.tabs) { tab in
                            // A dot inside the label, not .badge(): a badge on these rows stopped the sidebar from selecting anything when clicked.
                            Label {
                                HStack { Text(tab.title); if tab == .about && UpdateChecker.shared.available != nil { Spacer(); Text("●").foregroundStyle(.tint).accessibilityLabel(L10n.format("update.available",UpdateChecker.shared.available?.version ?? "")) } }
                            } icon: { SidebarBadge(symbol: tab.icon, tint: tab.tint) }.tag(tab)
                        }
                    } header: { Text(section.group.title) }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 210, ideal: 220, max: 230)
        } detail: {
            detailPage
                .environment(\.settingsPageTab, model.tab)
                .navigationTitle(model.tab.title)
                .modifier(DataDirectorySubtitle(name: DataDirectory.displayName()))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        }
        .sheet(isPresented: $model.showingCompare, onDismiss: { model.compare?.clear(); model.compare = nil }) {
            if let compare = model.compare { VoiceCompareView(compare: compare, model: model, close: { model.showingCompare = false }) }
        }
        .sheet(isPresented: $model.showingOriginalResult) {
            OriginalRecognitionSheet(model: model)
        }
        .sheet(item: $model.configuring) { engine in
            if let draft=model.providerDraft(engine) {
                ProviderConfigSheet(draft:draft,availableHeight:ProviderSheetLayout.height(parentHeight:parentHeight,screenHeight:NSScreen.main?.visibleFrame.height ?? 900))
            }
        }
        .onGeometryChange(for:CGFloat.self){$0.size.height} action:{parentHeight=$0}
        .tint(Color(nsColor:.controlAccentColor))
        // AppKit owns the appearance for both chrome and hosted content.
        .id(model.languageRevision)
    }

    @ViewBuilder private var detailPage: some View {
        switch model.tab {
        case .input: VoiceInputPage(model: model)
        case .engines: EngineSettingsView(model: model)
        case .ocr: OCRSettingsView(model: model)
        case .aiModels: AIModelsPage(model: model)
        case .translate: TranslatePage(model: model)
        case .shortcuts: ShortcutsView(model: model)
        case .hardware: HardwareRemoteSettingsPage()
        case .vocabulary: VocabularyView(model: model)
        case .general: GeneralView(model: model)
        case .privacy: PrivacyView(model: model)
        case .developer: DeveloperView(model: model)
        case .about: AboutView()
        }
    }
}

// MARK: - 语音输入页（试说卡片 + 设置）

struct VoiceInputPage: View {
    @Bindable var model: SettingsModel
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        SettingsPage {
            Section {
                VStack(alignment: .leading, spacing: 0) {
                    ReadinessBanner(model: model)
                    Divider().padding(.vertical, 16)
                    TryCard(model: model)
                }
                .padding(.vertical, 10).padding(.horizontal, 4)
                .listRowBackground(HeroBackground(tint: ReadinessBanner(model: model).issue == .ready ? .green : .orange))
            }
            TextPolishSection(model:model)
            TextRefineSection(model:model)
        }
        .onExitCommand {if model.listening{model.cancelTry()}}
        .onReceive(timer){_ in model.tick();model.poll()}
    }
}

/// The hero card's surface: the grouped-row fill with a faint wash of the state colour from the top-left.
struct HeroBackground: View {
    var tint: Color
    var body: some View {
        ZStack {
            Color.primary.opacity(0.035)
            LinearGradient(colors: [tint.opacity(0.13), tint.opacity(0.03), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

/// Rule-based tidying of the recognized text: no model, no network, nothing leaves this Mac.
struct TextPolishSection:View {
    @Bindable var model:SettingsModel
    var body:some View {
        Section {
            Picker(selection:Binding(get:{model.polish.level},set:{value in model.persist{$0.polish.level=value}})) {
                Text(L10n.tr("polish.level.off")).tag(TextPolishLevel.off)
                Text(L10n.tr("polish.level.standard")).tag(TextPolishLevel.standard)
                Text(L10n.tr("polish.level.thorough")).tag(TextPolishLevel.thorough)
            } label: { SettingLabel(L10n.tr("polish.level"),caption:L10n.tr("polish.hint."+model.polish.level.rawValue),symbol:"wand.and.stars",tint:.green) }
            .neutralMenu()
            Toggle(isOn:Binding(get:{model.polish.paragraphs},set:{value in model.persist{$0.polish.paragraphs=value}})) {
                SettingLabel(L10n.tr("polish.paragraphs"),caption:L10n.tr("polish.paragraphs.hint"),symbol:"text.alignleft",tint:.blue)
            }
        } header:{Text(L10n.tr("polish.header"))}
    }
}
struct SummaryRow:View {
    let title:String,value:String
    var action:()->Void
    var body:some View {
        Button(action:action){HStack{Text(title);Spacer();Text(value).foregroundStyle(.secondary);Image(systemName:"chevron.right").font(.caption)}}.buttonStyle(.plain)
    }
}
/// The top of the hero card: a large state glyph, the state, how to start (as key caps) and the engine in use;
/// when something is missing, the problem and the way out.
struct ReadinessBanner:View {
    var model:SettingsModel
    var issue:SettingsReadiness {
        SettingsReadiness.evaluate(microphone:model.micAuthorized,speech:model.speechAuthorized,accessibility:model.axAuthorized,monitoring:model.monitorAuthorized,configured:model.credentialsConfigured,consent:model.engine == .apple || model.engine == .local || model.consent,engineAvailable:model.engineAvailable,shortcutEnabled:model.shortcutEnabled,systemEngine:model.engine == .apple)
    }
    private var ready: Bool { issue == .ready }
    private var tint: Color { model.listening ? .red : ready ? .green : .orange }
    private var glyph: String { model.listening ? "waveform" : model.recognizing ? "ellipsis" : ready ? "checkmark" : "exclamationmark" }
    private var hintFormat: String {
        model.holdShortcutOn && model.toggleShortcutOn ? "menu.hint.both" : model.toggleShortcutOn ? "menu.hint.toggle" : model.holdShortcutOn ? "menu.hint.hold" : "menu.hint.manual"
    }
    private var hintKeys: [String] { (model.holdShortcutOn ? [model.holdBinding] : []) + (model.toggleShortcutOn ? [model.toggleBinding] : []) }
    private func resolve() { model.tab=issue == .credentials || issue == .consent || issue == .unavailable ? .engines:issue == .shortcut ? .shortcuts:.privacy }
    var body:some View {
        HStack(alignment:.center,spacing:16){
            ZStack {
                Circle().fill(tint.opacity(0.16)).frame(width:60,height:60)
                Circle().fill(LinearGradient(colors:[tint.opacity(0.85),tint],startPoint:.top,endPoint:.bottom)).frame(width:46,height:46)
                    .shadow(color:tint.opacity(0.35),radius:6,y:2)
                Image(systemName:glyph).font(.system(size:20,weight:.bold)).foregroundStyle(.white)
                    .symbolEffect(.variableColor.iterative,options:.repeating,isActive:model.listening)
            }
            .accessibilityHidden(true)
            VStack(alignment:.leading,spacing:7){
                Text(ready ? L10n.tr("menu.state.ready"):L10n.tr("ready."+issue.rawValue))
                    .font(.system(size:17,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                if ready { KeyHint(format:L10n.tr(hintFormat),keys:hintKeys) }
                else { Text(L10n.tr("hero.issue.caption")).font(.callout).foregroundStyle(.secondary) }
            }
            Spacer(minLength:12)
            VStack(alignment:.trailing,spacing:8){
                Button { model.tab = .engines } label: { InfoPill(text:model.primaryModelName,symbol:"waveform") }
                    .buttonStyle(.plain).help(L10n.tr("ui.8545bbfc5af9"))
                if !ready {Button(L10n.tr("ready.action"),action:resolve).buttonStyle(.borderedProminent).controlSize(.regular)}
            }
        }
        .accessibilityElement(children:.combine)
    }
}

/// "Try a sentence": the microphone on the left, the recognized text (or a prompt) in a well beside it.
struct TryCard: View {
    @Bindable var model: SettingsModel
    @State private var confirmingClear=false

    @ViewBuilder var resultArea: some View {
        switch model.pageState {
        case .listening:
            HStack(spacing: 12) {
                LiveRecordingIndicator(level: model.level)
                Text(L10n.format("ui.25c7831d1e7d", String(describing: Int(model.elapsed)))).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 0)
            }
        case .recognizing:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(L10n.tr("ui.09f0210af5ea")).foregroundStyle(.secondary); Spacer(minLength: 0) }
        case .result:
            Text(model.resultText).font(.body).textSelection(.enabled).lineLimit(6).frame(maxWidth: .infinity, alignment: .leading)
        case .error:
            Label(model.lastMessage, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
        case .idle:
            HStack(spacing: 8) {
                Image(systemName: "text.bubble").foregroundStyle(.tertiary)
                Text(L10n.tr("trial.empty.result")).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.tr("ui.2124b718a9a1")).font(.headline)
                Text(L10n.tr("ui.e4947a64758a")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if model.hasResult && model.pipeline?.canViewOriginalTranscript == true {
                    Button(L10n.tr("result.original.view")) { model.showingOriginalResult = true }.buttonStyle(.link).font(.callout)
                }
            }
            HStack(spacing: 14) {
                HoldToTalkButton(model: model)
                HStack(spacing: 6) {
                    resultArea
                    if model.hasResult {
                        Button { model.copy() } label: { Label(L10n.tr("ui.63d90d977348"), systemImage: model.copied ? "checkmark" : "doc.on.doc") }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).help(model.copied ? L10n.tr("ui.8f6f8d979c98") : L10n.tr("ui.b93a1c638ab1"))
                        Button(role: .destructive) { confirmingClear=true } label: { Label(L10n.tr("ui.1ef3de06b32e"), systemImage: "trash") }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).help(L10n.tr("ui.dcb16807cb57"))
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .frame(minHeight: 50)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 0.5))
            }
            if model.hasResult && model.lastIsError {
                Callout(.warning, model.lastMessage)
            }
        }
        .confirmationDialog(L10n.tr("clear.confirm"),isPresented:$confirmingClear){Button(L10n.tr("ui.bce2377283c2"),role:.destructive){model.clear()}}
    }
}

/// The trial microphone: a round prominent button; hold it to talk.
struct HoldToTalkButton: View {
    @Bindable var model: SettingsModel
    @State private var pressed = false

    var isActive: Bool { model.listening }
    var isRecognizing: Bool { model.recognizing }

    var body: some View {
        // The level meter beside it already shows the voice, so the button itself stays a plain microphone.
        Image(systemName: "mic.fill").font(.system(size: 18, weight: .semibold))
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: isActive)
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background(Circle().fill(isActive ? AnyShapeStyle(Color.red.gradient) : AnyShapeStyle(Color.accentColor.gradient)))
            .shadow(color: (isActive ? Color.red : Color.accentColor).opacity(0.35), radius: 6, y: 2)
            .overlay(Circle().strokeBorder((isActive ? Color.red : Color.accentColor).opacity(isActive ? 0.3 : 0), lineWidth: 5).padding(-6))
            .opacity(isRecognizing ? 0.4 : 1)
            .contentShape(Circle())
            .help(isActive ? L10n.tr("ui.8832416c4895") : L10n.tr("ui.e4947a64758a"))
            .accessibilityLabel(L10n.tr("ui.e4947a64758a"))
            .accessibilityAddTraits(.isButton)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed, !isRecognizing, !model.listening else { return }
                        pressed = true; model.holdStart()
                    }
                    .onEnded { _ in
                        guard pressed else { return }
                        pressed = false; model.holdEnd()
                    }
            )
    }
}

struct VoiceLevelBar: View {
    var level: Float
    var color: Color = Color(nsColor: .controlAccentColor)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<7, id: \.self) { i in
                let amp: CGFloat = 22 + CGFloat(i % 3) * 7
                let h = 4 + CGFloat(WaveformAppearance.displayLevel(level)) * amp
                Capsule().fill(color)
                    .frame(width: 4, height: h)
            }
        }
        .animation(reduceMotion ? nil:.easeOut(duration: 0.18), value: level)
    }
}

// MARK: - 语音识别页

/// Cloud service or Mac built-in engine as one row of the engine list.
private struct EngineRow: View {
    var symbol: String = "waveform"
    var tint: Color = .accentColor
    let title: String
    let subtitle: String
    let active: Bool
    let actionTitle: String
    let canAct: Bool // kept for callers; the button looks the same either way
    let action: () -> Void
    var onConfigure: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            RowIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if active { Label(L10n.tr("engine.card.inuse"), systemImage: "checkmark.circle.fill").font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 3).background(Color.accentColor.opacity(0.13), in: Capsule()).foregroundStyle(Color.accentColor) }
            else { Button(actionTitle, action: action).buttonStyle(.bordered) }
            if let onConfigure { Button { onConfigure() } label: { Image(systemName: "gearshape") }.buttonStyle(.borderless).help(L10n.tr("engine.configure")) }
        }
        .padding(.vertical, 4)
    }
}

/// One list of everything that can recognize speech. Pick a row's button to use it; nothing switches by itself.
enum EngineTab: String, CaseIterable, Identifiable {
    case local, cloud, system
    var id: String { rawValue }
    var title: String { L10n.tr("engine.tab." + rawValue) }
    init(scope: EngineScope) { switch scope { case .local: self = .local; case .cloud: self = .cloud; case .system: self = .system } }
}

struct EngineSettingsView: View {
    @Bindable var model:SettingsModel
    let center = LocalModelCenter.shared
    @State private var deleting: LocalModelEntry?
    /// Only chooses what is shown. Choosing a tab never changes the engine in use.
    @State private var tab: EngineTab = .local

    private var localEntries: [LocalModelEntry] {
        // Best first for Chinese (the order the ranking lines under each model state), then by English, then the rest as listed.
        func rank(_ e: LocalModelEntry) -> Int {
            if let i = LocalModelRanking.chinese.firstIndex(of: e.id) { return i }
            if let i = LocalModelRanking.english.firstIndex(of: e.id) { return 100 + i }
            return 200
        }
        let all = center.entries.filter { !LocalModelCatalog.isOCR($0) }
        return all.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
    /// Services with a measurement come first, best first; the others keep their order.
    private var cloudEngines: [ASREngine] {
        let all = ASREngine.allCases.filter { $0 != .apple && $0 != .local }
        return all.enumerated().sorted { (CloudRanking.chineseError[$0.element] ?? 1000, $0.offset) < (CloudRanking.chineseError[$1.element] ?? 1000, $1.offset) }.map(\.element)
    }
    private var visibleTabs: [EngineTab] { model.localOnlyOn ? [.local] : EngineTab.allCases }
    private var readyEntries: [LocalModelEntry] { center.installedEntries.filter { LocalModelCatalog.usable($0) } }

    var body:some View {
        SettingsPage {
            Section {
                LabeledContent { InfoPill(text: model.primaryModelName, symbol: "waveform") } label: { SettingLabel(L10n.tr("engine.current"), symbol: "waveform", tint: .indigo) }
                Toggle(isOn: Binding(get: { model.localOnlyOn }, set: { model.setLocalOnly($0); model.onSettingsChanged?() })) { SettingLabel(L10n.tr("localonly.toggle"), symbol: "lock.shield.fill", tint: .green) }
                if !model.localOnlyMessage.isEmpty { Callout(.warning, model.localOnlyMessage) }
            } footer: { FooterNote(L10n.tr("localonly.footer")) }

            if visibleTabs.count > 1 {
                Section {
                    Picker("", selection: $tab) { ForEach(visibleTabs) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
                }
            }

            switch tab {
            case .local:
                Section {
                    ForEach(localEntries) { entry in
                        LocalModelRow(entry: entry, center: center, model: model, askDelete: { deleting = entry }, compact: true)
                    }
                    if !LocalTranscriberLoader.supported { Callout(.warning, L10n.tr("local.err.unsupportedBuild")) }
                    if model.pendingLocalActivation && model.engine != .local {
                        Label(L10n.tr("local.pending"), systemImage: "arrow.down.circle").font(.callout).foregroundStyle(.secondary)
                    }
                } header: { Text(L10n.tr("engine.section.local")) } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        FooterNote(L10n.tr("local.models.advice"))
                        if localEntries.contains(where: { $0.profile != nil }) { FooterNote(L10n.tr("local.profile.footnote.speech")) }
                    }
                }
                if !model.compareCandidates.isEmpty {
                    Section {
                        HStack {
                            SettingLabel(L10n.tr("compare.entry.title"), caption: L10n.tr(model.compareCandidates.count > 1 ? "compare.entry.sub" : "compare.entry.subOne"), symbol: "chart.bar.xaxis", tint: .orange)
                            Spacer()
                            Button(L10n.tr("compare.entry.button")) { model.openCompare() }.buttonStyle(.bordered).disabled(model.listening || model.recognizing)
                        }
                    }
                }
                // How the local models listen (language, numbers, sensitivity, speed) and where they come from belong with the models.
                LocalTuningSections(model: model)
            case .cloud:
                Section {
                    ForEach(cloudEngines, id: \.self) { engine in
                        EngineRow(symbol: "cloud.fill", tint: .blue, title: engine.title, subtitle: L10n.tr(engine.configured ? "engine.configured" : "engine.notConfigured") + (CloudRanking.note(engine).map { " · " + $0 } ?? ""), active: model.engine == engine,
                                  actionTitle: L10n.tr(engine.configured ? "engine.use" : "engine.configure"), canAct: engine.configured,
                                  action: { model.selectEngine(engine) }, onConfigure: { model.openEngineSettings(engine) })
                    }
                } header: { Text(L10n.tr("engine.section.cloud")) }
                LocalFallbackSection(model: model)
            case .system:
                Section {
                    EngineRow(symbol: "laptopcomputer", tint: Color(nsColor: .systemGray), title: L10n.tr("engine.system.title"), subtitle: L10n.tr("engine.system.sub"), active: model.engine == .apple,
                              actionTitle: L10n.tr("engine.use"), canAct: true, action: { model.chooseScope(.system); model.onSettingsChanged?() })
                    Picker(selection: Binding(get: { model.recognitionLocale }, set: { model.setRecognitionLocale($0) })) {
                        ForEach(RecognitionLanguage.options(current: model.recognitionLocale, supported: RecognitionLanguage.systemSupported, interfaceLanguage: L10n.language), id: \.id) { Text($0.name).tag($0.id) }
                    } label: { SettingLabel(L10n.tr("engine.recognitionLanguage"), symbol: "character.bubble.fill", tint: .blue) }
                    .neutralMenu().disabled(model.listening || model.recognizing)
                    if let previous = model.languageToReturnTo(ready: readyEntries) {
                        Callout(.warning, L10n.tr("engine.recognitionLanguage.noModel"))
                        Button(L10n.format("engine.recognitionLanguage.back", Locale(identifier: L10n.language).localizedString(forIdentifier: previous) ?? previous)) { model.setRecognitionLocale(previous) }
                            .buttonStyle(.bordered).disabled(model.listening || model.recognizing)
                    }
                    if model.engine == .apple {
                        Toggle(isOn: Binding(get: { model.allowCloud }, set: { value in model.persist { $0.allowCloudRecognition = value } })) { SettingLabel(L10n.tr("engine.appleCloud"), symbol: "icloud.fill", tint: .cyan) }
                    }
                } header: { Text(L10n.tr("engine.section.system")) } footer: { FooterNote(L10n.tr("engine.recognitionLanguage.hint")) }
            }
        }
        .onAppear { tab = model.requestedEngineTab ?? EngineTab(scope: model.scope); model.requestedEngineTab = nil; if !visibleTabs.contains(tab) { tab = .local } }
        .onChange(of: model.scope) { _, scope in tab = EngineTab(scope: scope) }
        .onChange(of: model.requestedEngineTab) { _, requested in if let requested { tab = requested; model.requestedEngineTab = nil } }
        .onChange(of: model.localOnlyOn) { _, _ in if !visibleTabs.contains(tab) { tab = .local } }
        .onChange(of: readyEntries.map(\.id)) { _, _ in model.activatePendingLocal(ready: readyEntries) }
        .confirmationDialog(L10n.format("local.delete.title", deleting?.name() ?? ""), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(L10n.tr("local.delete"), role: .destructive) { if let e = deleting { center.delete(e.id) }; deleting = nil }
        } message: { Text(L10n.tr("local.delete.detail")) }
    }
}

/// The AI models every text feature shares (polish, translation): add, test, key and permission, plus a word on which local model to pick.
struct AIModelsPage:View {
    @Bindable var model:SettingsModel
    private var memoryGB:Int { Int((Double(ProcessInfo.processInfo.physicalMemory)/1_073_741_824).rounded()) }
    var body:some View {
        SettingsPage {
            LLMModelsSection(model:model)
            Section {
                SettingLabel(L10n.format("ai.local.memory",String(memoryGB)),caption:L10n.tr(memoryGB >= 16 ? "ai.local.big":"ai.local.small"),symbol:"memorychip.fill",tint:.green)
            } header:{Text(L10n.tr("ai.local.header"))} footer:{FooterNote(L10n.tr("ai.local.footer"))}
        }
    }
}

/// Voice translation: the language, the model, and its own shortcut. Ordinary dictation is never translated.
struct TranslatePage:View {
    @Bindable var model:SettingsModel
    var body:some View {
        SettingsPage {
            TranslateSection(model:model)
            Section {
                LabeledContent{
                    HStack{
                        if model.translateBinding.isEmpty {Text(L10n.tr("ui.2f5f1d6fbfb0")).foregroundStyle(.secondary)} else {KeyCap(model.translateBinding)}
                        Button(L10n.tr(model.translateBinding.isEmpty ? "shortcut.set":"shortcut.change")){model.onEditShortcut?("translate")}.buttonStyle(.bordered).disabled(model.listening || model.recognizing)
                        if !model.translateBinding.isEmpty {Button(L10n.tr("shortcut.remove")){model.removeTranslateShortcut()}.buttonStyle(.borderless).disabled(model.listening || model.recognizing)}
                    }
                } label: { SettingLabel(L10n.tr("translate.shortcut"),symbol:"keyboard.fill",tint:Color(nsColor:.systemGray)) }
                if model.translateBinding.isEmpty {Callout(.info,L10n.tr("translate.shortcut.none"))}
                if !model.translate.active {Callout(.warning,L10n.tr("translate.shortcut.needTarget"))}
            } header:{Text(L10n.tr("translate.shortcut.header"))} footer:{FooterNote(L10n.tr("translate.shortcut.hint"))}
            Section {
                Button{model.tab = .aiModels} label:{HStack{SettingLabel(L10n.tr("translate.models"),symbol:"sparkles",tint:.purple);Spacer();Image(systemName:"chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)}.contentShape(Rectangle())}.buttonStyle(.plain)
            } footer:{FooterNote(L10n.tr("translate.models.hint"))}
        }
    }
}

struct ShortcutsView:View {
    @Bindable var model:SettingsModel
    var body:some View {
        SettingsPage {
            Section {
                Toggle(isOn:Binding(get:{model.shortcutsMaster},set:{value in model.persist{$0.enabled=value}})){SettingLabel(L10n.tr("shortcut.enabled"),symbol:"power",tint:.green)}
            } footer:{FooterNote(L10n.tr("shortcut.explain"))}
            Section {
                LabeledContent{
                    HStack(spacing:10){
                        KeyCap(model.holdBinding).opacity(model.holdShortcutOn ? 1:0.5)
                        Button(L10n.tr("shortcut.change")){model.onEditShortcut?("hold")}.buttonStyle(.bordered).disabled(model.listening || model.recognizing)
                        Toggle("",isOn:Binding(get:{model.holdShortcutOn},set:{model.setHoldShortcut($0)})).labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityLabel(L10n.tr("shortcut.hold"))
                    }
                } label: { SettingLabel(L10n.tr("shortcut.hold"),symbol:"hand.point.down.fill",tint:.blue) }
                LabeledContent{
                    HStack(spacing:10){
                        if model.toggleAvailable {KeyCap(model.toggleBinding).opacity(model.toggleShortcutOn ? 1:0.5)} else {Text(L10n.tr("ui.2f5f1d6fbfb0")).foregroundStyle(.secondary)}
                        Button(L10n.tr(model.toggleAvailable ? "shortcut.change":"shortcut.set")){model.onEditShortcut?("toggle")}.buttonStyle(.bordered).disabled(model.listening || model.recognizing)
                        if model.toggleAvailable {Button(L10n.tr("shortcut.remove")){model.removeToggleShortcut()}.buttonStyle(.borderless).disabled(model.listening || model.recognizing)}
                        if model.toggleAvailable {Toggle("",isOn:Binding(get:{model.toggleShortcutOn},set:{model.setToggleShortcut($0)})).labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityLabel(L10n.tr("shortcut.tap"))}
                    }
                } label: { SettingLabel(L10n.tr("shortcut.tap"),symbol:"hand.tap.fill",tint:.indigo) }
            } header:{Text(L10n.tr("ui.ee2638183d3e"))} footer:{
                VStack(alignment:.leading,spacing:6){
                    FooterNote(L10n.tr("shortcut.hold.hint"))
                    FooterNote(L10n.tr("shortcut.tap.hint"))
                    FooterNote(L10n.tr("shortcut.optionAdvice"))
                }
            }
            ScreenshotShortcutSection(model:model)
        }
    }
}

// MARK: - 隐私页（三组）

struct PrivacyView: View {
    var model: SettingsModel
    @State private var confirmingClear=false

    private func openPrivacyPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 文字识别：用本机，或会把所选区域上传到哪个服务
    var ocrUploadText: String {
        let s = model.screenshotSettings
        if let provider = OCRProvider(rawValue: s.ocrEngine), s.ocrConsent[provider.rawValue] == true, OCRCredentialStore.has(provider) { return L10n.format("ocr.privacy.row.cloud", provider.title) }
        return L10n.tr("ocr.privacy.row.local")
    }

    var uploadText: String {
        if model.engine == .local { return L10n.tr("local.privacy.upload") }
        if model.engine == ASREngine.apple { return model.allowCloud ? L10n.tr("ui.35661afcc289") : L10n.tr("ui.e8fef1bc2353") }
        return model.consent ? L10n.format("ui.65792caed982", String(describing: model.engine.title)) : L10n.tr("ui.a380aa93a947")
    }

    var body: some View {
        SettingsPage {
            PrivacyPromiseSection()
            Section {
                LabeledContent {
                    HStack {
                        PermissionStatus(granted:model.micAuthorized)
                        if !model.micAuthorized {Button(L10n.tr("permission.grant")) { if TCC.micStatus() == .notDetermined {TCC.requestMic{_ in DispatchQueue.main.async{model.sync()}}}else{openPrivacyPane("Privacy_Microphone")} }.buttonStyle(.bordered).controlSize(.small)}
                    }
                } label: { SettingLabel(L10n.tr("ui.714cac30e2ff"), symbol: "mic.fill", tint: .orange) }
                LabeledContent {
                    HStack {
                        PermissionStatus(granted:model.axAuthorized)
                        if !model.axAuthorized {Button(L10n.tr("permission.grant")) { openPrivacyPane("Privacy_Accessibility") }.buttonStyle(.bordered).controlSize(.small)}
                    }
                } label: { SettingLabel(L10n.tr("ui.b8f88aeead15"), symbol: "accessibility", tint: .blue) }
                if model.engine == .apple {
                    LabeledContent {
                        HStack {PermissionStatus(granted:model.speechAuthorized);if !model.speechAuthorized {Button(L10n.tr("permission.grant")){if TCC.speechStatus() == .notDetermined {TCC.requestSpeech{_ in DispatchQueue.main.async{model.sync()}}}else{openPrivacyPane("Privacy_SpeechRecognition")}}.buttonStyle(.bordered).controlSize(.small)}}
                    } label: { SettingLabel(L10n.tr("permission.speech"), symbol: "waveform", tint: Color(nsColor:.systemGray)) }
                }
                LabeledContent {
                    HStack {PermissionStatus(granted:model.screenAuthorized);if !model.screenAuthorized {Button(L10n.tr("permission.grant")){ScreenCapturePermission.request();openPrivacyPane("Privacy_ScreenCapture");DispatchQueue.main.asyncAfter(deadline:.now()+1){model.sync()}}.buttonStyle(.bordered).controlSize(.small)}}
                } label: { SettingLabel(L10n.tr("permission.screen"), symbol: "rectangle.dashed.badge.record", tint: .purple) }
                LabeledContent {
                    HStack {PermissionStatus(granted:model.monitorAuthorized,stale:model.monitorStale);if !model.monitorAuthorized {Button(L10n.tr(model.monitorStale ? "permission.open":"permission.grant")){openPrivacyPane("Privacy_ListenEvent")}.buttonStyle(.bordered).controlSize(.small)}}
                } label: { SettingLabel(L10n.tr("permission.monitoring"), symbol: "keyboard.fill", tint: Color(nsColor:.systemGray)) }

            } header: {
                Text(L10n.tr("ui.3930c4e121a8"))
            } footer: {
                FooterNote(L10n.tr("ui.e523232f1cde"))
            }
            Section {
                LabeledContent { Text(model.primaryModelName).foregroundStyle(.secondary) } label: { SettingLabel(L10n.tr("ui.46cbcb7c5a65"), symbol: "waveform", tint: .indigo) }
                LabeledContent { Text(uploadText).foregroundStyle(.secondary).multilineTextAlignment(.trailing) } label: { SettingLabel(L10n.tr("ui.846a4b104dc0"), symbol: "arrow.up.circle.fill", tint: .blue) }
                LabeledContent { Text(ocrUploadText).foregroundStyle(.secondary).multilineTextAlignment(.trailing) } label: { SettingLabel(L10n.tr("ocr.title"), symbol: "text.viewfinder", tint: .green) }
                LabeledContent { Text(model.engine == ASREngine.apple || model.engine == .local ? L10n.tr("ui.601ded550b76") : (model.credentialsConfigured ? L10n.tr("ui.e7f43a33e34f") : L10n.tr("ui.80a57e03f071"))).foregroundStyle(.secondary) } label: { SettingLabel(L10n.tr("ui.2dfe17d754dd"), symbol: "key.fill", tint: Color(nsColor: .systemGray)) }
            } header: {
                Text(L10n.tr("ui.cdced850e983"))
            } footer: {
                VStack(alignment:.leading,spacing:6){FooterNote(L10n.tr("ui.4dc583b8a798"));Button(L10n.tr("privacy.engines")){model.tab = .engines}.buttonStyle(.link).font(.footnote)}
            }
            Section {
                LabeledContent { Button(L10n.tr("ui.bce2377283c2"),role:.destructive) { confirmingClear=true }.buttonStyle(.bordered) } label: { SettingLabel(L10n.tr("ui.0968d01e0ba5"), symbol: "text.bubble.fill", tint: .blue) }
                LabeledContent { Button(L10n.tr("ui.fcf8b4bff0df")) { NSWorkspace.shared.open(AppPaths.supportDir) }.buttonStyle(.bordered) } label: { SettingLabel(L10n.tr("ui.7dbac1c20f23"), symbol: "folder.fill", tint: .cyan) }
            } header: {
                Text(L10n.tr("ui.cb6c4f771fa9"))
            } footer: {
                FooterNote(L10n.tr("ui.8161bf42ed84"))
            }
            PrivacyControlsSection()
        }
        .confirmationDialog(L10n.tr("clear.confirm"),isPresented:$confirmingClear){Button(L10n.tr("ui.bce2377283c2"),role:.destructive){model.clear()}}
    }
}

// MARK: - 关于页

struct AboutView: View {
    @State private var showingLicense=false
    @State private var copiedFeedback=false
    private var versionLine: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return L10n.format("about.version", short, build)
    }

    var body: some View {
        SettingsPage {
            Section {
                VStack(spacing: 10) {
                    Image(nsImage: Bundle.main.url(forResource: "cadenza-logo", withExtension: "svg").flatMap(NSImage.init(contentsOf:)) ?? NSImage())
                        .resizable().frame(width: 96, height: 96)
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    VStack(spacing: 4) {
                        Text(Brand.name).font(.system(size: 26, weight: .bold))
                        Text(Brand.tagline).font(.title3).foregroundStyle(.secondary)
                    }
                    InfoPill(text: versionLine, symbol: "seal.fill")
                    Text(L10n.tr("app.description")).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .listRowBackground(HeroBackground(tint: .accentColor))
            }
            Section {
                UpdateSection()
            }
            Section {
                Button{showingLicense=true} label:{HStack{SettingLabel(L10n.tr("about.openLicense"),symbol:"doc.text.fill",tint:Color(nsColor:.systemGray));Spacer();Image(systemName:"chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)}.contentShape(Rectangle())}.buttonStyle(.plain)
                Button{
                    NSPasteboard.general.clearContents();NSPasteboard.general.setString(Brand.name+"\n"+versionLine+"\nmacOS "+ProcessInfo.processInfo.operatingSystemVersionString,forType:.string);copiedFeedback=true
                } label:{HStack{SettingLabel(L10n.tr(copiedFeedback ? "ui.8f6f8d979c98":"about.copyFeedback"),symbol:copiedFeedback ? "checkmark":"doc.on.clipboard.fill",tint:.blue);Spacer()}.contentShape(Rectangle())}.buttonStyle(.plain)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    FooterNote(L10n.format("about.license", "MIT"))
                    FooterNote(L10n.format("about.disclaimer", Brand.name))
                }
            }
        }
        .sheet(isPresented:$showingLicense){LicenseView()}
    }
}
struct LicenseView:View {
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading){Text(L10n.tr("about.openLicense")).font(.headline);ScrollView{Text(Bundle.main.url(forResource:"LICENSE",withExtension:nil).flatMap{try? String(contentsOf:$0,encoding:.utf8)} ?? "MIT License").textSelection(.enabled)};Button(L10n.tr("action.done")){dismiss()}.keyboardShortcut(.cancelAction)}.padding(24).frame(width:560,height:440)
    }
}


// MARK: - 窗口控制器桥接

extension SettingsWindowController {
    /// Replaces the hosted root view so every page re-reads its text, whatever the observation state.
    func refreshLanguage() {
        guard hostingInstalled, let model = settingsModel, let hosting = window?.contentViewController as? NSHostingController<MainSettingsView> else {
            Log.write("language-refresh settings-window-hosted=false")
            return
        }
        Log.write("language-refresh settings-window-hosted=true selected=\(L10n.language)")
        model.languageRevision += 1
        hosting.rootView = MainSettingsView(model: model)
    }
    func showSwift(_ tab: MainTab? = nil) {
        guard let store = configStore, let pl = pipeline else { return }
        if window == nil { build() } // 仅创建窗口外壳；旧 AppKit 页面代码保留供自检夹具
        AppearanceController.apply(store.config.appearanceMode)
        // Plain system chrome: the standard window background and a unified title bar that shows the current page.
        window?.backgroundColor = .windowBackgroundColor
        window?.titlebarAppearsTransparent = false
        window?.toolbarStyle = .unified
        if !hostingInstalled {
            let model = SettingsModel(store: store, pipeline: pl)
            model.onSettingsChanged = { [weak self] in self?.onConfigurationChanged?() }
            model.onEditShortcut = { [weak self] mode in self?.editShortcut(mode:mode) }
            model.onStartScreenshot = { (NSApp.delegate as? AppDelegate)?.startScreenshot() }
            model.onScreenshotRecording = { (NSApp.delegate as? AppDelegate)?.setShortcutRecordingPaused($0) }
            model.localAPI = (NSApp.delegate as? AppDelegate)?.localAPI
            settingsModel = model
            // NSHostingController（非裸 NSHostingView）：自动处理标题栏安全区，内容不被工具栏遮挡
            let hosting = NSHostingController(rootView: MainSettingsView(model:model))
            window?.contentViewController = hosting
            window?.setContentSize(MainWindowLayout.defaultSize)
            window?.contentMinSize = MainWindowLayout.minimumSize
            window?.center()
            hostingInstalled = true
            Log.write("main-window swiftui-hosting installed (\(Int(MainWindowLayout.defaultSize.width))x\(Int(MainWindowLayout.defaultSize.height)) split view, controller)")
        }
        if let tab { settingsModel?.tab = tab }
        settingsModel?.sync()
        let opening=window?.isVisible != true
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if opening {
            window?.initialFirstResponder=nil;window?.makeFirstResponder(nil)
            // Remove automatic toolbar focus, while retaining focus rings after keyboard navigation.
            DispatchQueue.main.async { [weak self] in
                guard let window=self?.window,window.firstResponder is NSButton else{return}
                window.makeFirstResponder(nil)
            }
        }
    }

}

struct PermissionStatus:View {
    let granted:Bool
    var stale=false
    var body:some View {
        let tint:Color = stale ? .orange:(granted ? .green:.orange)
        Label(L10n.tr(stale ? "permission.stale":(granted ? "permission.granted":"permission.denied")),systemImage:stale ? "exclamationmark.triangle.fill":(granted ? "checkmark.circle.fill":"exclamationmark.circle.fill"))
            .font(.callout.weight(.medium)).foregroundStyle(tint)
            .padding(.horizontal,8).padding(.vertical,2.5).background(tint.opacity(0.12),in:Capsule())
    }
}
