import SwiftUI
import AppKit

// MARK: - 设置 → 语音识别 → 本地：模型列表、回退、更新

extension LocalModelEntry {
    /// Use stable product names in compact rows. Keep publisher-defined names for imported models.
    var conciseName: String {
        switch id {
        case "sensevoice-multilingual-int8": return "SenseVoice"
        case "paraformer-zh-int8": return "Paraformer"
        case "fire-red-asr2-ctc-int8": return "FireRedASR2"
        case "parakeet-tdt-v3-int8": return "Parakeet TDT v3"
        case "qwen3-asr-06b-int8": return "Qwen3-ASR 0.6B"
        default: return name()
        }
    }
}

/// Resolve the current on-device model once for the whole page, including synthetic previews.
struct LocalEnginePresentation {
    let primary: LocalModelEntry?

    init(model: SettingsModel, center: LocalModelCenter = .shared) {
        let ready: [LocalModelEntry]
        if model.engine != .local || !LocalTranscriberLoader.supported {
            ready = []
        } else if let preview = center.previewStates {
            // The preview's mock installations have no files on disk.
            ready = center.entries.filter { entry in
                if case .installed? = preview[entry.id] { return LocalModelCatalog.usable(entry) }
                return false
            }
        } else {
            ready = center.installedEntries.filter { LocalModelCatalog.usable($0) }
        }
        primary = FallbackPolicy.resolvePrimary(settings: model.localSettings, ready: ready,
                                                recognitionLocale: model.store?.config.recognitionLocale ?? model.recognitionLocale)
    }

    var primaryLabel: String {
        L10n.format("local.primary.name", primary?.conciseName ?? L10n.tr("local.primary.unavailable"))
    }
}

/// Recognition options for local models, laid out as plain labelled groups instead of one crowded disclosure.
struct LocalTuningSections: View {
    @Bindable var model: SettingsModel
    private var settings: LocalModelSettings { model.localSettings }
    private var sensitivity: Binding<Double> {
        Binding(get: { Double(1 - settings.recognition.vadThreshold) }, set: { v in model.persist { $0.localModel.recognition.vadThreshold = 1 - Float(v) } })
    }

    var body: some View {
        Section {
            Picker(L10n.tr("local.recognition.language"), selection: Binding(get: { settings.recognition.language }, set: { v in model.persist { $0.localModel.recognition.language = v } })) {
                ForEach(LocalRecognitionOptions.languages, id: \.self) { code in
                    Text(code == "auto" ? L10n.tr("local.language.auto") : Locale(identifier: L10n.language).localizedString(forLanguageCode: code) ?? code).tag(code)
                }
            }
            Toggle(isOn: Binding(get: { settings.recognition.useITN }, set: { v in model.persist { $0.localModel.recognition.useITN = v } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.tr("local.recognition.itn"))
                    Text(L10n.tr("local.recognition.itn.detail")).font(.callout).foregroundStyle(.secondary)
                }
            }
        } header: { Text(L10n.tr("local.tuning.text")) } footer: { Text(L10n.tr("local.tuning.only")).font(.callout).foregroundStyle(.secondary) }

        Section {
            HStack(spacing: 12) {
                Text(L10n.tr("local.recognition.vad.low")).font(.callout).foregroundStyle(.secondary).fixedSize()
                Slider(value: sensitivity, in: 0.2...0.7, step: 0.05) { EmptyView() }.labelsHidden()
                Text(L10n.tr("local.recognition.vad.high")).font(.callout).foregroundStyle(.secondary).fixedSize()
            }
        } header: { Text(L10n.tr("local.recognition.vad")) } footer: { Text(L10n.tr("local.recognition.vad.detail")).font(.callout).foregroundStyle(.secondary) }

        Section {
            Picker(L10n.tr("local.recognition.performance"), selection: Binding(get: { settings.recognition.threads }, set: { v in model.persist { $0.localModel.recognition.threads = v } })) {
                Text(L10n.tr("local.recognition.lowPower")).tag(1)
                Text(L10n.tr("local.recognition.balanced")).tag(2)
                Text(L10n.tr("local.recognition.faster")).tag(4)
            }.pickerStyle(.segmented).labelsHidden()
        } header: { Text(L10n.tr("local.recognition.performance")) } footer: { FooterNote(L10n.tr("local.recognition.performance.detail")) }

        Section {
            LabeledContent(L10n.tr("local.update.source")) {
                TextField("", text: Binding(get: { settings.manifestURL }, set: { v in model.persist { $0.localModel.manifestURL = v.trimmingCharacters(in: .whitespacesAndNewlines) } }),
                          prompt: Text(L10n.tr("local.update.sourceHint")))
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 340)
            }
            LocalModelImportControls()
        } header: { Text(L10n.tr("local.tuning.models")) } footer: { FooterNote(L10n.tr("local.update.footer")) }
    }
}

