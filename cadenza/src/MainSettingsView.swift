import Combine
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
    var icon: String { switch self { case .input: "mic.fill"; case .engines: "waveform"; case .ocr: "text.viewfinder"; case .aiModels: "square.stack.3d.up.fill"; case .translate: "character.bubble.fill"; case .shortcuts: "keyboard.fill"; case .hardware: "av.remote.fill"; case .vocabulary: "character.book.closed.fill"; case .general: "gearshape.fill"; case .privacy: "hand.raised.fill"; case .developer: "curlybraces"; case .about: "info" } }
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
    /// The languages a local model has to cover for the recognition in use; empty when none takes part.
    var localModelLanguages: [String] = []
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

    /// AppKit can request a refresh on resize, activation or focus change. After preview setup,
    /// keep all those events from replacing the fixture with an empty pipeline and denied permissions.
    @ObservationIgnored private var previewFixturePinned = false
    func pinPreviewFixture() { if previewReadOnly { previewFixturePinned = true } }

    private func refresh(reusingProbes: Bool) {
        guard !previewFixturePinned, let store else { return }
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
        put(\.localModelLanguages, RecognitionLanguage.localModelLanguages(cfg))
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
            let route = LocalEnginePresentation(model: self)
            return L10n.format("mode.local", route.primary?.conciseName ?? L10n.tr("local.primary.unavailable"))
        default:
            let ready = LocalModelCenter.shared.installedEntries.filter { LocalModelCatalog.usable($0) }
            // The fallback is announced only when a model would really take over for this service and its language.
            _ = (localModelLanguages, localSettings)
            let covered = store.map { RecognitionLanguage.hasLocalModel($0.config, ready: ready) } ?? false
            return L10n.format(covered ? "mode.cloud.fallback" : "mode.cloud", engine.title)
        }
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
    func setRecognitionLocale(_ identifier: String) {
        guard !identifier.isEmpty, identifier != recognitionLocale else { return }
        persist { c in
            c.recognitionLocale = identifier
            if c.iflytekLanguage != "auto" {
                if identifier.hasPrefix("en-") { c.iflytekLanguage = "en_us" } else if identifier.hasPrefix("zh-") { c.iflytekLanguage = "zh_cn" }
            }
        }
    }
    /// The languages left without a local model although some are installed. Read from the settings as they are, so it
    /// holds however they came about: this page, a service's own form, another recognizer taken up, or an earlier run.
    func uncoveredLanguages(ready: [LocalModelEntry], supported: Bool = LocalTranscriberLoader.supported) -> [String] {
        // Reading these makes the page follow them; the answer itself comes from the saved configuration.
        let languages = localModelLanguages
        _ = (engine, localSettings)
        guard let config = store?.config, RecognitionLanguage.lacksLocalModel(config, ready: ready, supported: supported) else { return [] }
        return languages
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
    @Environment(\.colorScheme) private var scheme

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let colors = SettingsSidebarColors(scheme: scheme, contrast: contrast)
        NavigationSplitView {
            List(selection: Binding<MainTab?>(get: { model.tab }, set: { if let tab = $0 { model.tab = tab } })) {
                ForEach(MainTabSection.visible(showDeveloper: model.showDeveloper)) { section in
                    Section {
                        ForEach(section.tabs) { tab in
                            let selected = model.tab == tab
                            HStack(spacing: 6) {
                                SidebarBadge(symbol: tab.icon, tint: tab.tint)
                                Text(tab == .ocr ? L10n.tr("sidebar.ocr") : tab.title)
                                    .font(.system(size: 13, weight: selected ? .bold : .semibold))
                                    .lineLimit(1).allowsTightening(true).minimumScaleFactor(0.88)
                                    .accessibilityLabel(tab.title).help(tab.title)
                                    .foregroundStyle(colors.label(selected: selected))
                                Spacer(minLength: 0)
                                // A native list badge interferes with row selection.
                                if tab == .about, let update = UpdateChecker.shared.available {
                                    Text("●").foregroundStyle(selected ? Color.white : PlushTheme.shared.skin.accent)
                                        .accessibilityLabel(L10n.format("update.available", update.version))
                                }
                            }
                            .contentShape(Rectangle())
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(PlushTheme.shared.skin.selection)
                                        .padding(.horizontal, -5).padding(.vertical, -3)
                                        .background(SidebarSelectionStyle())
                                        .allowsHitTesting(false)
                                }
                            }
                            .tag(tab)
                        }
                    } header: {
                        Text(section.group.title).font(.callout.weight(.bold))
                            .foregroundStyle(colors.heading)
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background(colors.background)
            .navigationSplitViewColumnWidth(min: 180, ideal: 204, max: 255)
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
        .tint(PlushTheme.shared.skin.accent)
        .accentColor(PlushTheme.shared.skin.accent)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                InputPanel {
                    ReadinessBanner(model: model)
                    if !model.recognizing || model.hasResult { TryCard(model: model) }
                }
                TextPolishSection(model: model)
                TextRefineSection(model: model)
            }
            .frame(maxWidth: SettingsMetrics.maxContentWidth)
            .padding(SettingsMetrics.pageMargin)
            .frame(maxWidth: .infinity)
        }
        .background(PlushTheme.shared.skin.ground)
        .font(.body.weight(.medium))
        .toggleStyle(.switch)
        .onExitCommand { if model.listening { model.cancelTry() } }
        .onReceive(timer) { _ in
            guard !model.previewReadOnly else { return }
            model.tick()
            model.poll()
        }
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

/// Give the three input groups the same surface. The controls keep their native labels and focus behavior.
struct InputPanel<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title {
                Text(title).font(.system(size: 14, weight: .bold)).padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 16) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(SettingsSurface())
        }
    }
}

