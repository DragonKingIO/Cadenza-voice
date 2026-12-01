import Foundation

/// Keeps the person's settings file from being lost silently.
///
/// If config.json is damaged or fails validation, the app falls back to built-in defaults. Before this guard, the next save wrote those
/// defaults over the file, so the person's set-up (cloud recognition options, AI profiles and so on) was gone with no copy left.
/// The guard does three things and changes nothing else:
///   1. A file that cannot be read or fails validation is copied aside (config.json.unreadable-<time>) before anything can overwrite it,
///      and while the app runs on the built-in defaults no save writes them over the file until the person actually changes a setting.
///   2. The first write of every launch keeps a copy of what was there (config.json.bak-auto-<time>), last 5 kept.
///   3. A write that would drop several set-up values at once (a reset looks like that) keeps its own copy (...-shrink), last 5 kept,
///      and says so in the log.
enum ConfigGuard {
    static let backupPrefix = "config.json.bak-auto-"
    static let unreadablePrefix = "config.json.unreadable-"
    static let keepPerLaunch = 5
    static let keepShrink = 5
    static let keepUnreadable = 5
    /// A deliberate edit loses one or two values; a reset loses many.
    static let shrinkThreshold = 3

    private static let lock = NSLock()
    private static var launchBackedUp = Set<String>()

    private static func stamp(_ now: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return f.string(from: now)
    }

    /// The values a person set up: true switches, non-empty text, non-empty lists. Numbers stay out (every config has them).
    static func meaningfulPaths(_ any: Any, _ path: String = "") -> Set<String> {
        var out = Set<String>()
        switch any {
        case let d as [String: Any]:
            for (k, v) in d { out.formUnion(meaningfulPaths(v, path.isEmpty ? k : path + "." + k)) }
        case let a as [Any]:
            for (i, v) in a.enumerated() { out.formUnion(meaningfulPaths(v, path + "[\(i)]")) }
        case let s as String: if !s.isEmpty { out.insert(path) }
        case let n as NSNumber:
            // JSON booleans arrive as NSNumber too; only `true` counts as set up.
            if CFGetTypeID(n) == CFBooleanGetTypeID(), n.boolValue { out.insert(path) }
        default: break
        }
        return out
    }

    /// Set-up values the old file has and the new data does not.
    static func lostPaths(old: Data, new: Data) -> [String] {
        guard let o = try? JSONSerialization.jsonObject(with: old), let n = try? JSONSerialization.jsonObject(with: new) else { return [] }
        return meaningfulPaths(o).subtracting(meaningfulPaths(n)).sorted()
    }

    /// Called right before `data` replaces the file at `url`. Never throws; a failed copy only means one fewer backup.
    static func beforeWrite(of data: Data, at url: URL, now: Date = Date()) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path), let old = try? Data(contentsOf: url), old != data else { return }
        let dir = url.deletingLastPathComponent()
        lock.lock(); let first = launchBackedUp.insert(url.path).inserted; lock.unlock()
        let lost = lostPaths(old: old, new: data)
        let shrink = lost.count >= shrinkThreshold
        if first {
            try? old.write(to: dir.appendingPathComponent(backupPrefix + stamp(now)), options: .atomic)
            prune(dir: dir, matching: { $0.hasPrefix(backupPrefix) && !$0.hasSuffix("-shrink") }, keep: keepPerLaunch)
        }
        if shrink {
            try? old.write(to: dir.appendingPathComponent(backupPrefix + stamp(now) + "-shrink"), options: .atomic)
            prune(dir: dir, matching: { $0.hasPrefix(backupPrefix) && $0.hasSuffix("-shrink") }, keep: keepShrink)
            // Names of the settings only, never their values.
            Log.write("config-shrink-backup lost=\(lost.count) first=\(lost.prefix(6).map { $0.split(separator: ".").first.map(String.init) ?? $0 }.joined(separator: ","))")
        }
    }

    /// The file could not be used. Copy it aside (once per distinct content) so nothing can overwrite the only copy.
    @discardableResult
    static func preserveUnreadable(at url: URL, now: Date = Date()) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path), let data = try? Data(contentsOf: url) else { return nil }
        let dir = url.deletingLastPathComponent()
        let names = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(unreadablePrefix) }.sorted()
        if let last = names.last, let existing = try? Data(contentsOf: dir.appendingPathComponent(last)), existing == data { return dir.appendingPathComponent(last) }
        let target = dir.appendingPathComponent(unreadablePrefix + stamp(now))
        do { try data.write(to: target, options: .atomic) } catch { return nil }
        prune(dir: dir, matching: { $0.hasPrefix(unreadablePrefix) }, keep: keepUnreadable)
        return target
    }

    static func prune(dir: URL, matching: (String) -> Bool, keep: Int) {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter(matching).sorted()
        guard names.count > keep else { return }
        for n in names.prefix(names.count - keep) { try? fm.removeItem(at: dir.appendingPathComponent(n)) }
    }

    static func resetLaunchStateForTests() { lock.lock(); launchBackedUp.removeAll(); lock.unlock() }
}

