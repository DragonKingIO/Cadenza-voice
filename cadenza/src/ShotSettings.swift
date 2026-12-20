import SwiftUI
import Translation
import AppKit

struct ShotSettings: View {
    @Bindable var model: SettingsModel
    @State private var secret = ""
    @State private var feedback = ""
    @State private var saved = false
    @State private var appleTargets: [String] = []
    private var targets: [String] { prefs.engine == .device ? appleTargets : ShotService.targets }
    private var effective: ScreenshotSettings {
        model.screenshotSettings.effectiveForCapture(locked: model.localOnlyOn, profiles: model.llmProfiles)
    }
    private var prefs: ShotPreferences { effective.translation }
    private var profiles: [LLMProfile] { model.llmProfiles.filter { $0.usable && $0.problem == nil && (!model.localOnlyOn || $0.isLocal) } }
    private static let fonts = NSFontManager.shared.availableFontFamilies.sorted { $0.localizedStandardCompare($1) == .orderedAscending }

    private func setting<Value>(_ path: WritableKeyPath<ShotPreferences, Value>) -> Binding<Value> {
        Binding(get: { prefs[keyPath: path] }, set: { v in
            model.persist { c in
                c.screenshot.translation[keyPath: path] = v
                if path == \ShotPreferences.engine {
                    let choices = c.screenshot.translation.engine == .device ? appleTargets : ShotService.targets
                    if !choices.contains(c.screenshot.translation.target) { c.screenshot.translation.target = "" }
                }
                if path == \ShotPreferences.engine || path == \ShotPreferences.profile { c.screenshot.translation.textPermission = "" }
                if path == \ShotPreferences.visionProfile { c.screenshot.translation.imagePermission = "" }
            }
        })
    }
    private func consent(_ image: Bool) -> some View {
        let permission = prefs.permission(profiles, image: image)
        let binding = setting(image ? \.imagePermission : \.textPermission)
        return Toggle(L10n.tr(image ? "shot.permission.image" : "shot.permission.text"), isOn: Binding(
            get: { !permission.isEmpty && binding.wrappedValue == permission },
            set: { binding.wrappedValue = $0 ? permission : "" }
        )).disabled(permission.isEmpty)
    }

    @ViewBuilder private func profile(_ image: Bool) -> some View {
        let selection = setting(image ? \.visionProfile : \.profile)
        Picker(L10n.tr(image ? "shot.vision" : "shot.model"), selection: selection) {
            Text("—").tag("")
            ForEach(profiles) { profile in Text(verbatim: profile.name + " · " + profile.model).tag(profile.id) }
        }
        if let p = profiles.first(where: { $0.id == selection.wrappedValue }) {
            Text(verbatim: p.baseURL).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }

    @ViewBuilder private var keyEditor: some View {
        HStack {
            SecureField(L10n.tr(saved ? "ocr.sheet.saved.placeholder" : "ocr.field.apiKey"), text: $secret)
            Button(L10n.tr("refine.key.save")) {
                let value = secret.trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty && KeychainStore.set(value, for: ShotService.deepKey) {
                    secret = ""; saved = true; feedback = L10n.tr("provider.saved")
                } else { feedback = L10n.tr("shot.service.error") }
            }.disabled(secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if saved {
                Button(L10n.tr("refine.key.delete"), role: .destructive) {
                    if KeychainStore.delete(ShotService.deepKey) {
                        saved = false; secret = ""; feedback = ""
                        setting(\.textPermission).wrappedValue = ""
                    } else { feedback = L10n.tr("shot.service.error") }
                }
            }
        }.onAppear { saved = KeychainStore.present(ShotService.deepKey) }
        if !feedback.isEmpty { Text(feedback).font(.caption) }
    }
    var body: some View {
        Section {
            Picker(L10n.tr("screenshot.translate"), selection: setting(\.engine)) {
                Text(L10n.tr("shot.device")).tag(ShotPreferences.Engine.device)
                if !model.localOnlyOn { Text("DeepL API").tag(ShotPreferences.Engine.deepl) }
                if !model.localOnlyOn || !profiles.isEmpty { Text(L10n.tr("shot.model")).tag(ShotPreferences.Engine.model) }
            }
            if prefs.engine == .model { profile(false) }
            if prefs.engine == .deepl { keyEditor }
            if prefs.engine != .device { consent(false) }
            if !targets.isEmpty {
                Picker(L10n.tr("screenshot.translate.target"), selection: setting(\.target)) {
                    Text(L10n.tr("language.auto")).tag("")
                    ForEach(targets, id: \.self) { code in
                        Text(Locale(identifier: L10n.language).localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                }
            }
            Picker(L10n.tr("shot.font"), selection: setting(\.font)) {
                Text(L10n.tr("language.system")).tag("")
                ForEach(Self.fonts, id: \.self) { name in Text(verbatim: name).tag(name) }
            }
        } header: { Text(L10n.tr("menu.screenshot.translate")) } footer: {
            FooterNote(L10n.tr(prefs.engine == .device ? "screenshot.translate.local" : "shot.description"))
        }
        .task {
            if #available(macOS 15, *) {
                let available = await LanguageAvailability().supportedLanguages
                guard !Task.isCancelled else { return }
                appleTargets = Array(Set(available.map { language in
                    switch language.minimalIdentifier {
                    case "zh": return "zh-Hans"
                    case "zh-TW": return "zh-Hant"
                    case "pt": return "pt-BR"
                    default: return language.minimalIdentifier
                    }
                })).sorted()
            }
        }
        if !model.localOnlyOn || !profiles.isEmpty {
            Section {
                DisclosureGroup {
                    profile(true)
                    consent(true)
                    Toggle(L10n.tr("shot.useVision"), isOn: Binding(get: { effective.ocrEngine == ShotService.visionID }, set: { flag in
                        model.selectOCREngine(flag ? ShotService.visionID : "vision")
                    })).disabled(effective.ocrEngine != ShotService.visionID &&
                                 (prefs.imagePermission.isEmpty || prefs.permission(profiles, image: true) != prefs.imagePermission))
                    FooterNote(L10n.tr("shot.vision.hint"))
                } label: {
                    LabeledContent(L10n.tr("shot.vision.optional"), value: effective.ocrEngine == ShotService.visionID ? (profiles.first { $0.id == prefs.visionProfile }?.name ?? "—") : "")
                }
            }
        }
    }
}
