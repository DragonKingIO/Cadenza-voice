import Foundation

/// Display names are localized resources. Technical identities are never derived from this type.
enum Brand {
    static var name:String{L10n.tr("app.name")}
    static var tagline:String{L10n.tr("app.tagline")}
}
/// The language the user picked inside the app; `system` follows macOS. Every other case is a bundled `resources/<code>.lproj`.
enum AppLanguage: String, CaseIterable {
    case system, zhHans = "zh-Hans", zhHant = "zh-Hant", en, ja, ko, de, es, fr, ptBR = "pt-BR", ru
    private static let key = "appLanguage"
    static var current: AppLanguage {
        get { DataDirectory.defaults.string(forKey: key).flatMap(AppLanguage.init(rawValue:)) ?? .system }
        set {
            guard newValue != current else { return }
            if newValue == .system { DataDirectory.defaults.removeObject(forKey: key) } else { DataDirectory.defaults.set(newValue.rawValue, forKey: key) }
            NotificationCenter.default.post(name: .appLanguageChanged, object: nil)
        }
    }
    /// nil = follow the system.
    var resolved: String? { self == .system ? nil : rawValue }
    /// The codes of the bundled languages.
    static let bundled: [String] = allCases.compactMap(\.resolved)
    /// The bundled language that fits a macOS language list: the first preference the app can serve wins, English when none can.
    /// Chinese is chosen by script, or by region when the identifier names no script; any Portuguese gets the Brazilian text.
    static func bestMatch(_ preferred: [String]) -> String {
        for identifier in preferred {
            let parts = identifier.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).map(String.init)
            guard let code = parts.first else { continue }
            let rest = parts.dropFirst()
            switch code {
            case "zh", "yue":
                if rest.contains("hans") { return AppLanguage.zhHans.rawValue }
                if rest.contains("hant") || rest.contains(where: { ["tw", "hk", "mo"].contains($0) }) || (code == "yue" && rest.isEmpty) { return AppLanguage.zhHant.rawValue }
                return AppLanguage.zhHans.rawValue
            case "pt": return AppLanguage.ptBR.rawValue
            default:
                if let match = bundled.first(where: { $0.lowercased() == code }) { return match }
            }
        }
        return AppLanguage.en.rawValue
    }
    /// Languages written with Chinese characters.
    static let hanScript: Set<String> = [AppLanguage.zhHans.rawValue, AppLanguage.zhHant.rawValue, AppLanguage.ja.rawValue]
    /// The picker lists a language under its own name, so it can be found from an interface the reader does not understand.
    /// An interface that does not use Chinese characters shows the translated name instead of an own name that does (BRAND.md).
    var title: String {
        guard let code = resolved else { return L10n.tr("language.system") }
        let own = L10n.tr("language.self", language: code)
        if L10n.hasHan(own) && !Self.hanScript.contains(L10n.language) { return L10n.tr("language.name." + code) }
        return own
    }
}
extension Notification.Name { static let appLanguageChanged = Notification.Name("AppLanguageChanged") }

enum L10n {
    // Inspection builds can render a given language without touching saved preferences.
    private static let forced: String? = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--ui-language=") })
        .map { AppLanguage.bestMatch([String($0.dropFirst("--ui-language=".count))]) }
    // macOS asks apps to relaunch when its language list changes, so one reading per launch is enough.
    private static let followed = AppLanguage.bestMatch(Locale.preferredLanguages)
    static var language: String { forced ?? AppLanguage.current.resolved ?? followed }
    static var resourceBundle: Bundle { bundle(for: language) }
    static func bundle(for language: String) -> Bundle {
        guard let path = Bundle.main.path(forResource: language, ofType: "lproj"), let bundle = Bundle(path: path) else { return Bundle.main }
        return bundle
    }
    static func tr(_ key: String) -> String { tr(key, language: language) }
    static func tr(_ key: String, language: String) -> String { bundle(for: language).localizedString(forKey: key, value: nil, table: "Localizable") }
    static func format(_ key: String, _ args: CVarArg...) -> String { String(format: tr(key), locale: Locale(identifier: language), arguments: args) }
    /// Text for the built-in model list, which carries English and Simplified Chinese itself; the other languages keep theirs in Catalog.strings.
    static func catalog(_ key: String, language: String) -> String? {
        let value = bundle(for: language).localizedString(forKey: key, value: "\u{1}", table: "Catalog")
        return value == "\u{1}" || value == key ? nil : value
    }
    static func hasHan(_ text: String) -> Bool { text.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } }
}

