import Foundation

enum RecognitionLanguageFixtures {
    /// A fixed list, so that the result does not depend on the Mac that runs the checks.
    private static let supported = ["de-AT", "de-DE", "en-GB", "en-IN", "en-US", "es-ES", "es-MX", "es-US", "fr-CA", "fr-FR", "it-IT", "ja-JP", "ko-KR", "pt-BR", "pt-PT", "ru-RU", "sv-SE", "yue-CN", "zh-CN", "zh-HK", "zh-TW"]

    static func run(_ c: (String, Bool) -> Void) {
        let cases: [([String], String)] = [
            (["zh-Hans-CN"], "zh-CN"), (["zh-Hans-US"], "zh-CN"), (["zh-Hant-TW"], "zh-TW"), (["zh-Hant-HK"], "zh-HK"), (["zh-HK"], "zh-HK"), (["zh-Hant-US"], "zh-TW"),
            (["yue-Hant-HK"], "zh-HK"), (["yue-Hans-CN"], "yue-CN"),
            (["en-US"], "en-US"), (["en-GB"], "en-GB"), (["en-CN"], "en-US"), (["ja-JP"], "ja-JP"), (["ko-US"], "ko-KR"),
            (["de-AT"], "de-AT"), (["de-LU"], "de-DE"), (["es-ES"], "es-ES"), (["es-419"], "es-MX"), (["es-AR"], "es-MX"),
            (["pt-PT"], "pt-PT"), (["pt-BR"], "pt-BR"), (["fr-CA"], "fr-CA"), (["ru-RU"], "ru-RU"), (["sv-FI"], "sv-SE"),
            (["fi-FI", "ja-JP"], "ja-JP"), (["en-CN", "zh-Hans-CN"], "en-US"), (["fi-FI"], "en-US"), ([""], "en-US"),
        ]
        for (preferred, expected) in cases {
            c("识别语言：系统语言 \(preferred.joined(separator: ",")) 的默认值是 \(expected)", RecognitionLanguage.preferred(preferred, supported: supported) == expected)
        }
        c("识别语言：下划线写法同样识别", RecognitionLanguage.preferred(["ja_JP"], supported: ["ja_JP"]) == "ja-JP")
        c("识别语言：拿不到支持列表时用该语言的常用地区", RecognitionLanguage.preferred(["fr-BE"], supported: []) == "fr-BE" && RecognitionLanguage.preferred(["ja"], supported: []) == "ja-JP")

        func initial(_ preferred: String) -> BridgeConfig { BridgeConfig.initial(customFolder: nil, preferredLanguages: [preferred], supportedLocales: supported) }
        let japanese = initial("ja-JP"), english = initial("en-US"), chinese = initial("zh-Hans-CN")
        c("识别语言：新设置按系统语言", japanese.recognitionLocale == "ja-JP" && chinese.recognitionLocale == "zh-CN" && chinese.iflytekLanguage == "zh_cn" && BridgeConfig.validate(japanese).isEmpty)
        c("识别语言：英文系统的新设置里讯飞语言也是英文", english.recognitionLocale == "en-US" && english.iflytekLanguage == "en_us" && japanese.iflytekLanguage == "zh_cn")
        c("识别语言：没有系统语言时保持原默认值", BridgeConfig.initial(customFolder: nil).recognitionLocale == "zh-CN")

        let options = RecognitionLanguage.options(current: "xx_YY", supported: supported, interfaceLanguage: "en")
        c("识别语言：设置里的选项含当前值，按名称排序且不重复",
          options.contains { $0.id == "xx-YY" } && Set(options.map(\.id)).count == supported.count + 1 && options.first { $0.id == "ja-JP" }?.name.hasPrefix("Japanese") == true)

        c("识别语言：选项名称首字母大写", RecognitionLanguage.options(current: "ru-RU", supported: supported, interfaceLanguage: "ru").allSatisfy { $0.name.first?.isUppercase == true })

        c("识别语言：本机可识别的语言按实际能力筛选", RecognitionLanguage.onDevice(supported) { $0.hasPrefix("en-") } == ["en-GB", "en-IN", "en-US"])
        func blocks(engine: String = "apple", mic: Bool = true, speech: Bool = true, onDevice: Bool = false, allowCloud: Bool = false) -> Bool {
            RecognitionLanguage.blocksBuiltIn(engine: engine, mic: mic, speech: speech, onDevice: onDevice, allowCloud: allowCloud)
        }
        c("识别语言：只有语言本机不支持且未允许联网时，向导才提示换语言",
          blocks() && !blocks(onDevice: true) && !blocks(allowCloud: true) && !blocks(mic: false) && !blocks(speech: false) && !blocks(engine: "local"))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("recognition-language-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("config.json")
        let first = ConfigStore(fileURL: file, initial: japanese)
        c("识别语言：已有设置不随系统语言改变", first.config.recognitionLocale == "ja-JP" && ConfigStore(fileURL: file, initial: english).config.recognitionLocale == "ja-JP")

        let sheet = ProviderSettingsDraft(store: first, engine: .iflytek, busy: { false }, changed: {}, writer: ASRSettingsFixtures.Credentials(), read: { _ in "" }, has: { _ in true }, own: { _ in "x" })
        sheet.options.consent = true
        c("识别语言：保存讯飞配置但没改语言时，识别语言不变", sheet.save() && first.config.recognitionLocale == "ja-JP")
        sheet.recognitionLanguage = "en_us"
        c("识别语言：在讯飞配置里改语言时，识别语言跟着改", sheet.save() && first.config.recognitionLocale == "en-US" && first.config.iflytekLanguage == "en_us")

        let pipeline = VoicePipeline(configStore: first, input: InputSourceController())
        pipeline.selfTestMode = true
        let model = SettingsModel(store: first, pipeline: pipeline)
        model.sync()
        model.setRecognitionLocale("zh-TW")
        c("识别语言：设置页选择后保存，中文同时用于讯飞", model.recognitionLocale == "zh-TW" && ConfigStore(fileURL: file).config.recognitionLocale == "zh-TW" && first.config.iflytekLanguage == "zh_cn")
        model.setRecognitionLocale("de-DE")
        c("识别语言：讯飞不支持的语言不改讯飞设置", ConfigStore(fileURL: file).config.recognitionLocale == "de-DE" && first.config.iflytekLanguage == "zh_cn")
        // Offline fallback: a Chinese and English model behind a cloud service that follows the recognition language.
        let chineseOnly = LocalModelCatalog.builtin.filter { $0.id == "paraformer-zh-int8" }
        _ = first.mutate { $0.engine = "openai"; $0.recognitionLocale = "zh-CN"; $0.localModel.enabled = true; var o = $0.options(.openai); o.language = "multi"; $0.setOptions(.openai, o) }
        model.sync()
        func has() -> Bool { RecognitionLanguage.hasLocalModel(first.config, ready: chineseOnly, supported: true) }
        c("识别语言：中文时云端服务有本机兜底模型", chineseOnly.count == 1 && has())
        model.setRecognitionLocale("ja-JP", ready: chineseOnly, supported: true)
        c("识别语言：换语言后兜底模型不再适用时给出提示和原语言", !has() && model.languageToReturnTo(ready: chineseOnly, supported: true) == "zh-CN")
        model.setRecognitionLocale("ko-KR", ready: chineseOnly, supported: true)
        c("识别语言：继续换语言时仍记着有兜底的那一种", model.languageToReturnTo(ready: chineseOnly, supported: true) == "zh-CN")
        model.setRecognitionLocale("zh-CN", ready: chineseOnly, supported: true)
        c("识别语言：换回后提示消失", has() && model.languageToReturnTo(ready: chineseOnly, supported: true) == nil)
        _ = first.mutate { $0.engine = "apple" }
        model.sync()
        model.setRecognitionLocale("ja-JP", ready: chineseOnly, supported: true)
        c("识别语言：用 Mac 自带识别时没有本机模型可丢，不提示", model.languageToReturnTo(ready: chineseOnly, supported: true) == nil)

        _ = first.mutate { $0.iflytekLanguage = "auto" }
        model.setRecognitionLocale("en-GB")
        c("识别语言：讯飞设为自动时保持自动", first.config.recognitionLocale == "en-GB" && first.config.iflytekLanguage == "auto")
    }
}
