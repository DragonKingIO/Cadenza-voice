import SwiftUI
import AppKit
import AVFoundation
import Speech

// First-run wizard: language, privacy and terms, permissions, recognition method, a short trial.
// Existing users who have not accepted the current privacy notice and terms see only the privacy step.

enum OnboardingStep: Int, CaseIterable { case welcome, privacy, permissions, method, ready }

@Observable
final class OnboardingModel {
    let store: ConfigStore
    weak var pipeline: VoicePipeline?
    let settings: SettingsModel
    let steps: [OnboardingStep]
    var step: OnboardingStep
    var termsChecked = TermsAcceptance.accepted
    var mic = false
    var speech = false
    var accessibility = false
    var monitoring = false
    var screen = false
    /// Permissions whose System Settings entry is left over from another build.
    var stale: Set<GuidedPermission> = []
    let location = LaunchLocation.current
    var languageRevision = 0
    var trialActive = false
    var trialSessionID: UUID?
    var trialText = ""
    var holdTitle = ""
    var bindingText = ""
    var engineReady = false
    var languageBlocks = false
    /// Asked once, when the guide first needs it: asking takes a recognizer for every language.
    var deviceLanguages: [String] = []
    var busy = false
    var onSettings: () -> Void = {}
    var onDone: () -> Void = {}
    var onConfigurationChanged: () -> Void = {}
    private var languageObserver: NSObjectProtocol?

    init(store: ConfigStore, pipeline: VoicePipeline, termsOnly: Bool) {
        self.store = store; self.pipeline = pipeline
        settings = SettingsModel(store: store, pipeline: pipeline)
        steps = termsOnly ? [.privacy] : OnboardingStep.allCases
        step = steps[0]
        languageObserver = NotificationCenter.default.addObserver(forName: .appLanguageChanged, object: nil, queue: .main) { [weak self] _ in self?.languageRevision += 1; self?.refresh() }
        refresh()
    }

    var index: Int { steps.firstIndex(of: step) ?? 0 }
    var isLast: Bool { index == steps.count - 1 }
    var engine: ASREngine { ASREngine(rawValue: store.config.engine) ?? .apple }

    /// Whether the current step lets the user move on.
    var canContinue: Bool {
        if busy { return false }
        switch step {
        case .welcome: return true
        case .privacy: return termsChecked
        case .permissions: return mic && (engine != .apple || speech)
        case .method: return engineReady
        case .ready: return true
        }
    }

    func refresh() {
        guard let pipeline = pipeline else { return }
        let c = store.config
        settings.sync()
        mic = HoldNativeEngine.micAuthorized(); speech = HoldNativeEngine.speechAuthorized()
        let entries = Dictionary(uniqueKeysWithValues: GuidedPermission.allCases.map { ($0, PermissionGuide.read($0).entry) })
        accessibility = entries[.accessibility] == .granted; monitoring = entries[.inputMonitoring] == .granted; screen = entries[.screenRecording] == .granted
        stale = Set(entries.filter { $0.value == .stale }.keys)
        let onDevice = SFSpeechRecognizer(locale: Locale(identifier: c.recognitionLocale))?.supportsOnDeviceRecognition == true
        let deviceReady = onDevice || c.allowCloudRecognition
        languageBlocks = RecognitionLanguage.blocksBuiltIn(engine: c.engine, mic: mic, speech: speech, onDevice: onDevice, allowCloud: c.allowCloudRecognition)
        if languageBlocks && deviceLanguages.isEmpty { deviceLanguages = RecognitionLanguage.onDevice(RecognitionLanguage.systemSupported) }
        let current = ASREngine(rawValue: c.engine) ?? .apple
        engineReady = EngineReadiness.ready(engine: c.engine, mic: mic, speech: speech, local: deviceReady, cloud: c.allowCloudRecognition, credentials: current.configured, consent: c.options(current).consent)
        busy = pipeline.hasActiveSession && pipeline.session?.id != trialSessionID
        bindingText = L10n.tr("ui.16f89c29238b") + HotkeySpecDisplay.string(c.trigger) + L10n.tr("ui.127c959d39e5") + (c.toggleTrigger.map(HotkeySpecDisplay.string) ?? L10n.tr("ui.2f5f1d6fbfb0"))
        holdTitle = c.primaryIsToggle ? (pipeline.session?.state == .voiceStarted ? L10n.tr("ui.7c28416dc186") : L10n.tr("ui.830bde5107c5")) : L10n.tr("ui.1ac211466803")
        let placeholder = L10n.tr("ui.1b7d4a33e2fa")
        trialText = trialActive ? (pipeline.lastTranscript ?? (pipeline.lastResult == "—" ? placeholder : pipeline.lastResult)) : placeholder
    }