/// Import files downloaded elsewhere (offline machines, own mirrors). Every file still has to match the list's SHA-256.
struct LocalModelImportControls: View {
    let center = LocalModelCenter.shared
    @State private var message = ""
    var body: some View {
        HStack {
            Button(L10n.tr("local.import")) { LocalModelImport.pick(center) { message = $0 } }.buttonStyle(.bordered)
            Button(L10n.tr("local.dev.openFolder")) { NSWorkspace.shared.open(center.root) }.buttonStyle(.bordered)
        }
        if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
        Text(L10n.tr("local.dev.footer")).font(.callout).foregroundStyle(.secondary)
    }
}

enum LocalModelUpdates {
    static func manifestURLs(_ s: LocalModelSettings) -> [String] {
        (s.manifestURL.isEmpty ? [] : [s.manifestURL]) + LocalModelCatalog.defaultManifestURLs
    }
}

/// One visible action per model. The name expands specifications without changing the selected engine.
struct LocalModelRow: View {
    let entry: LocalModelEntry
    let center: LocalModelCenter
    @Bindable var model: SettingsModel
    let route: LocalEnginePresentation
    let askDelete: () -> Void
    @State private var expanded = false
    @State private var copiedLinks = false
    @State private var importMessage = ""
    @State private var testing = false
    @State private var testMessage = ""