enum ConfigGuardFixtures {
    static func run(_ check: (String, Bool) -> Void) {
        func c(_ n: String, _ ok: Bool) { check("ConfigGuard " + n, ok) }
        let fm = FileManager.default
        func scratch() -> URL {
            let d = fm.temporaryDirectory.appendingPathComponent("config-guard-" + UUID().uuidString.prefix(8), isDirectory: true)
            try? fm.createDirectory(at: d, withIntermediateDirectories: true); return d
        }
        func names(_ d: URL, _ prefix: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: d.path)) ?? []).filter { $0.hasPrefix(prefix) }.sorted() }
        func configured() -> BridgeConfig {
            var cfg = BridgeConfig.default()
            cfg.engine = "local"; cfg.localModel.primaryModelID = "example-model"
            cfg.allowCloudRecognition = true; cfg.iflytekConsent = true; cfg.translate.target = "English"
            cfg.llmProfiles = [LLMProfile(id: "main", name: "DeepSeek", preset: "deepseek", baseURL: "https://api.deepseek.com/v1", model: "deepseek-flash")]
            return cfg
        }

        // Which values count as set up
        let sample = Data(#"{"a":true,"b":false,"c":"x","d":"","e":[],"f":[{"g":true}],"h":{"i":{"j":"y"}},"n":3}"#.utf8)
        let paths = (try? JSONSerialization.jsonObject(with: sample)).map { ConfigGuard.meaningfulPaths($0) } ?? []
        c("only set-up values count", paths == ["a", "c", "f[0].g", "h.i.j"])
        c("a reset loses many values, a toggle loses one",
          ConfigGuard.lostPaths(old: Data(#"{"a":true,"b":"x","c":"y"}"#.utf8), new: Data(#"{"a":false,"b":"","c":""}"#.utf8)).count == 3
          && ConfigGuard.lostPaths(old: Data(#"{"a":true,"b":"x"}"#.utf8), new: Data(#"{"a":false,"b":"x"}"#.utf8)) == ["a"])

        // A readable, valid file loads as is and is not touched
        do {
            let d = scratch(), url = d.appendingPathComponent("config.json")
            let cfg = configured(); let store = ConfigStore(fileURL: url); store.mutate { $0 = cfg }; store.save()
            let before = try? Data(contentsOf: url)
            let again = ConfigStore(fileURL: url)
            c("a valid file loads unchanged and creates no copy", again.config.allowCloudRecognition && again.config.llmProfiles.count == 1 && (try? Data(contentsOf: url)) == before && names(d, ConfigGuard.unreadablePrefix).isEmpty)
        }

        // Unreadable file: copied aside, not overwritten by background saves, still replaceable by a real edit
        do {
            let d = scratch(), url = d.appendingPathComponent("config.json")
            let junk = Data(#"{"engine": "local", "cloudASR": 7, "llmProfiles": [{"id":"main"}]}"#.utf8)
            try? junk.write(to: url)
            let store = ConfigStore(fileURL: url)
            c("a file that cannot be decoded is reported and falls back to defaults in memory", !store.validationErrors.isEmpty && store.config.engine == BridgeConfig.default().engine)
            c("the unreadable file is kept aside", names(d, ConfigGuard.unreadablePrefix).count == 1 && (try? Data(contentsOf: d.appendingPathComponent(names(d, ConfigGuard.unreadablePrefix)[0]))) == junk)
            let saved = store.save()
            c("a background save does not replace it with defaults", !saved && (try? Data(contentsOf: url)) == junk)
            c("a mutate that changes nothing keeps the hold and the file", store.mutate { _ in } && store.mutate { $0 = store.config } && !store.save() && store.defaultsHoldingUnreadableFile && (try? Data(contentsOf: url)) == junk)
            c("a rollback to the held defaults keeps the hold", store.mutate { $0.appearanceMode = "dark" } && store.mutate { $0 = BridgeConfig.default() } && store.defaultsHoldingUnreadableFile && !store.save() && (try? Data(contentsOf: url)) == junk)
            c("a real edit then saves", store.mutate { $0.appearanceMode = "dark" } && store.save() && (try? JSONDecoder().decode(BridgeConfig.self, from: Data(contentsOf: url)))?.appearanceMode == "dark")
            c("and the original is still there after that save", names(d, ConfigGuard.unreadablePrefix).count == 1)
            _ = ConfigStore(fileURL: url)
            try? junk.write(to: url); _ = ConfigStore(fileURL: url)
            c("the same unreadable content is not copied twice", names(d, ConfigGuard.unreadablePrefix).count == 1)
        }

        // A failed write after a real edit puts the hold back, so the rollback cannot overwrite the unreadable file
        do {
            let d = scratch(), url = d.appendingPathComponent("config.json")
            let junk = Data(#"{"engine": "local", "cloudASR": 7}"#.utf8)
            try? junk.write(to: url)
            struct Refused: Error {}
            let store = ConfigStore(fileURL: url, writeFile: { _, _ in throw Refused() })
            let original = store.config
            c("an edit lifts the hold", store.mutate { $0.appearanceMode = "dark" } && !store.defaultsHoldingUnreadableFile)
            c("a failed save puts the hold back", !store.save() && store.defaultsHoldingUnreadableFile)
            c("rolling the edit back keeps the hold and the file", store.mutate { $0 = original } && store.defaultsHoldingUnreadableFile && !store.save() && (try? Data(contentsOf: url)) == junk)
        }

        // Validation failure behaves the same way
        do {
            let d = scratch(), url = d.appendingPathComponent("config.json")
            var bad = configured(); bad.focusPollMs = 1
            let data = (try? JSONEncoder().encode(bad)) ?? Data()
            try? data.write(to: url)
            let store = ConfigStore(fileURL: url)
            c("a file that fails validation is kept aside and not overwritten by a background save", !store.validationErrors.isEmpty && names(d, ConfigGuard.unreadablePrefix).count == 1 && !store.save() && (try? Data(contentsOf: url)) == data)
            let fixed = (try? JSONEncoder().encode(configured())) ?? Data()
            try? fixed.write(to: url)
            c("repairing the file and reloading lifts the hold", store.reload() && store.config.allowCloudRecognition && store.save())
        }

        // Missing file: first-run defaults are written as before
        do {
            let d = scratch(), url = d.appendingPathComponent("config.json")
            let store = ConfigStore(fileURL: url)
            c("a missing file still gets the default config written", fm.fileExists(atPath: url.path) && store.validationErrors.isEmpty)
        }

        // Rolling backups
        do {
            ConfigGuard.resetLaunchStateForTests()
            let d = scratch(), url = d.appendingPathComponent("config.json")
            let store = ConfigStore(fileURL: url); store.mutate { $0 = configured() }; store.save()   // file did not differ from a fresh default? it does: first write after first-run default
            let firstBackups = names(d, ConfigGuard.backupPrefix)
            c("the first write of a launch keeps a copy of the previous file", firstBackups.count == 1)
            store.mutate { $0.appearanceMode = "dark" }; store.save()
            c("later ordinary writes in the same launch keep no more copies", names(d, ConfigGuard.backupPrefix).count == 1)
            let good = (try? Data(contentsOf: url)) ?? Data()
            store.mutate { $0 = BridgeConfig.default() }; store.save()
            let shrinks = names(d, ConfigGuard.backupPrefix).filter { $0.hasSuffix("-shrink") }
            c("a write that drops many set-up values keeps its own copy of the old file", shrinks.count == 1 && (try? Data(contentsOf: d.appendingPathComponent(shrinks[0]))) == good)
            let before = names(d, ConfigGuard.backupPrefix).count
            store.mutate { $0.appearanceMode = "light" }; store.save()
            c("a small edit afterwards adds no shrink copy", names(d, ConfigGuard.backupPrefix).count == before)
            ConfigGuard.resetLaunchStateForTests()
            for i in 0..<8 { store.mutate { $0.focusPollMs = 100 + i }; store.save(); ConfigGuard.resetLaunchStateForTests(); Thread.sleep(forTimeInterval: 0.01) }
            c("only the last 5 launch copies are kept", names(d, ConfigGuard.backupPrefix).filter { !$0.hasSuffix("-shrink") }.count == ConfigGuard.keepPerLaunch)
            c("the shrink copy survives that rotation", names(d, ConfigGuard.backupPrefix).contains(where: { $0.hasSuffix("-shrink") }))
        }
    }
}