    func next() {
        guard canContinue, pipeline?.hasActiveSession != true else { return }
        if step == .privacy { TermsAcceptance.accept() }
        if isLast { finish(); return }
        step = steps[index + 1]; refresh()
    }
    func back() {
        guard index > 0, pipeline?.hasActiveSession != true else { return }
        step = steps[index - 1]; refresh()
    }
    func finish() { onDone() }

    // Permissions
    func requestPermissions() { HoldNativeEngine.requestRequired(engine: store.config.engine) { [weak self] _ in self?.refresh() } }
    func openPrivacyPane(_ suffix: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + suffix) { NSWorkspace.shared.open(url) }
    }
    func grantMic() { TCC.micStatus() == .notDetermined ? requestPermissions() : openPrivacyPane("Privacy_Microphone") }
    func grantSpeech() { TCC.speechStatus() == .notDetermined ? requestPermissions() : openPrivacyPane("Privacy_SpeechRecognition") }
    func grantAccessibility() { PermissionGuide.shared.grant(.accessibility) }
    func grantMonitoring() { PermissionGuide.shared.grant(.inputMonitoring) }
    func grantScreen() { PermissionGuide.shared.grant(.screenRecording) }

    // Trial recording (window button only; text stays in this window)
    func markTrialStarted() { trialActive = true; trialSessionID = nil; pipeline?.clearTranscript() }
    func captureTrialSession() { trialSessionID = pipeline?.session?.id }
    func pressStart() {
        guard !store.config.primaryIsToggle else { return }
        markTrialStarted(); pipeline?.holdStarted(source: .button); captureTrialSession()
    }
    func pressEnd() {
        if store.config.primaryIsToggle {
            if pipeline?.hasActiveSession != true { markTrialStarted() }
            pipeline?.togglePressed(localOnly: true); captureTrialSession()
        } else { pipeline?.holdEnded() }
    }
    func cancelTrial() {
        if let id = trialSessionID, pipeline?.session?.id == id { pipeline?.forceEnd(reason: L10n.tr("ui.590d325d934e")) }
        trialActive = false; trialSessionID = nil; refresh()
    }
    var trialRunning: Bool { pipeline?.session?.id == trialSessionID && pipeline?.hasActiveSession == true }
    var canTry: Bool { engineReady && (pipeline?.hasActiveSession != true || trialRunning) }
}

// MARK: - Views

struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    @State private var shown: LegalDocument?
    @State private var language = AppLanguage.current
    @State private var weeklyUpdateCheck = UpdateChecker.autoCheck

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView { content.padding(.horizontal, 32).padding(.vertical, 24).frame(maxWidth: .infinity, alignment: .leading) }
            Divider()
            footer
        }
        .frame(width: 600, height: 680)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(item: $shown) { doc in LegalDocumentSheet(document: doc) { shown = nil } }
        .id(model.languageRevision)
        .onAppear { language = AppLanguage.current }
    }

    private var header: some View {
        HStack {
            if model.steps.count > 1 {
                Text(L10n.format("onboard.step", model.index + 1, model.steps.count)).font(.callout).foregroundStyle(.secondary)
                Spacer()
                ProgressView(value: Double(model.index + 1), total: Double(model.steps.count)).frame(width: 160)
            } else { Spacer() }
        }.padding(.horizontal, 24).padding(.vertical, 12)
    }

    private var footer: some View {
        HStack {
            if model.index > 0 && model.steps.count > 1 { Button(L10n.tr("onboard.back")) { model.back() }.disabled(model.busy) }
            Spacer()
            if model.step == .privacy {
                Button(L10n.tr(model.steps.count == 1 ? "onboard.agree.done" : "onboard.agree")) { model.next() }
                    .keyboardShortcut(.defaultAction).disabled(!model.canContinue)
            } else {
                Button(L10n.tr(model.isLast ? "onboard.finish" : model.step == .welcome ? "onboard.start" : "onboard.continue")) { model.next() }
                    .keyboardShortcut(.defaultAction).disabled(!model.canContinue)
            }
        }.padding(.horizontal, 24).padding(.vertical, 14)
    }

    @ViewBuilder private var content: some View {
        switch model.step {
        case .welcome: welcome
        case .privacy: privacy
        case .permissions: permissions
        case .method: method
        case .ready: ready
        }
    }

    private func title(_ text: String) -> some View { Text(text).font(.title.bold()).fixedSize(horizontal: false, vertical: true) }
    private func card<C: View>(@ViewBuilder _ body: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10, content: body)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    // 1. Welcome and language
    private var welcome: some View {
        VStack(spacing: 14) {
            if let url = Bundle.main.url(forResource: "cadenza-icon-128", withExtension: "png"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().frame(width: 84, height: 84)
            }
            Text(L10n.format("onboard.welcome", String(describing: Brand.name))).font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text(Brand.tagline).font(.title3).foregroundStyle(.secondary)
            Text(L10n.tr("onboard.welcome.body")).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            card {
                Text(L10n.tr("general.language")).font(.headline)
                Picker("", selection: Binding(get: { language }, set: { language = $0; AppLanguage.current = $0 })) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.menu).labelsHidden().fixedSize()
                Text(L10n.tr("onboard.language.hint")).font(.callout).foregroundStyle(.secondary)
            }.padding(.top, 10)
        }.frame(maxWidth: .infinity)
    }

    // 2. Privacy and terms
    private var privacy: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(L10n.tr("onboard.privacy.title"))
            Text(L10n.tr("onboard.privacy.lead")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            card {
                ForEach(["privacy.promise.collect", "privacy.promise.voice", "privacy.promise.keep", "privacy.promise.keys"], id: \.self) { key in
                    Label { Text(key == "privacy.promise.collect" ? L10n.format(key, String(describing: Brand.name)) : L10n.tr(key)).fixedSize(horizontal: false, vertical: true) }
                        icon: { Image(systemName: "lock.shield").foregroundStyle(.tint) }
                }
            }
            HStack(spacing: 16) {
                ForEach(LegalDocument.allCases, id: \.self) { doc in Button(doc.title) { shown = doc }.buttonStyle(.link) }
            }
            LegalLanguageNote()
            Toggle(L10n.tr("onboard.privacy.agree"), isOn: $model.termsChecked).toggleStyle(.checkbox).padding(.top, 4)
            Text(L10n.tr("onboard.privacy.separate")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // 3. Permissions
    private func permissionRow(_ symbol: String, _ tint: Color, _ name: String, _ detail: String, granted: Bool, required: Bool = true, stale: Bool = false, undetermined: Bool = false, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            RowIcon(symbol: symbol, tint: tint, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(name).font(.headline)
                    if required && !granted && stale { statusPill(L10n.tr("onboard.permissions.stale"), symbol: "exclamationmark.triangle.fill", color: .orange, small: true) }
                }
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if !required { statusPill(L10n.tr("ui.c6ca814dc1e4"), symbol: "minus.circle.fill", color: .secondary) }
            else if granted { statusPill(L10n.tr("ui.521e65ffc7d0"), symbol: "checkmark.circle.fill", color: .green) }
            else { Button(L10n.tr(undetermined ? "ui.5a91c6690b18" : "ui.37aa6ad6a36d"), action: action).disabled(model.busy) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 54)
    }
    private func statusPill(_ text: String, symbol: String, color: Color, small: Bool = false) -> some View {
        Label(text, systemImage: symbol).font((small ? Font.caption : .callout).weight(.medium)).foregroundStyle(color).fixedSize()
            .padding(.horizontal, small ? 7 : 9).padding(.vertical, small ? 1.5 : 3).background(color.opacity(0.13), in: Capsule())
    }
    private func permissionGroup<C: View>(_ header: String, @ViewBuilder _ rows: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(header).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            VStack(spacing: 0, content: rows)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
        }
    }
    private var rowDivider: some View { Divider().padding(.leading, 56) }
    private var permissions: some View {
        VStack(alignment: .leading, spacing: 12) {
            title(L10n.tr("onboard.permissions.title"))
            Text(L10n.tr("onboard.permissions.lead")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.location != .fine {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(L10n.format("onboard.permissions.location", String(describing: Brand.name), model.location.place)).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.35), lineWidth: 0.5))
            }
            permissionGroup(L10n.tr("onboard.permissions.group")) {
                permissionRow("mic.fill", .orange, L10n.tr("ui.714cac30e2ff"), L10n.tr("ui.e0d4c05278a5"), granted: model.mic, undetermined: TCC.micStatus() == .notDetermined, action: model.grantMic)
                rowDivider
                permissionRow("waveform", Color(nsColor: .systemTeal), L10n.tr("ui.654a661d7492"), L10n.tr("ui.8dafd7521162"), granted: model.speech, required: model.engine == .apple, undetermined: TCC.speechStatus() == .notDetermined, action: model.grantSpeech)
                rowDivider
                guidedRow(.accessibility, L10n.tr("onboard.permissions.accessibility"), granted: model.accessibility, action: model.grantAccessibility)
                rowDivider
                guidedRow(.inputMonitoring, L10n.tr("onboard.permissions.monitoring"), granted: model.monitoring, action: model.grantMonitoring)
            }
            permissionGroup(L10n.tr("onboard.permissions.optional")) {
                guidedRow(.screenRecording, L10n.tr("onboard.permissions.screen"), granted: model.screen, action: model.grantScreen)
            }
            Text(L10n.tr("onboard.permissions.note")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !model.canContinue { Label(L10n.tr("onboard.permissions.needed"), systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
        }
    }
    private func guidedRow(_ permission: GuidedPermission, _ detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        permissionRow(permission.symbol, permission.tint, permission.title, detail, granted: granted, stale: model.stale.contains(permission), action: action)
    }

    // 4. Recognition method
    private func methodCard(_ scope: EngineScope, _ name: String, _ detail: String) -> some View {
        Button { model.settings.chooseScope(scope); model.onConfigurationChanged(); model.refresh() } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: model.settings.scope == scope ? "largecircle.fill.circle" : "circle").foregroundStyle(model.settings.scope == scope ? Color.accentColor : .secondary).font(.title3)
                VStack(alignment: .leading, spacing: 4) { Text(name).font(.headline); Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                Spacer()
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(model.settings.scope == scope ? 0.9 : 0.4), in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).disabled(model.busy)
    }
    private func chooseRecognitionLanguage(_ identifier: String) {
        model.settings.setRecognitionLocale(identifier); model.onConfigurationChanged(); model.refresh()
    }
    private var recognitionLanguage: some View {
        HStack {
            Text(L10n.tr("engine.recognitionLanguage"))
            Spacer()
            Picker("", selection: Binding(get: { model.settings.recognitionLocale }, set: { chooseRecognitionLanguage($0) })) {
                ForEach(RecognitionLanguage.options(current: model.settings.recognitionLocale, supported: RecognitionLanguage.systemSupported, interfaceLanguage: L10n.language), id: \.id) { Text($0.name).tag($0.id) }
            }.pickerStyle(.menu).labelsHidden().fixedSize().disabled(model.busy)
        }
    }
    private var method: some View {
        VStack(alignment: .leading, spacing: 12) {
            title(L10n.tr("onboard.method.title"))
            Text(L10n.tr("onboard.method.lead")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            methodCard(.system, L10n.tr("onboard.method.system"), L10n.tr("onboard.method.system.detail"))
            methodCard(.local, L10n.tr("onboard.method.local"), L10n.tr("onboard.method.local.detail"))
            methodCard(.cloud, L10n.tr("onboard.method.cloud"), L10n.tr("onboard.method.cloud.detail"))
            if model.settings.scope == .system { recognitionLanguage }
            Text(model.settings.recognitionSummary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.languageBlocks && model.settings.scope == .system {
                Label(L10n.tr("onboard.method.needDeviceLanguage"), systemImage: "info.circle").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                if !model.deviceLanguages.isEmpty {
                    Menu(L10n.tr("onboard.method.deviceLanguages")) {
                        ForEach(RecognitionLanguage.options(current: "", supported: model.deviceLanguages, interfaceLanguage: L10n.language), id: \.id) { choice in
                            Button(choice.name) { chooseRecognitionLanguage(choice.id) }
                        }
                    }.fixedSize()
                }
            } else if !model.engineReady {
                HStack {
                    Label(L10n.tr(model.settings.scope == .local ? "onboard.method.needLocal" : model.settings.scope == .cloud ? "onboard.method.needCloud" : "onboard.method.needSystem"), systemImage: "info.circle").font(.callout).foregroundStyle(.orange)
                    Spacer()
                    if model.settings.scope == .system { Button(L10n.tr("onboard.method.back")) { model.back() } }
                    else { Button(L10n.tr("onboard.method.open")) { model.onSettings() } }
                }
            }
            Text(L10n.tr("onboard.method.later")).font(.callout).foregroundStyle(.secondary)
        }
    }

    // 5. Try it
    private var ready: some View {
        VStack(alignment: .leading, spacing: 14) {
            title(L10n.tr("ui.2124b718a9a1"))
            Text(L10n.tr("onboard.ready.lead")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            card { Text(model.bindingText).font(.title3) }
            card { Text(model.trialText).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading).textSelection(.enabled) }
            TrialHoldButton(model: model).frame(height: 44)
            Button(L10n.tr("ui.076918e4bf6c")) { model.cancelTrial() }.disabled(!model.trialRunning)
            Label(L10n.format("onboard.ready.privacy", String(describing: Brand.name)), systemImage: "lock").font(.callout).foregroundStyle(.secondary)
            if !LocalOnlyMode.enabled {
                // An explicit, unticked choice: Cadenza makes no network request of its own unless the person says yes here or in About.
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(L10n.tr("onboard.updates.toggle"), isOn: Binding(get: { weeklyUpdateCheck }, set: { weeklyUpdateCheck = $0; UpdateChecker.autoCheck = $0 })).toggleStyle(.checkbox)
                    Text(L10n.tr("onboard.updates.detail")).font(.caption).foregroundStyle(.secondary).padding(.leading, 20).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// The existing hold-to-talk control, so the trial keeps the exact press, release and accessibility behaviour.
struct TrialHoldButton: NSViewRepresentable {
    var model: OnboardingModel
    func makeNSView(context: Context) -> HoldButton {
        let button = HoldButton(title: "", target: nil, action: nil)
        button.isBordered = false
        button.onPressStart = { [weak model] in model?.pressStart() }
        button.onPressEnd = { [weak model] in model?.pressEnd() }
        return button
    }
    func updateNSView(_ button: HoldButton, context: Context) {
        button.isEnabled = model.canTry
        button.attributedTitle = NSAttributedString(string: model.holdTitle, attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 15, weight: .semibold)])
    }
}

// MARK: - Window

final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    private let model: OnboardingModel
    private let configStore: ConfigStore
    private weak var pipeline: VoicePipeline?

    var ownsInputFocus: Bool { TrialFocusOwnership.matches(appActive: NSApp.isActive, frontPID: NSWorkspace.shared.frontmostApplication?.processIdentifier, ownPID: ProcessInfo.processInfo.processIdentifier, windowKey: window?.isKeyWindow == true, windowVisible: window?.isVisible == true) }
    func markTrialStarted() { model.markTrialStarted() }
    func captureTrialSession() { model.captureTrialSession() }

    init(configStore: ConfigStore, pipeline: VoicePipeline, termsOnly: Bool = false, onSettings: @escaping () -> Void, onConfigurationChanged: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.configStore = configStore; self.pipeline = pipeline
        model = OnboardingModel(store: configStore, pipeline: pipeline, termsOnly: termsOnly)
        model.onSettings = onSettings; model.onConfigurationChanged = onConfigurationChanged
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 680), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init(window: w)
        w.title = L10n.format("ui.74320d268800", String(describing: Brand.name)); w.isReleasedWhenClosed = false; w.delegate = self
        w.contentViewController = NSHostingController(rootView: OnboardingView(model: model))
        w.center()
        model.onDone = { [weak self] in onDone(); self?.close() }
    }
    required init?(coder: NSCoder) { fatalError("unsupported") }

    /// Screenshot and inspection entry: jump to a step (0 = first).
    func inspectStep(_ requested: Int) {
        guard requested > 0 else { return }
        model.step = model.steps[min(requested, model.steps.count - 1)]; model.refresh()
    }
    func refresh() { model.refresh() }
    func windowWillClose(_ notification: Notification) { PermissionGuide.shared.close(); if model.trialActive { model.cancelTrial() } }
    func windowDidBecomeKey(_ notification: Notification) { model.refresh() }
}