extension L10n {
    /// The arguments a format string takes, as position to type, so a translation may reorder them with `%2$@` but not change them.
    /// `strayPercent` is a `%` that is neither an argument nor `%%`; in a formatted string it would garble the text.
    static func formatSignature(_ text: String) -> (arguments: [Int: String], strayPercent: Bool, formatted: Bool) {
        let regex = try! NSRegularExpression(pattern: "%%|%(?:([0-9]+)\\$)?([-+#0]*[0-9]*(?:\\.[0-9]+)?(?:hh|h|ll|l|q|z)?[@dDiuUxXfFeEgGcCsS])")
        let ns = text as NSString
        var arguments: [Int: String] = [:], next = 1, rest = "", end = 0, formatted = false
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            rest += ns.substring(with: NSRange(location: end, length: m.range.location - end)); end = m.range.location + m.range.length
            formatted = true
            guard m.range(at: 2).location != NSNotFound else { continue }
            let position: Int
            if m.range(at: 1).location != NSNotFound { position = Int(ns.substring(with: m.range(at: 1))) ?? 0 } else { position = next; next += 1 }
            let type = ns.substring(with: m.range(at: 2))
            // One position used with two types cannot be formatted.
            if let old = arguments[position], old != type { arguments[0] = "conflict" }
            arguments[position] = type
        }
        rest += ns.substring(from: end)
        return (arguments, rest.contains("%"), formatted)
    }

    /// Validate the bundled languages, their format contracts and their product names without opening UI or reading credentials.
    static func verifyResources() -> Int32 {
        func table(_ language: String, _ file: String) -> [String: String]? {
            guard let url = Bundle.main.resourceURL?.appendingPathComponent(language + ".lproj/" + file + ".strings"),
                  let data = try? Data(contentsOf: url) else { return nil }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: String]
        }
        let usage = ["NSBluetoothAlwaysUsageDescription", "NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"]
        var tables: [String: [String: String]] = [:]
        for lang in AppLanguage.bundled {
            guard let strings = table(lang, "Localizable"), let info = table(lang, "InfoPlist"), let name = strings["app.name"],
                  info["CFBundleDisplayName"] == name, info["CFBundleName"] == name,
                  usage.allSatisfy({ info[$0]?.contains(name) == true }) else { print("brand-resources missing-or-invalid=\(lang)"); return 2 }
            if !AppLanguage.hanScript.contains(lang), let bad = (Array(strings) + Array(info)).first(where: { hasHan($0.value) }) {
                print("brand-resources has-Chinese=\(lang) key=\(bad.key)"); return 3
            }
            tables[lang] = strings
        }
        guard let en = tables["en"], let hans = tables["zh-Hans"], let hant = tables["zh-Hant"] else { return 2 }
        for (lang, strings) in tables.sorted(by: { $0.key < $1.key }) {
            let missing = Set(en.keys).subtracting(strings.keys), extra = Set(strings.keys).subtracting(en.keys)
            if !missing.isEmpty || !extra.isEmpty { print("brand-keys-mismatch=\(lang) missing=\(missing.sorted().prefix(10)) extra=\(extra.sorted().prefix(10))"); return 4 }
            for key in en.keys.sorted() {
                let source = formatSignature(en[key]!), translated = formatSignature(strings[key]!)
                if source.arguments != translated.arguments || (source.formatted && translated.strayPercent) || strings[key]!.isEmpty != en[key]!.isEmpty {
                    print("brand-format-mismatch=\(lang) key=\(key)"); return 5
                }
            }
        }
        // Product names: the two Chinese names belong to their own script only, every other language uses the English one (BRAND.md).
        let chineseNames = [hans["app.name"]!, hant["app.name"]!]
        guard Set(chineseNames + [en["app.name"]!]).count == 3 else { print("brand-names-not-distinct"); return 6 }
        for (lang, strings) in tables {
            if lang != "zh-Hans" && lang != "zh-Hant" && strings["app.name"] != en["app.name"] { print("brand-name-unexpected=\(lang)"); return 6 }
            let foreign = chineseNames.filter { $0 != strings["app.name"] }
            if let bad = strings.first(where: { entry in foreign.contains(where: { entry.value.contains($0) }) }) { print("brand-name-foreign=\(lang) key=\(bad.key)"); return 6 }
        }
        // Traditional Chinese must not carry Simplified text over.
        let simplifiedOnly = CharacterSet(charactersIn: "设识语录开关应键输删选项这个为时对发动态说请务网页显码计")
        if let bad = hant.first(where: { $0.value.rangeOfCharacter(from: simplifiedOnly) != nil }) { print("brand-traditional-has-simplified key=\(bad.key)"); return 7 }
        // The built-in model list carries English and Simplified Chinese; every other language needs its own entries.
        for lang in AppLanguage.bundled where lang != "en" && lang != "zh-Hans" {
            for entry in LocalModelCatalog.builtin {
                for key in ["model.\(entry.id).name", "model.\(entry.id).summary"] {
                    guard let text = catalog(key, language: lang), AppLanguage.hanScript.contains(lang) || !hasHan(text) else { print("brand-catalog-missing=\(lang) key=\(key)"); return 8 }
                }
            }
        }
        print("brand-resources languages=\(AppLanguage.bundled.joined(separator: ",")) keys=\(en.count) valid=true selected=\(language) name=\(Brand.name) tagline=\(Brand.tagline)")
        return 0
    }
}
