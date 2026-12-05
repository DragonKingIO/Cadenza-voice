import Foundation
import Speech

/// The language a person speaks, used by recognition. It is separate from the language of the interface.
/// Only a new configuration takes its value from the Mac's languages; a saved setting is never changed.
enum RecognitionLanguage {
    static let fallback = "en-US"

    /// What the Mac's built-in recognition offers, as "ll-RR" identifiers. Asking does not need the speech permission.
    static let systemSupported: [String] = Set(SFSpeechRecognizer.supportedLocales().map { normalized($0.identifier) }).sorted()

    /// Those of `supported` that this Mac recognizes without Apple's servers.
    static func onDevice(_ supported: [String], recognizes: (String) -> Bool = { SFSpeechRecognizer(locale: Locale(identifier: $0))?.supportsOnDeviceRecognition == true }) -> [String] {
        supported.filter(recognizes)
    }

    /// Whether the built-in recognition is held up by the language alone: permissions are there, Apple's servers are not
    /// allowed, and the Mac cannot recognize the language by itself. Another language, or another method, is the way out.
    static func blocksBuiltIn(engine: String, mic: Bool, speech: Bool, onDevice: Bool, allowCloud: Bool) -> Bool {
        engine == "apple" && mic && speech && !onDevice && !allowCloud
    }

    /// The languages a local model has to cover to serve the recognition in use: the model itself for local recognition,
    /// the fallback of a cloud service. Empty when no local model takes part.
    static func localModelLanguages(_ config: BridgeConfig) -> [String] {
        guard let engine = ASREngine(rawValue: config.engine), engine != .apple else { return [] }
        if engine == .local {
            let chosen = config.localModel.recognition.language
            return [chosen == "auto" ? config.recognitionLocale : chosen]
        }
        guard config.localModel.enabled else { return [] }
        return FallbackPolicy.languages(provider: engine, options: config.recordingOptions(engine), iflytekLanguage: config.iflytekLanguage, recognitionLocale: config.recognitionLocale)
    }

    /// Whether the local model that would be taken lists those languages. A model chosen by hand for local recognition is
    /// taken whatever it lists, so its languages are checked here.
    static func hasLocalModel(_ config: BridgeConfig, ready: [LocalModelEntry], supported: Bool = LocalTranscriberLoader.supported) -> Bool {
        let languages = localModelLanguages(config)
        guard supported, !languages.isEmpty, let engine = ASREngine(rawValue: config.engine) else { return false }
        if engine == .local {
            guard let model = FallbackPolicy.resolvePrimary(settings: config.localModel, ready: ready, recognitionLocale: config.recognitionLocale) else { return false }
            return LocalModelCatalog.covers(model, languages: languages)
        }
        return FallbackPolicy.resolveModel(settings: config.localModel, ready: ready, languages: languages) != nil
    }

    /// There are installed local models and the recognition in use calls for one, but none that would be taken covers its
    /// language. With no model installed at all, the pages say that in their own words.
    static func lacksLocalModel(_ config: BridgeConfig, ready: [LocalModelEntry], supported: Bool = LocalTranscriberLoader.supported) -> Bool {
        supported && !ready.isEmpty && !localModelLanguages(config).isEmpty && !hasLocalModel(config, ready: ready, supported: supported)
    }

    /// Languages as a list in the language of the interface.
    static func names(_ languages: [String], interfaceLanguage: String) -> String {
        let locale = Locale(identifier: interfaceLanguage), list = ListFormatter()
        list.locale = locale
        let names = languages.map { locale.localizedString(forIdentifier: $0) ?? $0 }
        return list.string(from: names) ?? names.joined(separator: ", ")
    }

    static func normalized(_ identifier: String) -> String { identifier.replacingOccurrences(of: "_", with: "-") }

    /// The first of the Mac's preferred languages that recognition supports, else English.
    /// An empty `supported` list means the list is unknown: the usual locale of the first language is taken.
    static func preferred(_ preferences: [String], supported: [String]) -> String {
        let supported = supported.map(normalized).sorted()
        for preference in preferences {
            guard let wanted = candidates(preference) else { continue }
            if supported.isEmpty {
                if let first = wanted.locales.first { return first }
                continue
            }
            if let match = wanted.locales.first(where: supported.contains) { return match }
            // Any other region of the same language, before giving up on it. Chinese is not interchangeable between regions.
            if !["zh", "yue"].contains(wanted.language), let other = supported.first(where: { $0.hasPrefix(wanted.language + "-") }) { return other }
        }
        return fallback
    }

    /// The locales that would serve one preferred language ("zh-Hant-HK", "en-GB", "pt-BR"), best first.
    private static func candidates(_ preference: String) -> (language: String, locales: [String])? {
        let parts = normalized(preference).split(separator: "-").map(String.init)
        guard let language = parts.first?.lowercased(), (2...3).contains(language.count) else { return nil }
        let rest = parts.dropFirst()
        let script = rest.first { $0.count == 4 }?.lowercased()
        let region = rest.first { $0.count == 2 || ($0.count == 3 && $0.allSatisfy(\.isNumber)) }?.uppercased()
        switch language {
        case "zh":
            let hongKong = region == "HK" || region == "MO"
            guard script == "hant" || (script == nil && (hongKong || region == "TW")) else { return (language, ["zh-CN"]) }
            return (language, hongKong ? ["zh-HK", "yue-CN", "zh-TW"] : ["zh-TW", "zh-HK"])
        case "yue":
            return (language, script == "hans" || region == "CN" ? ["yue-CN", "zh-HK"] : ["zh-HK", "yue-CN"])
        default:
            var locales: [String] = []
            if let region { locales.append("\(language)-\(region)") }
            // Spanish of Latin America has no locale of its own for most regions; Mexico's is the closest.
            if language == "es", let region, region != "ES" { locales.append("es-MX") }
            let usual = ["en": "en-US", "es": "es-ES", "fr": "fr-FR", "de": "de-DE", "pt": "pt-BR", "ja": "ja-JP", "ko": "ko-KR", "ru": "ru-RU", "it": "it-IT", "nl": "nl-NL"]
            if let u = usual[language] { locales.append(u) }
            return (language, locales)
        }
    }

    /// The choices of the settings page, named in the language of the interface and sorted by name. The saved value
    /// stays among them even when this Mac does not list it.
    static func options(current: String, supported: [String], interfaceLanguage: String) -> [(id: String, name: String)] {
        let current = normalized(current), names = Locale(identifier: interfaceLanguage)
        var ids = supported.map(normalized)
        if !current.isEmpty && !ids.contains(current) { ids.append(current) }
        // Some languages write these names in lower case; a list of choices starts each with a capital.
        func title(_ id: String) -> String { names.localizedString(forIdentifier: id).map { $0.prefix(1).uppercased(with: names) + $0.dropFirst() } ?? id }
        return ids.map { (id: $0, name: title($0)) }
            .sorted { $0.name.compare($1.name, options: .caseInsensitive, range: nil, locale: names) == .orderedAscending }
    }
}