/// A narrow window or long translation can move the menu below its label.
struct InputMenu<Content: View>: View {
    let title: String
    let symbol: String
    var caption: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                SettingLabel(title, caption: caption, symbol: symbol)
                Spacer(minLength: 0)
                content.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                SettingLabel(title, caption: caption, symbol: symbol)
                content
            }
        }
        .labelsHidden()
    }
}

/// Rule-based tidying of the recognized text: no model, no network, nothing leaves this Mac.
struct TextPolishSection: View {
    @Bindable var model: SettingsModel
    var body: some View {
        InputPanel(title: L10n.tr("polish.header")) {
            InputMenu(title: L10n.tr("polish.level"), symbol: "pencil",
                      caption: L10n.tr("polish.hint." + model.polish.level.rawValue)) {
                Picker(L10n.tr("polish.level"), selection: Binding(get: { model.polish.level }, set: { value in model.persist { $0.polish.level = value } })) {
                    Text(L10n.tr("polish.level.off")).tag(TextPolishLevel.off)
                    Text(L10n.tr("polish.level.standard")).tag(TextPolishLevel.standard)
                    Text(L10n.tr("polish.level.thorough")).tag(TextPolishLevel.thorough)
                }.neutralMenu()
            }
            Toggle(isOn: Binding(get: { model.polish.paragraphs }, set: { value in model.persist { $0.polish.paragraphs = value } })) {
                SettingLabel(L10n.tr("polish.paragraphs"), caption: L10n.tr("polish.paragraphs.hint"), symbol: "text.alignleft")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
struct SummaryRow:View {
    let title:String,value:String
    var action:()->Void
    var body:some View {
        Button(action:action){HStack{Text(title);Spacer();Text(value).foregroundStyle(.secondary);Image(systemName:"chevron.right").font(.caption)}}.buttonStyle(.plain)
    }
}
/// Observe audio samples here so the banner doesn't recheck installed models at the meter rate.
private struct SettingsRecordingMeter: View {
    let model: SettingsModel
    var body: some View { LiveRecordingIndicator(level: model.level) }
}

/// The recording control stays mounted throughout the hold gesture, including state transitions.
struct ReadinessBanner: View {
    var model: SettingsModel
    var issue: SettingsReadiness {
        SettingsReadiness.evaluate(microphone: model.micAuthorized, speech: model.speechAuthorized, accessibility: model.axAuthorized,
            monitoring: model.monitorAuthorized, configured: model.credentialsConfigured,
            consent: model.engine == .apple || model.engine == .local || model.consent, engineAvailable: model.engineAvailable,
            shortcutEnabled: model.shortcutEnabled, systemEngine: model.engine == .apple)
    }
    private var hintFormat: String {
        model.holdShortcutOn && model.toggleShortcutOn ? "menu.hint.both" : model.toggleShortcutOn ? "menu.hint.toggle" : "menu.hint.hold"
    }
    private var keys: [String] {
        (model.holdShortcutOn ? [model.holdBinding] : []) + (model.toggleShortcutOn ? [model.toggleBinding] : [])
    }
    private func resolve() {
        model.tab = issue == .credentials || issue == .consent || issue == .unavailable ? .engines : issue == .shortcut ? .shortcuts : .privacy
    }

    @ViewBuilder private var instructions: some View {
        if model.listening {
            HStack {
                Text(L10n.tr("menu.state.recording")).font(.title3.bold())
                Text(Duration.seconds(max(0, Int(model.elapsed))).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            SettingsRecordingMeter(model: model)
        } else if model.recognizing {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(L10n.tr("ui.09f0210af5ea")).font(.title3.bold())
            }
        } else if issue == .ready {
            HStack(spacing: 7) {
                Circle().fill(.green).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(L10n.tr("menu.state.ready")).font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
            }
            if !keys.isEmpty {
                ViewThatFits(in: .horizontal) {
                    KeyHint(format: L10n.tr(hintFormat), keys: keys, size: 13).fixedSize()
                    Text(model.holdShortcutOn && model.toggleShortcutOn
                        ? L10n.format("menu.hint.both", model.holdBinding, model.toggleBinding)
                        : L10n.format(hintFormat, keys.first ?? ""))
                        .font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            Label(L10n.tr("ready." + issue.rawValue), systemImage: "exclamationmark.triangle.fill")
                .font(.headline).fixedSize(horizontal: false, vertical: true)
            Button(L10n.tr("ready.action"), action: resolve).buttonStyle(.borderedProminent)
        }
    }

    private func routeButton(_ route: LocalEnginePresentation) -> some View {
        let name = model.engine == .local ? route.primary?.conciseName ?? L10n.tr("local.primary.unavailable") : model.engine.title
        return Button { model.tab = .engines } label: {
            HStack(spacing: 7) {
                SettingsGlyph(symbol: "waveform", size: 22)
                Text(name).font(.callout.weight(.semibold)).lineLimit(2).truncationMode(.middle)
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.quaternary.opacity(0.65), in: Capsule())
        }.buttonStyle(.plain).help(L10n.tr("ui.8545bbfc5af9"))
        .accessibilityLabel(L10n.tr("ui.8545bbfc5af9") + " " + name)
        .disabled(model.listening || model.recognizing)
    }

    var body: some View {
        let route = LocalEnginePresentation(model: model)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                HoldToTalkButton(model: model)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 7) { instructions }.fixedSize()
                        Spacer(minLength: 4)
                        routeButton(route).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        instructions
                        routeButton(route)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Keep the result selectable and readable, even when a failed session left a previous result.
struct TryCard: View {
    @Bindable var model: SettingsModel
    @State private var confirmingClear = false
    @State private var expanded = false
    private var busy: Bool { model.listening || model.recognizing }

    @ViewBuilder private var actions: some View {
        if model.pipeline?.canViewOriginalTranscript == true {
            Button(L10n.tr("result.original.view")) { model.showingOriginalResult = true }
                .buttonStyle(.link).font(.callout.weight(.semibold))
        }
        Button { model.copy() } label: {
            Label(L10n.tr(model.copied ? "action.copied" : "action.copy"), systemImage: model.copied ? "checkmark" : "doc.on.doc.fill")
                .labelStyle(.iconOnly).frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless).help(L10n.tr(model.copied ? "ui.8f6f8d979c98" : "ui.b93a1c638ab1"))
        Button(role: .destructive) { confirmingClear = true } label: {
            Label(L10n.tr("ui.1ef3de06b32e"), systemImage: "trash.fill").labelStyle(.iconOnly).frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless).help(L10n.tr("ui.dcb16807cb57"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.hasResult {
                HStack(spacing: 10) {
                    Text(L10n.tr("ui37.input.recent")).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    if !busy { actions }
                }
                Text(model.resultText).font(.system(size: 15, weight: .medium)).lineSpacing(3)
                    .textSelection(.enabled).lineLimit(expanded ? nil : 5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.resultText.count > 75 || model.resultText.contains("\n") {
                    Button(L10n.tr(expanded ? "settings.showLess" : "settings.learnMore")) { expanded.toggle() }
                        .buttonStyle(.link).font(.callout)
                }
            } else if model.listening || (!busy && !model.lastIsError) {
                Text(L10n.tr(model.listening ? "ui37.input.cancel" : "trial.empty.result"))
                    .font(.body.weight(.medium)).foregroundStyle(.secondary)
            }
            if model.lastIsError && !busy { Callout(.warning, model.lastMessage) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12).padding(.horizontal, 14)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.63), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: model.resultText) { _, _ in expanded = false }
        .confirmationDialog(L10n.tr("clear.confirm"), isPresented: $confirmingClear) {
            Button(L10n.tr("ui.bce2377283c2"), role: .destructive) { model.clear() }
        }
    }
}

struct HoldToTalkButton: View {
    @Bindable var model: SettingsModel
    @State private var pressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let active = model.listening || pressed
        SettingsGlyph(symbol: "mic.fill", size: 54)
            .frame(width: 72, height: 72)
            .background(Circle().fill(active ? Color.red.opacity(0.17) : PlushTheme.shared.skin.accent.opacity(0.105)))
            .background(Circle().fill(Color(nsColor: .controlBackgroundColor)).shadow(color: .black.opacity(0.15), radius: 4, y: 3))
            .overlay(Circle().strokeBorder(active ? Color.red : contrast == .increased ? .primary : .clear, lineWidth: 2))
            .scaleEffect(active && !reduceMotion ? 0.95 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: active)
            .opacity(model.recognizing ? 0.55 : 1)
            .contentShape(Circle())
            .help(L10n.tr(active ? "ui.8832416c4895" : "ui.e4947a64758a"))
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(false)
            .accessibilityLabel(L10n.tr("ui.e4947a64758a"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                guard !model.recognizing else { return }
                if model.listening { model.holdEnd() } else { model.holdStart() }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed, !model.recognizing, !model.listening else { return }
                    pressed = true
                    model.holdStart()
                }
                .onEnded { _ in
                    guard pressed else { return }
                    pressed = false
                    model.holdEnd()
                })
    }
}

struct VoiceLevelBar: View {
    var level: Float
    var color: Color = PlushTheme.shared.skin.accent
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

struct EngineInUseLabel: View {
    var body: some View {
        Label(L10n.tr("engine.card.inuse"), systemImage: "checkmark.circle.fill")
            .font(.callout.weight(.medium)).foregroundStyle(.tint)
    }
}

/// Selecting a service and changing its credentials are separate actions.
private struct EngineRow: View {
    var symbol: String = "waveform"
    let title: String
    let subtitle: String
    let active: Bool
    let actionTitle: String
    let action: () -> Void
    var onConfigure: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            RowIcon(symbol: symbol, tint: active ? .accentColor : .secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(subtitle).font(.footnote.weight(.medium)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if active { EngineInUseLabel() }
            else { Button(actionTitle, action: action).buttonStyle(.bordered) }
            if let onConfigure {
                Button(action: onConfigure) { Label(L10n.tr("engine.configure"), systemImage: "gearshape").labelStyle(.iconOnly) }
                    .buttonStyle(.borderless).help(L10n.tr("engine.configure"))
            }
        }
        .padding(.vertical, 3)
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

    /// Surface the current setup first, then installed alternatives in catalogue order.
    /// Small historical tests should not set an absolute ranking for every voice.
    private func localEntries(_ route: LocalEnginePresentation) -> (entries: [LocalModelEntry], installed: Int) {
        let all = center.entries.filter { !LocalModelCatalog.isOCR($0) }
        let installed = Set(all.compactMap { entry -> String? in
            if case .installed = center.state(entry.id) { return entry.id }
            return nil
        })
        func group(_ entry: LocalModelEntry) -> Int {
            if route.primary?.id == entry.id { return 0 }
            return installed.contains(entry.id) ? 1 : 2
        }
        return (all.sorted { group($0) < group($1) }, installed.count)
    }

    private var cloudEngines: [ASREngine] {
        ASREngine.allCases.filter { $0 != .apple && $0 != .local }.sorted { $0 == model.engine && $1 != model.engine }
    }
    private var visibleTabs: [EngineTab] { model.localOnlyOn ? [.local] : EngineTab.allCases }
    private var readyEntries: [LocalModelEntry] { center.installedEntries.filter { LocalModelCatalog.usable($0) } }

    private func currentEngine(_ route: LocalEnginePresentation) -> some View {
        let name = model.engine == .local ? (route.primary?.conciseName ?? L10n.tr("local.primary.unavailable")) : model.engine.title
        return Section {
            HStack(alignment: .center, spacing: 12) {
                RowIcon(symbol: "waveform", tint: .accentColor, size: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.tr("engine.current")).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    Text(name).font(.system(size: 16, weight: .semibold))
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 5)
            Toggle(isOn: Binding(get: { model.localOnlyOn }, set: { model.setLocalOnly($0); model.onSettingsChanged?() })) {
                SettingLabel(L10n.tr("localonly.toggle"), caption: L10n.tr("localonly.footer"), symbol: "lock.shield.fill", tint: .secondary)
            }
            if !model.localOnlyMessage.isEmpty { Callout(.warning, model.localOnlyMessage) }
            let uncovered = model.uncoveredLanguages(ready: readyEntries)
            if !uncovered.isEmpty { Callout(.warning, L10n.format("engine.localModel.uncovered", RecognitionLanguage.names(uncovered, interfaceLanguage: L10n.language))) }
        }
    }

    private func modelList(_ route: LocalEnginePresentation) -> some View {
        let (entries, installed) = localEntries(route)
        return Section {
            ForEach(entries) { entry in
                LocalModelRow(entry: entry, center: center, model: model, route: route, askDelete: { deleting = entry })
            }
            if !LocalTranscriberLoader.supported { Callout(.warning, L10n.tr("local.err.unsupportedBuild")) }
            if model.pendingLocalActivation && model.engine != .local {
                Label(L10n.tr("local.pending"), systemImage: "arrow.down.circle").font(.callout).foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                Text(L10n.tr("local.models.header"))
                Spacer()
                Text(L10n.format("ui37.models.count", installed, entries.count)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
        } footer: {
            if entries.contains(where: { $0.profile != nil }) { FooterNote(L10n.tr("local.profile.footnote")) }
        }
    }

    var body: some View {
        let route = LocalEnginePresentation(model: model, center: center)
        SettingsPage {
            currentEngine(route)

            if visibleTabs.count > 1 {
                Section {
                    Picker(L10n.tr("mode.header"), selection: $tab) { ForEach(visibleTabs) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
                }
            }

            switch tab {
            case .local:
                modelList(route)
                if !model.compareCandidates.isEmpty {
                    Section {
                        HStack {
                            SettingLabel(L10n.tr("compare.entry.title"), caption: L10n.tr(model.compareCandidates.count > 1 ? "compare.entry.sub" : "compare.entry.subOne"), symbol: "chart.bar.fill", tint: .accentColor)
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
                        EngineRow(symbol: "cloud.fill", title: engine.title, subtitle: L10n.tr(engine.configured ? "engine.configured" : "engine.notConfigured"), active: model.engine == engine,
                                  actionTitle: L10n.tr(engine.configured ? "engine.use" : "engine.configure"),
                                  action: { model.selectEngine(engine) }, onConfigure: { model.openEngineSettings(engine) })
                    }
                } header: { Text(L10n.tr("engine.section.cloud")) }
                LocalFallbackSection(model: model)
            case .system:
                Section {
                    EngineRow(symbol: "laptopcomputer", title: L10n.tr("engine.system.title"), subtitle: L10n.tr("engine.system.sub"), active: model.engine == .apple,
                              actionTitle: L10n.tr("engine.use"), action: { model.chooseScope(.system); model.onSettingsChanged?() })
                    Picker(selection: Binding(get: { model.recognitionLocale }, set: { model.setRecognitionLocale($0) })) {
                        ForEach(RecognitionLanguage.options(current: model.recognitionLocale, supported: RecognitionLanguage.systemSupported, interfaceLanguage: L10n.language), id: \.id) { Text($0.name).tag($0.id) }
                    } label: { SettingLabel(L10n.tr("engine.recognitionLanguage"), symbol: "character.bubble.fill", tint: .secondary) }
                    .neutralMenu().disabled(model.listening || model.recognizing)
                    if model.engine == .apple {
                        Toggle(isOn: Binding(get: { model.allowCloud }, set: { value in model.persist { $0.allowCloudRecognition = value } })) { SettingLabel(L10n.tr("engine.appleCloud"), symbol: "icloud.fill", tint: .secondary) }
                    }
                } header: { Text(L10n.tr("engine.section.system")) } footer: { FooterNote(L10n.tr("engine.recognitionLanguage.hint")) }
            }
        }
        .onAppear { tab = model.requestedEngineTab ?? EngineTab(scope: model.scope); model.requestedEngineTab = nil; if !visibleTabs.contains(tab) { tab = .local } }
        .onChange(of: model.scope) { _, scope in tab = EngineTab(scope: scope) }
        .onChange(of: model.requestedEngineTab) { _, requested in if let requested { tab = requested; model.requestedEngineTab = nil } }
        .onChange(of: model.localOnlyOn) { _, _ in if !visibleTabs.contains(tab) { tab = .local } }
        .onChange(of: readyEntries.map(\.id)) { _, _ in model.activatePendingLocal(ready: readyEntries) }
        .confirmationDialog(L10n.format("local.delete.title", deleting?.conciseName ?? ""), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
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
                Button{model.tab = .aiModels} label:{HStack{SettingLabel(L10n.tr("translate.models"),symbol:"square.stack.3d.up.fill");Spacer();Image(systemName:"chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)}.contentShape(Rectangle())}.buttonStyle(.plain)
            } footer:{FooterNote(L10n.tr("translate.models.hint"))}
        }
    }
}

/// Keep long key combinations and localized actions accessible at the minimum window width.
private struct ShortcutModeRow: View {
    @Bindable var model: SettingsModel
    let hold: Bool
    private var assigned: Bool { hold || model.toggleAvailable }
    private var enabled: Bool { hold ? model.holdShortcutOn : model.toggleShortcutOn }
    private var title: String { L10n.tr(hold ? "shortcut.hold" : "shortcut.tap") }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if assigned {
                    Toggle(title, isOn: Binding(get: { enabled }, set: {
                        if hold { model.setHoldShortcut($0) } else { model.setToggleShortcut($0) }
                    })).labelsHidden().toggleStyle(.switch)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack { binding; Spacer(minLength: 14); controls }.fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) { binding; controls }
            }
            Text(L10n.tr(hold ? "shortcut.hold.hint" : "shortcut.tap.hint"))
                .font(.callout.weight(.medium)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 7)
        .disabled(model.listening || model.recognizing)
    }
    @ViewBuilder private var binding: some View {
        if assigned { KeyCap(hold ? model.holdBinding : model.toggleBinding, size: 13).opacity(enabled ? 1 : 0.65) }
        else { Text(L10n.tr("shortcut.notSet")).foregroundStyle(.secondary) }
    }
    private var controls: some View {
        HStack(spacing: 12) {
            Button(L10n.tr(assigned ? "shortcut.change" : "shortcut.set")) { model.onEditShortcut?(hold ? "hold" : "toggle") }
                .buttonStyle(.bordered)
            if !hold && assigned {
                Button(L10n.tr("shortcut.remove")) { model.removeToggleShortcut() }.buttonStyle(.borderless)
            }
        }.fixedSize()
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
                ShortcutModeRow(model: model, hold: true)
                ShortcutModeRow(model: model, hold: false)
            } footer: { FooterNote(L10n.tr("shortcut.optionAdvice")) }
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
        if model.localOnlyOn { return L10n.tr("ocr.privacy.row.local") }
        let s = model.screenshotSettings
        if s.ocrEngine == ShotService.visionID, !s.translation.imagePermission.isEmpty,
           s.translation.permission(model.llmProfiles, image: true) == s.translation.imagePermission,
           let p = model.llmProfiles.first(where: { $0.id == s.translation.visionProfile }), !p.isLocal,
           LLMPresets.preset(p.preset)?.needsKey == false || KeychainStore.present(p.keyName) {
            return L10n.format("ocr.privacy.row.cloud", p.name)
        }
        if let provider = OCRProvider(rawValue: s.ocrEngine), s.ocrConsent[provider.rawValue] == true, OCRCredentialStore.has(provider) { return L10n.format("ocr.privacy.row.cloud", provider.title) }
        return L10n.tr("ocr.privacy.row.local")
    }

    private var uploadText: String {
        if model.engine == .local { return L10n.tr("local.privacy.upload") }
        if model.engine == ASREngine.apple { return model.allowCloud ? L10n.tr("ui.35661afcc289") : L10n.tr("ui.e8fef1bc2353") }
        return model.consent ? L10n.format("ui.65792caed982", String(describing: model.engine.title)) : L10n.tr("ui.a380aa93a947")
    }

    var body: some View {
        SettingsPage {
            let route = LocalEnginePresentation(model: model)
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
                        if !model.axAuthorized {Button(L10n.tr("permission.grant")) { PermissionGuide.shared.grant(.accessibility) }.buttonStyle(.bordered).controlSize(.small)}
                    }
                } label: { SettingLabel(L10n.tr("ui.b8f88aeead15"), symbol: "accessibility", tint: .blue) }
                if model.engine == .apple {
                    LabeledContent {
                        HStack {PermissionStatus(granted:model.speechAuthorized);if !model.speechAuthorized {Button(L10n.tr("permission.grant")){if TCC.speechStatus() == .notDetermined {TCC.requestSpeech{_ in DispatchQueue.main.async{model.sync()}}}else{openPrivacyPane("Privacy_SpeechRecognition")}}.buttonStyle(.bordered).controlSize(.small)}}
                    } label: { SettingLabel(L10n.tr("permission.speech"), symbol: "waveform", tint: Color(nsColor:.systemGray)) }
                }
                LabeledContent {
                    HStack {PermissionStatus(granted:model.screenAuthorized);if !model.screenAuthorized {Button(L10n.tr("permission.grant")){PermissionGuide.shared.grant(.screenRecording)}.buttonStyle(.bordered).controlSize(.small)}}
                } label: { SettingLabel(L10n.tr("permission.screen"), symbol: "rectangle.dashed.badge.record", tint: .purple) }
                LabeledContent {
                    HStack {PermissionStatus(granted:model.monitorAuthorized,stale:model.monitorStale);if !model.monitorAuthorized {Button(L10n.tr(model.monitorStale ? "permission.open":"permission.grant")){PermissionGuide.shared.grant(.inputMonitoring)}.buttonStyle(.bordered).controlSize(.small)}}
                } label: { SettingLabel(L10n.tr("permission.monitoring"), symbol: "keyboard.fill", tint: Color(nsColor:.systemGray)) }

            } header: {
                Text(L10n.tr("ui.3930c4e121a8"))
            } footer: {
                FooterNote(L10n.tr("ui.e523232f1cde"))
            }
            Section {
                LabeledContent { Text(model.engine == .local ? route.primaryLabel : model.engine.title).foregroundStyle(.secondary) } label: { SettingLabel(L10n.tr("ui.46cbcb7c5a65"), symbol: "waveform", tint: .indigo) }
                LabeledContent { Text(uploadText).foregroundStyle(.secondary).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true) } label: { SettingLabel(L10n.tr("ui.846a4b104dc0"), symbol: "arrow.up.circle.fill", tint: .blue) }
                LabeledContent { Text(ocrUploadText).foregroundStyle(.secondary).multilineTextAlignment(.trailing) } label: { SettingLabel(L10n.tr("ocr.title"), symbol: "text.viewfinder", tint: .green) }
                let credentials = model.credentialsConfigured
                let needsCredentials = model.engine != .apple && model.engine != .local
                LabeledContent {
                    Text(L10n.tr(needsCredentials ? (credentials ? "ui.e7f43a33e34f" : "ui.80a57e03f071") : "ui.601ded550b76"))
                        .foregroundStyle(.secondary)
                } label: { SettingLabel(L10n.tr("ui.2dfe17d754dd"), symbol: "key.fill") }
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
            PrivacyControlsSection(model: model)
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
        // Plain system chrome: the standard window background and a unified title bar that shows the app name.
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
        if !QuietWindows.wanted { NSApp.activate(ignoringOtherApps: true) }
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