    private var usable: Bool { LocalModelCatalog.usable(entry) }
    private var inUse: Bool { route.primary?.id == entry.id }
    private static func mb(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
    private var canUse: Bool { usable && LocalTranscriberLoader.supported && !model.listening && !model.recognizing }

    private func summary(_ state: LocalModelState) -> String {
        var parts = [Self.languageList(entry.languages)]
        if let speed = entry.profile?.speedClass {
            let key = speed == .fast ? "local.profile.speed.fast" : speed == .medium ? "local.profile.speed.medium" : "local.profile.speed.slow"
            parts.append(L10n.format("local.profile.speed", L10n.tr(key)))
        }
        if let punctuation = entry.profile?.punctuation { parts.append(L10n.tr(punctuation ? "local.profile.punct.yes" : "local.profile.punct.no")) }
        if case .notInstalled = state { parts.append(Self.mb(entry.downloadSize)) }
        return parts.joined(separator: " · ")
    }

    private func heading(_ state: LocalModelState) -> some View {
        Button { expanded.toggle() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 10).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(entry.conciseName).font(.body.weight(.semibold))
                        if case .installed = state, !inUse {
                            Text(L10n.tr("ui37.models.installed"))
                                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        }
                    }
                    Text(summary(state)).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L10n.tr(expanded ? "settings.showLess" : "settings.learnMore"))
        .accessibilityHint(L10n.tr(expanded ? "settings.showLess" : "settings.learnMore"))
    }

    @ViewBuilder private func actions(_ state: LocalModelState) -> some View {
        switch state {
        case .installed:
            if inUse { EngineInUseLabel() }
            else { Button(L10n.tr("engine.use")) { model.selectLocalModel(entry.id, ready: center.installedEntries) }.buttonStyle(.bordered).disabled(!canUse) }
            Menu {
                Button(L10n.tr("local.test")) { testModel() }.disabled(testing || model.listening || model.recognizing)
                Button(L10n.tr("local.license")) { openLicense() }
                if let update = center.updates[entry.id] { Button(L10n.format("local.update.to", update.version)) { center.download(update) } }
                Divider()
                Button(L10n.tr("local.delete"), role: .destructive) { askDelete() }
            } label: {
                Label(L10n.tr("engine.more"), systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(L10n.tr("engine.more"))
        case .notInstalled:
            Button(L10n.tr("local.download.short")) { center.download(entry) }
                .buttonStyle(.bordered).disabled(!usable || !LocalTranscriberLoader.supported)
        case .downloading:
            Button { center.pause(entry.id) } label: { Label(L10n.tr("local.pause"), systemImage: "pause.circle").labelStyle(.iconOnly) }
                .buttonStyle(.borderless).help(L10n.tr("local.pause"))
            cancelButton
        case .paused:
            Button(L10n.tr("local.resume")) { center.resume(entry.id) }.buttonStyle(.borderedProminent)
            cancelButton
        case .verifying, .installing:
            ProgressView().controlSize(.small)
            Text(L10n.tr(state == .verifying ? "local.verifying" : "local.installing")).font(.caption).foregroundStyle(.secondary)
        case .failed:
            Button(L10n.tr("local.retry")) { center.clearFailure(entry.id); center.download(entry) }.buttonStyle(.bordered).disabled(!usable)
        }
    }

    private var cancelButton: some View {
        Button { center.cancel(entry.id) } label: { Label(L10n.tr("local.cancel"), systemImage: "xmark.circle").labelStyle(.iconOnly) }
            .buttonStyle(.borderless).help(L10n.tr("local.cancel"))
    }

    var body: some View {
        let state = center.state(entry.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                heading(state)
                HStack(spacing: 8) { actions(state) }.fixedSize(horizontal: true, vertical: false)
            }
            if expanded { details(state) }
            switch state {
            case .downloading(let done, let total):
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                Text(L10n.format("local.progress", Self.mb(done), Self.mb(total))).font(.caption).foregroundStyle(.secondary)
            case .paused(let done, let total):
                Text(L10n.format("local.paused", Self.mb(done), Self.mb(total))).font(.caption).foregroundStyle(.secondary)
            case .failed(let message):
                failure(message)
            default: EmptyView()
            }
            if !usable { Callout(.warning, L10n.tr("local.needsAppUpdate")) }
            if !testMessage.isEmpty {
                HStack {
                    if testing { ProgressView().controlSize(.small) }
                    Text(testMessage).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func details(_ state: LocalModelState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if entry.id == LocalModelCatalog.recommendedID {
                    Text(L10n.tr("local.recommended")).fontWeight(.medium).foregroundStyle(.tint)
                } else if LocalModelCatalog.builtin.contains(where: { $0.id == entry.id }) {
                    Text(L10n.tr("ui37.models.experimental")).fontWeight(.medium)
                }
                if case .installed(let version) = state { Text(L10n.format("local.installed", version)) }
            }
            Text(entry.detail())
            if let profile = entry.profile { Text(profile.summary()) }
            Text(L10n.format("local.meta", Self.languageList(entry.languages), Self.mb(entry.downloadSize), Self.mb(entry.installedSize)))
        }
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.leading, 18)
    }

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Callout(.warning, message, actionTitle: L10n.tr("local.dismiss")) { center.clearFailure(entry.id) }
            Text(L10n.tr("local.manual.hint")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(L10n.tr(copiedLinks ? "local.manual.copied" : "local.manual.copy")) { LocalModelImport.copyLinks(entry); copiedLinks = true }.buttonStyle(.borderless)
                Button(L10n.tr("local.import")) { LocalModelImport.pick(center) { importMessage = $0 } }.buttonStyle(.borderless)
            }
            if !importMessage.isEmpty { Text(importMessage).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func testModel() {
        guard !testing,let dir=center.modelDir(entry.id) else{return}
        testing=true;testMessage=L10n.tr("local.test.running")
        var options=model.localSettings.recognition;options.language="auto"
        DispatchQueue.global(qos:.userInitiated).async {
            let message:String
            do {let result=try LocalModelHealthCheck.run(dir:dir,entry:entry,options:options);message=L10n.tr(result.failures==0 ? "local.test.passed":"local.test.failed")}
            catch {message=L10n.tr("local.test.failed")}
            DispatchQueue.main.async {testing=false;testMessage=message}
        }
    }

    private func openLicense() {
        guard let dir = center.modelDir(entry.id) else { return }
        let f = dir.appendingPathComponent("LICENSE")
        if FileManager.default.fileExists(atPath: f.path) { NSWorkspace.shared.open(f) } else { NSWorkspace.shared.activateFileViewerSelecting([dir]) }
    }

    static func languageList(_ codes: [String]) -> String {
        func name(_ c: String) -> String { c == "*" ? L10n.tr("local.allLanguages") : (Locale(identifier: L10n.language).localizedString(forLanguageCode: c) ?? c) }
        guard codes.count > 8 else { return codes.map(name).joined(separator: " · ") }
        return codes.prefix(4).map(name).joined(separator: " · ") + " " + L10n.format("local.languagesMore", codes.count)
    }
}

/// 手动导入：只在下载失败时作为后备出现，另外放在“开发者”页。导入的文件与在线下载走同一套 SHA-256 校验。
enum LocalModelImport {
    static func pick(_ center: LocalModelCenter, report: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
        panel.message = L10n.tr("local.import.message")
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        report(L10n.tr("local.import.checking"))
        center.importFiles(panel.urls) { result in
            switch result {
            case .success(let e): report(L10n.format("local.import.ok", e.name()))
            case .failure(let error): report((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }
    static func copyLinks(_ entry: LocalModelEntry) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.files.compactMap { $0.urls.first }.joined(separator: "\n"), forType: .string)
    }
}

struct LocalFallbackSection: View {
    @Bindable var model: SettingsModel
    let center = LocalModelCenter.shared
    private var settings: LocalModelSettings { model.localSettings }
    private var readyEntries: [LocalModelEntry] { center.installedEntries.filter { LocalModelCatalog.usable($0) } }

    var body: some View {
        Section {
            Toggle(L10n.tr("local.fallback.enable"), isOn: Binding(get: { settings.enabled }, set: { v in model.persist { $0.localModel.enabled = v } }))
            Picker(L10n.tr("local.fallback.model"), selection: Binding(get: { settings.modelID }, set: { v in model.persist { $0.localModel.modelID = v } })) {
                Text(L10n.tr("local.fallback.auto")).tag("")
                ForEach(readyEntries) { Text($0.conciseName).tag($0.id) }
            }.disabled(!settings.enabled || model.listening || model.recognizing)
            Toggle(L10n.tr("local.fallback.offline"), isOn: Binding(get: { settings.offlineDirect }, set: { v in model.persist { $0.localModel.offlineDirect = v } })).disabled(!settings.enabled)
            if settings.enabled && readyEntries.isEmpty {
                HStack {
                    Label(L10n.tr("local.fallback.noModel"), systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.tr("local.fallback.download")) { model.scope = .local }.buttonStyle(.bordered)
                }
            }
        } header: { Text(L10n.tr("local.fallback.header")) } footer: {
            Text(L10n.tr(model.engine == .local ? "local.fallback.independent" : (model.engine == .apple ? "local.fallback.systemInactive" : "local.fallback.footer"))).font(.callout).foregroundStyle(.secondary)
        }
        .disabled(model.engine == .local || model.engine == .apple || model.listening || model.recognizing)

    }
}

extension LocalModelCatalog {
    /// The model most people should pick: the first built-in one (Chinese, English, Japanese, Korean, Cantonese).
    static var recommendedID: String { builtin.first?.id ?? "" }
}
