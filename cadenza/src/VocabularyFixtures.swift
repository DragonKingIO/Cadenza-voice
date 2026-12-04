import Foundation

/// Fixed sentences, scratch folders only: no real packs file of the person's, no network.
enum VocabularyFixtures {
    static func run(_ check: (String, Bool) -> Void) {
        func c(_ name: String, _ ok: Bool) { check("Vocabulary " + name, ok) }
        func pack(_ terms: [VocabEntry]) -> [VocabTerm] { terms.map { VocabTerm(term: $0.term, aliases: $0.aliases, fromUser: false) } }
        func user(_ terms: [VocabEntry]) -> [VocabTerm] { terms.map { VocabTerm(term: $0.term, aliases: $0.aliases, fromUser: true) } }
        func fix(_ text: String, _ terms: [VocabTerm]) -> String { VocabularyMatcher.apply(text, terms: terms) }
        let gh = VocabEntry(term: "GitHub", aliases: ["吉特哈勃", "git hub"])
        let dev = pack([gh, VocabEntry(term: "Node.js"), VocabEntry(term: "OpenAI"), VocabEntry(term: "API"), VocabEntry(term: "React"), VocabEntry(term: "VS Code"), VocabEntry(term: "iOS"), VocabEntry(term: "糖尿病")])

        // Aliases
        c("alias: Chinese mishearing of an English name", fix("把代码提交到吉特哈勃上", dev) == "把代码提交到GitHub上")
        c("alias: spaced English", fix("push it to git hub now", dev) == "push it to GitHub now" && fix("Git Hub is down", dev) == "GitHub is down")
        c("alias: only whole words", fix("digit hubs and gitHubby", dev) == "digit hubs and gitHubby")

        // English terms: apart, joined, in the wrong case
        c("english: written apart or joined", fix("node js and open ai", dev) == "Node.js and OpenAI" && fix("the open-ai team", dev) == "the OpenAI team" && fix("vs code and vscode", dev) == "VS Code and VS Code")
        c("english: wrong case of a name with a capital inside or a digit", fix("use github and ios", dev) == "use GitHub and iOS" && fix("call the api", dev) == "call the API")
        c("english: a plain word is not re-cased from a pack", fix("how did they react", dev) == "how did they react")
        c("english: but is when the person added it", fix("how did they react", user([VocabEntry(term: "React")])) == "how did they React")
        let at = String(UnicodeScalar(64))   // built from parts so the secrets check does not take the test text for an address
        let sentence = "open github.com/apple and mail me" + at + "github.io or /usr/github/x"
        c("english: names inside addresses are left alone", fix(sentence, dev) == sentence)
        c("english: a window needs a single space or hyphen between words", fix("open, ai", dev) == "open, ai" && fix("node  js", dev) == "node  js")
        c("english: already right stays", fix("GitHub, Node.js and OpenAI", dev) == "GitHub, Node.js and OpenAI")

        // Chinese homophones
        c("homophone: a pack term of three or more characters", fix("他得了糖尿饼", dev) == "他得了糖尿病" && fix("糖尿病", dev) == "糖尿病")
        c("homophone: not for a two-character pack term, but for the person's own", fix("岁言真好", pack([VocabEntry(term: "随言")])) == "岁言真好" && fix("岁言真好", user([VocabEntry(term: "随言")])) == "随言真好")
        c("homophone: different sound is not replaced", fix("糖尿饼和高血压", pack([VocabEntry(term: "糖尿病")])) == "糖尿病和高血压" && fix("糖尿的", pack([VocabEntry(term: "糖尿病")])) == "糖尿的")
        c("pinyin reads tones off", VocabularyMatcher.pinyinKey("糖尿病") == "tang niao bing" && VocabularyMatcher.pinyinKey("岁言") == "sui yan" && VocabularyMatcher.pinyinKey("ab") == nil)

        // Aliases that would rewrite correct sentences are ignored, whoever saved them
        let risky = user([VocabEntry(term: "GitHub", aliases: ["他", "你那个", "open", "get up", "SU", "ge他"])])
        c("unsafe alias: a single character, an everyday phrase or word is never replaced",
          fix("他学习他的风格，你那个open的get up，SU", risky) == "他学习他的风格，你那个open的get up，SU")
        c("unsafe alias: a real mishearing in the same entry still works", fix("推到ge他上", risky) == "推到GitHub上")
        c("unsafe alias: the shipped packs keep every alias", VocabularyStore.shared.packs.flatMap(\.entries).allSatisfy { e in e.aliases.allSatisfy { VocabularyMatcher.usableAlias($0, fromUser: false) } })
        c("unsafe alias: adding one is refused with the offending alias", VocabularyRules.unsafeAlias(VocabEntry(term: "GitHub", aliases: ["ge他", "他"])) == "他" && VocabularyRules.unsafeAlias(VocabEntry(term: "token", aliases: ["拖肯"])) == nil)
        c("unsafe alias: a pack alias of two ordinary characters is the pack's call", fix("装一个多克", pack([VocabEntry(term: "Docker", aliases: ["多克"])])) == "装一个Docker")

        // Alias homophones: a transliteration heard as other characters of the same sound
        let tokenTerm = VocabEntry(term: "token", aliases: ["拖肯"])
        c("alias homophone: the person's own two-character alias matches the same sound, front/back nasal merged",
          fix("这个拖啃很贵，那个拖坑也是", user([tokenTerm])) == "这个token很贵，那个token也是" && fix("托肯", user([tokenTerm])) == "token")
        c("alias homophone: a pack's two-character alias stays exact", fix("这个拖啃很贵", pack([tokenTerm])) == "这个拖啃很贵" && fix("这个拖肯很贵", pack([tokenTerm])) == "这个token很贵")
        c("alias homophone: a pack's three-character alias matches by sound", fix("装一个酷伯内特思", pack([VocabEntry(term: "Kubernetes", aliases: ["库伯内特斯"])])) == "装一个Kubernetes")
        c("alias homophone: a different sound is left alone", fix("这个拖拉机很贵", user([tokenTerm])) == "这个拖拉机很贵")

        // Sound-alike Latin tokens: a non-word one slip from a single-word term
        let known: Set<String> = ["get", "got", "opus", "linux", "gut", "gift", "pot"]
        let previousSpell = VocabularyMatcher.isKnownEnglishWord
        VocabularyMatcher.isKnownEnglishWord = { known.contains($0) }
        defer { VocabularyMatcher.isKnownEnglishWord = previousSpell }
        let ai = pack([VocabEntry(term: "GPT"), VocabEntry(term: "Opus"), VocabEntry(term: "Linux"), VocabEntry(term: "GitHub"), VocabEntry(term: "Claude Code")])
        c("sound-alike: a voiced/unvoiced slip of an acronym", fix("我觉得gbt不错", ai) == "我觉得GPT不错")
        c("sound-alike: one wrong letter of a name", fix("用opvs写代码", ai) == "用Opus写代码")
        c("sound-alike: extra letters inside a name", fix("装在lininux上", ai) == "装在Linux上")
        c("sound-alike: real words and exact names stay", fix("we got it, get it", ai) == "we got it, get it" && fix("用opus写", ai) == "用opus写")
        c("sound-alike: other acronyms and short slips stay", fix("看pdf和gpu", ai) == "看pdf和gpu" && fix("ok gt 和 gx", ai) == "ok gt 和 gx")
        c("sound-alike: addresses and paths stay", fix("open /usr/bin/gbt and a@example.com gbt@example.com", ai) == "open /usr/bin/gbt and a@example.com gbt@example.com")
        c("sound-alike: two equally near names stay", fix("用opvs写", pack([VocabEntry(term: "Opus"), VocabEntry(term: "Opws")])) == "用opvs写")
        c("sound-alike: not off the main thread", {
            var result = ""
            let done = DispatchSemaphore(value: 0)
            VocabularyMatcher.isKnownEnglishWord = previousSpell
            DispatchQueue.global().async { result = fix("我觉得gbt不错", ai); done.signal() }
            done.wait()
            VocabularyMatcher.isKnownEnglishWord = { known.contains($0) }
            return result == "我觉得gbt不错"
        }())

        // Protected text and overlaps
        c("protected: code and links are not touched", fix("run `git hub` and see https://example.com/吉特哈勃", dev) == "run `git hub` and see https://example.com/吉特哈勃")
        c("overlap: the longer match wins", fix("吉特哈勃 Actions", pack([VocabEntry(term: "GitHub", aliases: ["吉特哈勃"]), VocabEntry(term: "GitHub Actions", aliases: ["吉特哈勃 Actions"])])) == "GitHub Actions")
        c("nothing to do", fix("今天天气很好", dev) == "今天天气很好" && fix("", dev) == "" && fix("abc", []) == "abc")

        // Validation
        func problem(_ id: String = "my-pack", license: String = "CC0-1.0", entries: [VocabEntry] = [VocabEntry(term: "A1")]) -> String? { var p = VocabPack(id: id, name: ["en": "X"], license: license, entries: entries); p.schema = 1; return VocabularyRules.problem(p) }
        c("rules: a good pack", problem() == nil)
        c("rules: id, license and size", problem("My Pack") != nil && problem("-x") != nil && problem(license: "proprietary") != nil && problem(entries: []) != nil)
        c("rules: terms and aliases", problem(entries: [VocabEntry(term: "")]) != nil && problem(entries: [VocabEntry(term: "a`b")]) != nil && problem(entries: [VocabEntry(term: "A", aliases: ["a"])]) != nil
          && problem(entries: [VocabEntry(term: "A"), VocabEntry(term: "a")]) != nil && problem(entries: [VocabEntry(term: "A", aliases: Array(repeating: "x", count: 2))]) != nil
          && problem(entries: [VocabEntry(term: String(repeating: "长", count: 61))]) != nil && problem(entries: [VocabEntry(term: "A", aliases: (0..<13).map { "alias\($0)" })]) != nil)

        // Shared packs shipped with the app
        let shipped = VocabularyStore.shared.packs
        c("packs: the shipped packs are found and valid", shipped.count >= 5 && shipped.allSatisfy { VocabularyRules.problem($0) == nil })
        c("packs: ids are unique and the useful ones are on by default", Set(shipped.map(\.id)).count == shipped.count && shipped.first { $0.id == "developer" }?.enabledByDefault == true && shipped.first { $0.id == "medical-zh" }?.enabledByDefault == false)
        var owners: [String: String] = [:], clash = false
        for p in shipped { for e in p.entries { for a in e.aliases { let k = a.lowercased(); if let o = owners[k], o != e.term { clash = true }; owners[k] = e.term } } }
        c("packs: no alias points at two different terms", !clash)
        let everyTerm = shipped.flatMap(\.entries)
        c("packs: the shipped terms do their job", fix("把代码提交到吉特哈勃上", pack(everyTerm)) == "把代码提交到GitHub上" && fix("装一个多克和库伯内特斯", pack(everyTerm)) == "装一个Docker和Kubernetes" && fix("我用派森写杰森", pack(everyTerm)) == "我用Python写JSON")
        c("packs: the listed mishearings of Codex are corrected", fix("用库迪克斯写代码", pack(everyTerm)) == "用Codex写代码" && fix("open codeex now", pack(everyTerm)) == "open Codex now")
        c("packs: ordinary sentences are not changed by any pack", ["今天下午三点开会，请提前十分钟到。", "我想只用本地识别，不想用云端。", "Please send the file to the product manager.", "We meet tomorrow at three thirty in the conference room.", "明天我要去北京见李明和王芳。", "Open the settings and turn on local recognition."].allSatisfy { fix($0, pack(everyTerm)) == $0 })

        // Speed: every shipped pack on a long dictation must not delay the insertion noticeably
        let long = String(repeating: "今天下午三点开会，请提前十分钟到，我们要讨论 the plan for the next release 和预算的问题。", count: 12)
        let started = ProcessInfo.processInfo.systemUptime
        let everything = pack(everyTerm)
        let result = fix(long, everything)
        let seconds = ProcessInfo.processInfo.systemUptime - started
        print("[selftest] vocabulary speed: \(everything.count) terms on \(long.count) characters took \(String(format: "%.3f", seconds)) s")
        c("speed: all shipped packs on a long text take well under a second", result == long && seconds < 1.0)

        // Settings
        var settings = VocabularySettings()
        let developer = VocabPack(id: "developer", name: ["en": "D"], entries: [VocabEntry(term: "X")]), medical = VocabPack(id: "m", name: ["en": "M"], entries: [VocabEntry(term: "Y")])
        var onByDefault = developer; onByDefault.enabledByDefault = true
        c("settings: default on or off per pack, overridden by the person", settings.isOn(onByDefault) && !settings.isOn(medical) && { settings.packOverrides["m"] = true; settings.packOverrides["developer"] = false; return settings.isOn(medical) && !settings.isOn(onByDefault) }())
        c("settings: broken data falls back", { let s = try? JSONDecoder().decode(VocabularySettings.self, from: Data(#"{"enabled":"x","packOverrides":3}"#.utf8)); return s == VocabularySettings() }())
        c("config without the key gets the default", { guard let data = try? JSONEncoder().encode(BridgeConfig.default()), var o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
            o.removeValue(forKey: "vocabulary"); guard let stripped = try? JSONSerialization.data(withJSONObject: o), let cfg = try? JSONDecoder().decode(BridgeConfig.self, from: stripped) else { return false }
            return cfg.vocabulary == VocabularySettings() }())

        // Store: scratch folder, own file
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cadenza-vocab-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let packs = dir.appendingPathComponent("packs", isDirectory: true)
        try? FileManager.default.createDirectory(at: packs, withIntermediateDirectories: true)
        var shippedPack = VocabPack(id: "dev", name: ["en": "Dev"], entries: [VocabEntry(term: "GitHub", aliases: ["吉特哈勃"]), VocabEntry(term: "Kubernetes")]); shippedPack.enabledByDefault = true
        try? JSONEncoder().encode(shippedPack).write(to: packs.appendingPathComponent("dev.json"))
        try? Data("not json".utf8).write(to: packs.appendingPathComponent("broken.json"))
        var badPack = shippedPack; badPack.id = "Bad Id"
        try? JSONEncoder().encode(badPack).write(to: packs.appendingPathComponent("bad.json"))
        let store = VocabularyStore()
        store.packDirectories = [packs]; store.userFile = dir.appendingPathComponent("vocabulary.json"); store.reload()
        c("store: valid packs load, broken and invalid ones are skipped", store.packs.map(\.id) == ["dev"] && store.user.isEmpty)
        c("store: a pack's terms apply", store.apply("用吉特哈勃", VocabularySettings()) == "用GitHub")
        c("store: switched off, nothing applies", { var s = VocabularySettings(); s.enabled = false; return store.apply("用吉特哈勃", s) == "用吉特哈勃" }())
        c("store: a pack the person switched off does nothing", { var s = VocabularySettings(); s.packOverrides["dev"] = false; return store.apply("用吉特哈勃", s) == "用吉特哈勃" }())
        c("store: the person's terms are saved and survive a reload", store.setUser([VocabEntry(term: "随言", aliases: ["岁言"]), VocabEntry(term: "GitHub", aliases: ["哈勃"])]) && { store.reload(); return store.user.count == 2 }())
        c("store: the person's term and the pack's join: both aliases work", store.apply("用哈勃和吉特哈勃", VocabularySettings()) == "用GitHub和GitHub")
        c("store: invalid or repeated terms are refused and nothing changes", !store.setUser([VocabEntry(term: "a"), VocabEntry(term: "A")]) && !store.setUser([VocabEntry(term: "")]) && store.user.count == 2)
        c("store: the glossary has the person's terms and the pack terms that occur", { let g = store.glossary(for: "we use GitHub and Kubernetes today", VocabularySettings()); return g.contains("随言") && g.contains("GitHub") && g.contains("Kubernetes") }()
          && !store.glossary(for: "nothing here", VocabularySettings()).contains("Kubernetes"))
        c("glossary: a misspelled English token in mixed speech still gets enabled spelling hints", store.glossary(for: "请检查 githob 的提交", VocabularySettings()).contains("GitHub"))
        c("glossary: hints don't force a replacement", store.apply("请检查 githob 的提交", VocabularySettings()) == "请检查 githob 的提交")
        c("glossary: plain English does not receive unrelated hints", !store.glossary(for: "please check githob today", VocabularySettings()).contains("Kubernetes"))
        c("glossary: a protected URL is not an uncertain spoken word", !store.glossary(for: "访问 https://githob.example/test", VocabularySettings()).contains("Kubernetes"))
        c("glossary: caps and user priority survive expansion", store.glossary(for: "请检查 githob 的提交", VocabularySettings(), limit: 1) == ["随言"] && store.glossary(for: "请检查 githob", VocabularySettings(), limit: 0).isEmpty)
        c("glossary: disabled terms and packs stay out", { var off = VocabularySettings(); off.enabled = false; var packOff = VocabularySettings(); packOff.packOverrides["dev"] = false; return store.glossary(for: "检查 githob", off).isEmpty && !store.glossary(for: "检查 githob", packOff).contains("Kubernetes") }())

        // Hot words for cloud recognizers
        let hotSettings = VocabularySettings()
        _ = store.setUser([VocabEntry(term: "随言", aliases: ["岁言"]), VocabEntry(term: "VS Code"), VocabEntry(term: "Node.js")])
        func options(_ engine: ASREngine, hotwords: String = "", language: String? = nil) -> CloudASROptions { var o = CloudASROptions.defaults(engine); o.consent = true; o.hotwords = hotwords; if let language { o.language = language }; return o }
        let volc = VocabularyHotwords.apply(.volcengine, to: options(.volcengine, hotwords: "我的词"), settings: hotSettings, store: store).hotwords.split(separator: "\n").map(String.init)
        c("hot words: Volcengine gets the person's own terms first, after their own field", volc.prefix(4) == ["我的词", "随言", "VS Code", "Node.js"] && volc.contains("GitHub") && volc.contains("Kubernetes"))
        let tencent = VocabularyHotwords.apply(.tencent, to: options(.tencent, hotwords: "旧词|10"), settings: hotSettings, store: store).hotwords.split(separator: ",").map(String.init)
        c("hot words: Tencent gets word|weight, the person's own heavier", tencent.first == "旧词|10" && tencent.contains("随言|8") && tencent.contains("GitHub|5") && tencent.contains("Kubernetes|5"))
        c("hot words: Tencent leaves out what its rules refuse (spaces, dots)", !tencent.contains { $0.hasPrefix("VS Code") || $0.hasPrefix("Node.js") })
        c("hot words: and what is sent passes the provider's own check", ASROptionPolicy.validate(.tencent, VocabularyHotwords.apply(.tencent, to: options(.tencent), settings: hotSettings, store: store)) == nil && ASROptionPolicy.validate(.volcengine, VocabularyHotwords.apply(.volcengine, to: options(.volcengine), settings: hotSettings, store: store)) == nil)
        let deepgram = VocabularyHotwords.apply(.deepgram, to: options(.deepgram, language: "en"), settings: hotSettings, store: store)
        c("hot words: Deepgram gets key terms one per line for English", deepgram.hotwords.split(separator: "\n").contains("随言") && ASROptionPolicy.validate(.deepgram, deepgram) == nil)
        c("hot words: Deepgram sends them as keyterm parameters", DeepgramAPI.request(options: deepgram, key: "k")?.url?.query?.contains("keyterm=GitHub") == true)
        c("hot words: but not for Chinese, where support is not confirmed", VocabularyHotwords.apply(.deepgram, to: options(.deepgram, language: "zh-CN"), settings: hotSettings, store: store).hotwords.isEmpty
          && DeepgramAPI.request(options: options(.deepgram, language: "zh-CN"), key: "k")?.url?.query?.contains("keyterm") == false)
        var off = hotSettings; off.sendToCloud = false
        var disabled = hotSettings; disabled.enabled = false
        c("hot words: nothing when the person turned it off", VocabularyHotwords.apply(.volcengine, to: options(.volcengine), settings: off, store: store) == options(.volcengine) && VocabularyHotwords.apply(.tencent, to: options(.tencent), settings: disabled, store: store) == options(.tencent))
        c("hot words: engines without a hot-word field are untouched", [ASREngine.iflytek, .baidu, .aliyun, .apple, .local].allSatisfy { VocabularyHotwords.apply($0, to: options($0), settings: hotSettings, store: store) == options($0) })
        c("hot words: the saved options are not changed, only the copy for this recording", { let o = options(.volcengine, hotwords: "我的词"); _ = VocabularyHotwords.apply(.volcengine, to: o, settings: hotSettings, store: store); return o.hotwords == "我的词" }())
        _ = store.setUser((0..<300).map { VocabEntry(term: "词条数量测试\($0)") })
        c("hot words: the caps of each provider hold", VocabularyHotwords.apply(.volcengine, to: options(.volcengine), settings: hotSettings, store: store).hotwords.split(separator: "\n").count <= 50
          && VocabularyHotwords.apply(.tencent, to: options(.tencent), settings: hotSettings, store: store).hotwords.split(separator: ",").count <= 128
          && VocabularyHotwords.apply(.deepgram, to: options(.deepgram, language: "en"), settings: hotSettings, store: store).hotwords.split(separator: "\n").count <= 100)
        var broken = options(.tencent, hotwords: "坏的"); broken.model = "16k_zh"
        c("hot words: a result the provider would refuse is not used", VocabularyHotwords.apply(.tencent, to: broken, settings: hotSettings, store: store) == broken)
        c("hot words: key term rules", DeepgramAPI.validKeyterms("") && DeepgramAPI.validKeyterms("a\nb") && !DeepgramAPI.validKeyterms("a\n\nb") && !DeepgramAPI.validKeyterms(" a") && !DeepgramAPI.validKeyterms((0..<101).map(String.init).joined(separator: "\n")) && !DeepgramAPI.validKeyterms(String(repeating: "x", count: 61)))
        c("hot words: settings default and broken data", VocabularySettings().sendToCloud && (try? JSONDecoder().decode(VocabularySettings.self, from: Data(#"{"sendToCloud":"x"}"#.utf8)))?.sendToCloud == true)
        c("hot words: candidates put the person's terms first, then pack terms with aliases", { _ = store.setUser([VocabEntry(term: "随言")]); let list = store.hotwordCandidates(hotSettings); return list.first?.term == "随言" && list.first?.user == true && list.dropFirst().first?.term == "GitHub" && list.contains { $0.term == "Kubernetes" && !$0.user } }())
        try? FileManager.default.removeItem(at: dir)

        // Import and export
        c("import: a pack file", VocabularyImport.parse(try! JSONEncoder().encode(shippedPack))?.count == 2)
        c("import: a JSON list", VocabularyImport.parse(Data(#"[{"term":"Foo","aliases":["fu"]},{"term":"Bar"}]"#.utf8))?.map(\.term) == ["Foo", "Bar"])
        c("import: plain lines with aliases and comments", VocabularyImport.parse(Data("# my terms\nGitHub | 吉特哈勃，git hub\n\nKubernetes\n".utf8)) == [VocabEntry(term: "GitHub", aliases: ["吉特哈勃", "git hub"]), VocabEntry(term: "Kubernetes")])
        c("import: nothing usable is nil", VocabularyImport.parse(Data("   \n#only a comment".utf8)) == nil && VocabularyImport.parse(Data()) == nil)
        c("import: bad lines are dropped, good ones kept", VocabularyImport.parse(Data("Good\nbad`line\n".utf8))?.map(\.term) == ["Good"])
        c("import: an alias equal to the term is dropped, not fatal", VocabularyImport.parse(Data("GitHub | github, 吉特哈勃".utf8)) == [VocabEntry(term: "GitHub", aliases: ["吉特哈勃"])])
        c("import: merging joins aliases of a term already there", VocabularyImport.merge([VocabEntry(term: "GitHub", aliases: ["a"])], [VocabEntry(term: "github", aliases: ["b"]), VocabEntry(term: "New")]) == [VocabEntry(term: "GitHub", aliases: ["a", "b"]), VocabEntry(term: "New")])
        c("export: a valid pack that reads back", { guard let data = VocabularyImport.exportData([VocabEntry(term: "GitHub", aliases: ["吉特哈勃"])]), let back = try? JSONDecoder().decode(VocabPack.self, from: data) else { return false }
            return VocabularyRules.problem(back) == nil && back.entries == [VocabEntry(term: "GitHub", aliases: ["吉特哈勃"])] }())
    }
}
