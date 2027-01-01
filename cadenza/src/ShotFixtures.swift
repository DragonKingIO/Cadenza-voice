import AppKit
import Translation

extension ScreenshotFixtures {
    static func inlineTranslation(_ c: (String, Bool) -> Void) {
        let old = try? JSONDecoder().decode(ScreenshotSettings.self, from: Data("{}".utf8))
        c("Screenshot translation defaults to on-device without permissions", old?.translation == ShotPreferences())
        let fake = FakeTransport()
        var saved = ScreenshotSettings()
        saved.translation.engine = .deepl
        saved.translation.textPermission = "deepl"
        saved.ocrFallback = false
        let blockedNetwork = FakeTransport()
        var askedForKey = false
        for provider in OCRProvider.allCases {
            saved.ocrEngine = provider.rawValue
            saved.ocrConsent[provider.rawValue] = true
            let router = OCRRouter(settings: saved, locked: { true }, credentials: { _ in askedForKey = true; return ["apikey":"fake"] }, transport: blockedNetwork)
            c("Local lock prevents credential lookup and engine creation for " + provider.rawValue,
              router.cloudBlocker(provider) != nil && router.cloudEngine(for: provider) == nil &&
              !askedForKey && router.shotService.options.engine == .device &&
              saved.effectiveForCapture(locked: true, profiles: []).ocrEngine == "vision")
        }
        let privateRouter = OCRRouter(settings: saved, locked: { true }, transport: blockedNetwork)
        let testImage = textImage("Hello World", size: 54)
        let onDevice = try? waitFor(40) { try await privateRouter.recognize(testImage) }?.get()
        c("Local lock reads the image locally even with saved uploads and fallback off",
          onDevice?.engine == "vision" && onDevice?.text.lowercased().contains("hello") == true && blockedNetwork.requests.isEmpty)
        c("Temporary lock preserves the previous selection", saved.effectiveForCapture(locked: false, profiles: []) == saved && saved.translation.engine == .deepl)
        saved.translation.engine = .model; saved.ocrEngine = ShotService.visionID
        saved.translation.profile = "test"; saved.translation.visionProfile = "test"
        let remote = LLMProfile(id: "test", name: "test", preset: "custom", baseURL: "https://example.invalid/v1", model: "test", consent: true)
        let lockedRemote = saved.effectiveForCapture(locked: true, profiles: [remote])
        c("Local lock replaces remote vision and translation profiles", lockedRemote.ocrEngine == "vision" && lockedRemote.translation.engine == .device)
        var loopback = remote; loopback.baseURL = "http://localhost:11434/v1"
        c("An explicitly selected loopback model stays available under the lock", saved.effectiveForCapture(locked: true, profiles: [loopback]) == saved)
        var p = LLMProfile(id: "test", name: "test", preset: "custom", baseURL: "https://example.invalid/v1", model: "test", consent: true)
        var prefs = ShotPreferences()
        prefs.engine = .model; prefs.profile = p.id; prefs.visionProfile = p.id
        prefs.target = "zh-Hans"; prefs.font = "Helvetica"
        let image = baseImage(240, 120)
        func service() -> ShotService { ShotService(options: prefs, profiles: [p], transport: fake, locked: { false }, key: { _ in "fixture:fx" }) }
        func translated() -> [String]? {
            let client = service()
            return try? waitFor { try await client.translate(["First","Second"], target: "zh-Hans") }?.get()
        }
        func scan() -> OCRResult? {
            let client = service()
            return try? waitFor { try await client.readImage(image) }?.get()
        }
        c("Explicit permissions required before either model request", translated() == nil && scan() == nil && fake.requests.isEmpty)
        prefs.textPermission = prefs.permission([p], image: false)
        c("Text permission never grants image upload", scan() == nil && fake.requests.isEmpty)
        fake.enqueue(#"{"choices":[{"message":{"content":"{\"1\":\"乙\",\"0\":\"甲\"}"}}]}"#)
        c("Reordered JSON keys retain the line-to-box association", translated() == ["甲","乙"])
        c("Only text reaches translation", fake.requests.count == 1 && fake.bodyString(0).contains("First") && !fake.bodyString(0).contains("image_url"))
        fake.enqueue(#"{"choices":[{"message":{"content":"{\"1\":\"乙\"}"}}]}"#)
        c("Incomplete replies cannot overwrite a crop", translated() == nil)
        prefs.imagePermission = prefs.permission([p], image: true)
        fake.enqueue(#"{"choices":[{"message":{"content":"First\nSecond"}}]}"#)
        let scanned = scan()
        c("Vision profile receives one image and returns selectable text", fake.requests.count == 3 && fake.bodyString(2).contains("image_url") && scanned?.lines.count == 2 && scanned?.hasBoxes == false)
        p.baseURL = "https://other.invalid"
        c("Changing an endpoint invalidates both permissions", scan() == nil && translated() == nil && fake.requests.count == 3)
        var changed = prefs
        changed.invalidateChangedProfiles([p])
        p.baseURL = "https://example.invalid/v1"
        changed.invalidateChangedProfiles([p])
        c("Returning to a former endpoint never restores revoked grants", changed.textPermission.isEmpty && changed.imagePermission.isEmpty)
        prefs.engine = .deepl
        c("Changing provider requires explicit text consent", translated() == nil && fake.requests.count == 3)
        prefs.textPermission = "deepl"
        var locked = service(); locked.locked = { true }
        let blocked = try? waitFor { try await locked.translate(["private"], target: "zh-Hans") }?.get()
        c("Local-only mode blocks even a previously authorized API", blocked == nil && fake.requests.count == 3)
        fake.enqueue(#"{"translations":[{"text":"甲"},{"text":"乙"}]}"#)
        c("DeepL ordered batch and free endpoint", translated() == ["甲","乙"] && fake.requests.last?.url?.host == "api-free.deepl.com")
        fake.enqueue(#"{"translations":[{"text":"甲"}]}"#)
        c("Reject truncated API replies", translated() == nil)
        var initial = ScreenshotSettings(); initial.translation = prefs
        let batches = FakeTransport()
        var multi = service()
        multi.transport = batches
        multi.current = {
            var live = initial
            if !batches.requests.isEmpty { live.translation.textPermission = "" }
            return (live, [])
        }
        let batch = Array(repeating: ["text":"ok"], count:24)
        batches.enqueue(String(decoding: (try? JSONSerialization.data(withJSONObject:["translations":batch])) ?? Data(), as: UTF8.self))
        let interrupted = try? waitFor { try await multi.translate(Array(repeating:"a", count:25), target:"en") }?.get()
        c("Revoking consent after line 24 prevents sending the remaining text", interrupted == nil && batches.requests.count == 1)
        prefs.imagePermission = prefs.permission([p], image:true)
        fake.enqueue(#"{"choices":[{"message":{"content":""}}]}"#)
        let blank = scan()
        c("An empty transcription permits a local barcode scan", blank?.isEmpty == true && blank?.lines.isEmpty == true)
        fake.enqueue(#"{"choices":[{"message":{"content":[{"other":1}]}}]}"#)
        c("Malformed vision parts are not empty transcriptions", scan() == nil)
        var revoked = service()
        let before = fake.requests.count
        revoked.current = {
            var live = initial; live.ocrEngine = ShotService.visionID
            live.translation = prefs
            var profile = p; profile.consent = false
            return (live,[profile])
        }
        let denied = try? waitFor { try await revoked.readImage(image) }?.get()
        c("Current model consent is required even after capture", denied == nil && fake.requests.count == before)
        let restored = try? JSONDecoder().decode(ScreenshotSettings.self, from: JSONEncoder().encode(initial))
        c("Font, target and provider settings survive a restart", restored == initial)
        let line = OCRLine(text: "Text", box: CGRect(x: 0.125, y: 0.5, width: 0.25, height: 0.25))
        let overlay = try? ShotOverlay.render(image, lines: [line], translated: ["Test"], target: "en", font: prefs.font)
        c("Rendered translation carries selectable text and bounds", overlay?.regions.first?.text == "Test" &&
          overlay?.regions.first.map { CGRect(x: 0, y: 0, width: 1, height: 1).contains($0.box) && !$0.box.isEmpty } == true)
        c("Bottom-left OCR coordinates map to top-left crop pixels", ShotOverlay.frame(line.box, in: CGSize(width: 240, height: 120)) == CGRect(x: 30, y: 30, width: 60, height: 30))
        c("Missing coordinates do not replace the crop", (try? ShotOverlay.render(image, lines: [OCRLine(text:"A", box:.zero)], translated:["B"], target:"en", font:"")) == nil)
        if let rendered = overlay?.image, let pixels = PixelSampler(rendered) {
            c("Only the target area changes", isRed(pixel(rendered, 4, 4)) && isGreen(pixel(rendered, 160, 80)) && isBlue(pixel(rendered, 48, 86)))
            c("Translated text is visible in its original rectangle", (30..<60).contains { y in (30..<90).contains { x in (pixels.color(x: x,y: y)?.r ?? 0) > 120 } })
            let exported = ScreenshotRenderer.render(display: image, effects: nil, selection: CGRect(x:0,y:0,width:120,height:60), scale: 2, objects: [], translatedCrop: rendered)
            c("Retina export preserves the overlay", exported.map { ScreenshotRenderer.pngData($0) == ScreenshotRenderer.pngData(rendered) } == true)
        } else { c("Render translated crop", false) }
        // Keep point size and line wrapping testable independently of any installed model.
        let page = bitmapContext(480, 190)
        for x in 0..<480 {
            let shade = 0.2 + 0.6 * CGFloat(x) / 480
            page.setFillColor(CGColor(gray: shade, alpha: 1))
            page.fill(CGRect(x:x, y:0, width:1, height:190))
        }
        page.setFillColor(CGColor(gray:1, alpha:1))
        page.fill(CGRect(x:230, y:0, width:4, height:190))
        page.fillEllipse(in:CGRect(x:10,y:143,width:18,height:18))
        page.fill(CGRect(x:44,y:144,width:90,height:16))
        let gradient = page.makeImage()!
        if let sampler = PixelSampler(gradient) {
            let source = CGRect(x:40,y:20,width:110,height:32)
            let column = CGRect(x:250,y:5,width:196,height:156)
            let phrase = "Save your changes before closing this window."
            let wrapped = ShotOverlay.layout(phrase, in:source, obstacles:[column], pixels:sampler, family:"")
            c("Long text wraps above a readable size and respects column boundaries",
              wrapped.height > source.height && wrapped.font.pointSize >= 12 && wrapped.rect.maxX <= 230)
            let fixed = ShotOverlay.layout(phrase, in:source, obstacles:[CGRect(x:150,y:0,width:300,height:190)], pixels:sampler, family:"")
            c("Unselected OCR boxes reserve their own space", fixed.rect.maxX <= 150 && fixed.rect.maxY <= 190)
            let item = OCRLine(text:"• Save", box:CGRect(x:0,y:138.0/190,width:150.0/480,height:32.0/190))
            let out = try? ShotOverlay.render(gradient, lines:[item], translated:["• OK"], target:"en", font:"")
            if let out, let after = PixelSampler(out.image) {
                c("A leading bullet recognized as part of the label retains its original pixels",
                  after.color(x:19,y:37)?.r == sampler.color(x:19,y:37)?.r)
                let a = after.color(x:95,y:38)?.r ?? 0, b = after.color(x:130,y:38)?.r ?? 0
                c("Gradient restoration follows the underlying panel", b > a + 5 && b < 140)
                c("Translated text remains copyable in full", out.text == "• OK")
            } else { c("Restore a label on a gradient", false) }
        } else { c("Sample gradient crop", false) }
        if #available(macOS 15, *) {
            let warmup = waitFor(5) { () -> Bool in
                var count = 0
                let ready = try await ShotDevice.confirmInstallation {
                    count += 1
                    return count == 1 ? .supported : .installed
                }
                var unsupported = 0
                let missing = try await ShotDevice.confirmInstallation { unsupported += 1; return .unsupported }
                return ready && count == 2 && !missing && unsupported == 1
            }
            c("Recheck stale availability but stop at an unsupported language", (try? warmup?.get()) == true)
            let cancelled = waitFor(5) { () -> Bool in
                let attempt = Task { () -> Bool in
                    var count = 0
                    do {
                        _ = try await ShotDevice.confirmInstallation {
                            count += 1
                            withUnsafeCurrentTask { $0?.cancel() }
                            return .installed
                        }
                        return false
                    } catch { return error is CancellationError && count == 1 }
                }
                return await attempt.value
            }
            c("Cancelling during the status check prevents the second translation", (try? cancelled?.get()) == true)
            c("No language is forced for an empty or numeric selection",
              ShotDevice.recoverySource([]) == nil && ShotDevice.recoverySource(["12345"]) == nil)
            c("A mixed-language selection cannot be retried as one source",
              ShotDevice.recoverySource(["The meeting starts tomorrow morning.", "明天上午九点开始开会。"]) == nil)
        }
        if #available(macOS 26, *), ProcessInfo.processInfo.environment["CADENZA_TEST_INSTALLED_TRANSLATION"] == "1" {
            let sample = textImage("Meeting at 9 AM", size: 52)
            let output = try? waitFor(45) {
                let result = try await VisionOCREngine().recognize(sample)
                let session = TranslationSession(installedSource: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "zh-Hans"))
                let text = try await ShotDevice.translate(result.lines.map(\.text), using: session)
                return try ShotOverlay.render(sample, lines: result.lines, translated: text, target: "zh-Hans", font: "")
            }?.get()
            c("Real Vision and installed Apple translation produce Chinese in the crop", output?.text.range(of: "[一-龥]", options: .regularExpression) != nil && output?.image.width == sample.width)
            if let dir = DataDirectory.customURL, let image = output?.image, let png = ScreenshotRenderer.pngData(image) {
                try? png.write(to: dir.appendingPathComponent("synthetic-overlay.png"))
            }
            let localRetry = waitFor(45) { () -> Bool in
                let session = TranslationSession(installedSource: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "zh-Hans"))
                var calls = 0
                let result = try await ShotDevice.withRecovery(["Meeting at 9 AM"], using: session) { current in
                    calls += 1
                    if calls == 1 { throw TranslationError.notInstalled }
                    guard current !== session, !current.canRequestDownloads else { return [] }
                    return [try await current.translate("Meeting at 9 AM").targetText]
                }
                return calls == 2 && result.first?.range(of: "[一-龥]", options: .regularExpression) != nil
            }
            c("An installed pair can recover through a fresh download-free session", (try? localRetry?.get()) == true)
            let bounded = waitFor(20) { () -> Bool in
                let session = TranslationSession(installedSource: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "zh-Hans"))
                for (failure, expected) in [(TranslationError.notInstalled, 2), (.alreadyCancelled, 1), (.unsupportedLanguagePairing, 1), (.internalError, 1)] {
                    var calls = 0
                    do {
                        _ = try await ShotDevice.withRecovery(["Meeting at 9 AM"], using: session) { _ in
                            calls += 1
                            throw failure
                        }
                        return false
                    } catch { if !(failure ~= error) || calls != expected { return false } }
                }
                return true
            }
            c("No translation retry loop, cancellation revival or retry of unrelated errors", (try? bounded?.get()) == true)
            if let image = output?.image, let png = ScreenshotRenderer.pngData(image) {
                try? png.write(to: AppPaths.supportDir.appendingPathComponent("synthetic-overlay.png"))
            }
        }
    }
}
