import AppKit
import Carbon.HIToolbox

enum SettingsPolishFixtures {
    /// Build 27: menu-bar only by default, grouped sidebar, new window size.
    static func runMenuBarAndSidebar(_ check:(String,Bool)->Void) {
        let old=try? JSONDecoder().decode(BridgeConfig.self,from:Data("{}".utf8))
        check("showDockIcon is false for an old config without the key",old?.showDockIcon == false)
        check("showDockIcon is false in the default configuration",BridgeConfig.default().showDockIcon == false)
        var on=BridgeConfig.default();on.showDockIcon=true
        let again=(try? JSONEncoder().encode(on)).flatMap{try? JSONDecoder().decode(BridgeConfig.self,from:$0)}
        check("showDockIcon true survives saving and loading",again?.showDockIcon == true)
        check("the trigger coordinator stays off in a config that has no such key",old?.triggerCoordinatorEnabled == false)
        check("Dock icon off means the accessory policy, on means regular",DockPresence.policy(showIcon:false) == .accessory && DockPresence.policy(showIcon:true) == .regular)
        for showDeveloper in [false,true] {
            let visible=MainTab.visible(showDeveloper:showDeveloper)
            let listed=MainTabSection.visible(showDeveloper:showDeveloper).flatMap(\.tabs)
            check("sidebar groups cover every visible tab exactly once (developer pages \(showDeveloper ? "shown":"hidden"))",listed.count == visible.count && Set(listed) == Set(visible))
            check("the Advanced header is \(showDeveloper ? "shown":"hidden") when the developer pages are \(showDeveloper ? "shown":"hidden")",MainTabSection.visible(showDeveloper:showDeveloper).contains{$0.group == .advanced} == showDeveloper)
        }
        check("every tab belongs to one sidebar group",MainTab.allCases.allSatisfy{tab in MainTabGroup.allCases.filter{$0.tabs.contains(tab)}.count == 1})
        check("sidebar group titles are localized",MainTabGroup.allCases.allSatisfy{!$0.title.hasPrefix("sidebar.group.")})
        check("settings window opens at 900x640 and shrinks to 760x520",MainWindowLayout.defaultSize == NSSize(width:900,height:640) && MainWindowLayout.minimumSize == NSSize(width:760,height:520))
    }
    private static func checkPlushSkins(_ check: (String, Bool) -> Void) {
        let suite = "PlushSkinTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite), TCC.isolated else {
            check("isolated skin preferences", false)
            return
        }
        let saved = PlushTheme.shared.skin
        defer {
            defaults.removePersistentDomain(forName: suite)
            PlushTheme.shared.select(saved)
        }
        let originalStyle = IndicatorStyle.current
        check("legacy installations keep sky without writing a preference",
              PlushTheme(defaults: defaults).skin == .sky && defaults.object(forKey: PlushTheme.key) == nil)
        defaults.set("unknown", forKey: PlushTheme.key)
        let theme = PlushTheme(defaults: defaults)
        check("unknown skin falls back to sky", theme.skin == .sky)
        let meter = WaveformView(frame: NSRect(x: 0, y: 0, width: 90, height: 28))
        meter.plush = true
        meter.push(0.72)
        let history = meter.levels
        let hud = CapsuleWindowController()
        hud.suppressPresentation = true
        hud.showRecognize()
        defer { hud.hide() }
        let swatches = PlushSkinPicker.samples
        check("each skin has one static 3x preview", swatches.count == PlushSkin.allCases.count &&
              swatches.values.allSatisfy { $0.width == 141 && $0.height == 171 })
        var texturesSeen = Set<Data>()
        for skin in PlushSkin.allCases {
            theme.select(skin)
            PlushTheme.shared.select(skin)
            let prefix = "skin " + skin.rawValue + " "
            check(prefix + "persists after reopening", PlushTheme(defaults: defaults).skin == skin)
            check(prefix + "keeps the indicator style and samples", IndicatorStyle.current == originalStyle && meter.levels == history)
            check(prefix + "retains caption layout", hud.inspectRecognitionCaption())
            let icons = SettingsArtwork.allCases.compactMap { $0.image(for: skin, compact: true) }
            check(prefix + "has a complete non-template icon set",
                  icons.count == SettingsArtwork.allCases.count && icons.allSatisfy { !$0.isTemplate })
            check(prefix + "reuses its microphone", icons.first === SettingsArtwork.microphone.image(for: skin, compact: true))
            let textures = PlushWaveform.textures(for: skin)
            check(prefix + "has three textures", textures.count == 3)
            guard let first = textures.first else { continue }
            if let data = first.dataProvider?.data { texturesSeen.insert(data as Data) }
            check(prefix + "reuses yarn", first === PlushWaveform.textures.first)
            let bars = meter.layer?.sublayers ?? []
            check(prefix + "updates an existing meter", AppearanceController.highContrast
                ? bars.allSatisfy { $0.contents == nil }
                : bars.contains { ($0.contents as AnyObject?) === first })
        }
        check("each skin supplies a different yarn", texturesSeen.count == PlushSkin.allCases.count)
        for code in AppLanguage.bundled {
            let keys = ["skin.title", "skin.hint"] + PlushSkin.allCases.map { "skin." + $0.rawValue }
            let names = keys.map { L10n.tr($0, language: code) }
            check("skin names and help are localized for " + code, Set(names).count == keys.count &&
                  names.allSatisfy { !$0.isEmpty && !$0.hasPrefix("skin.") })
        }
    }

    static func run(_ check:(String,Bool)->Void) {
        runMenuBarAndSidebar(check)
        checkPlushSkins(check)
        check("the bundled artwork contains every tile", SettingsArtwork.images.count == SettingsArtwork.allCases.count)
        let tabs = MainTab.allCases.compactMap { SettingsArtwork.artwork(for: $0.icon) }
        check("all sidebar tabs have distinct artwork", Set(tabs).count == MainTab.allCases.count)
        check("AI models use the layered artwork", SettingsArtwork.artwork(for: MainTab.aiModels.icon) == .layers)
        check("unknown settings symbols use the system fallback", SettingsArtwork.artwork(for: "unlisted") == nil)
        for parent:CGFloat in [520,560,820] {
            for screen:CGFloat in [700,900,1200] {
                let height=ProviderSheetLayout.height(parentHeight:parent,screenHeight:screen)
                check("sheet fits parent \(Int(parent)) and screen \(Int(screen))",height<=parent-24 && height<=screen-120 && height<=700 && height>=240)
            }
        }
        check("invalid geometry keeps a finite usable sheet",ProviderSheetLayout.height(parentHeight:.nan,screenHeight:.infinity).isFinite)
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("polish-fixture-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let store=ConfigStore(fileURL:root.appendingPathComponent("config.json"));_=store.save()
        let pipeline=VoicePipeline(configStore:store,input:InputSourceController());pipeline.selfTestMode=true
        _=NSApplication.shared
        let activations = NotificationCenter()
        var frontmost = true
        let controller = SettingsWindowController(activationCenter: activations, isFrontmost: { frontmost })
        controller.configStore = store
        controller.pipeline = pipeline
        var physicalDown:Set<UInt32>=[]
        controller.shortcutDownKeys={physicalDown}
        var begins=0,ends=0,saves=0
        controller.onBeginShortcutRecording={begins+=1};controller.onEndShortcutRecording={ends+=1}
        controller.onSaveModeShortcut={mode,spec,_ in
            saves+=1
            guard let spec else{return "fixture missing"}
            _=store.mutate{$0=$0.settingShortcut(mode:mode,candidate:spec,enabled:nil)}
            return store.save() ? nil:"fixture disk failure"
        }
        controller.showSwift(.shortcuts)
        controller.window?.ignoresMouseEvents=true
        let folderName=DataDirectory.customURL?.lastPathComponent ?? ""
        let titleDeadline=Date().addingTimeInterval(2)
        while Date()<titleDeadline && (controller.window?.title != MainTab.shortcuts.title || controller.window?.subtitle != folderName) {RunLoop.current.run(until:Date().addingTimeInterval(0.05))}
        check("window shows the page title, and the --data-dir folder name as subtitle only with --data-dir",controller.window?.title == MainTab.shortcuts.title && controller.window?.subtitle == folderName)
        let before=try? Data(contentsOf:root.appendingPathComponent("config.json"))
        controller.settingsModel?.onEditShortcut?("hold")
        controller.window?.attachedSheet?.ignoresMouseEvents=true
        check("SwiftUI Change opens existing native recorder and suspends listening callback",begins==1 && controller.window?.attachedSheet != nil)
        check("Save starts disabled without a candidate",!controller.shortcutEditorCanSave)
        controller.inspectActiveShortcutCandidate(store.config.trigger)
        check("candidate updates sheet text under SwiftUI hosting",controller.shortcutEditorText==HotkeySpecDisplay.string(store.config.trigger) && controller.shortcutEditorCanSave)
        controller.inspectShortcutCancellation()
        check("cancel restores listener callback without writing configuration",ends==1 && saves==0 && (try? Data(contentsOf:root.appendingPathComponent("config.json")))==before)
        controller.settingsModel?.onEditShortcut?("toggle")
        controller.inspectActiveShortcutCandidate(store.config.trigger)
        check("duplicate binding visibly disables Save",controller.shortcutEditorHasError && !controller.shortcutEditorCanSave)
        let key=HotkeySpec(keyCode:106,modifiers:0)
        controller.inspectActiveShortcutCandidate(key)
        check("valid independent toggle binding enables Save",!controller.shortcutEditorHasError && controller.shortcutEditorCanSave)
        physicalDown=[key.keyCode];controller.inspectSaveActiveShortcut()
        check("a still-held shortcut refuses saving without closing or persisting",saves==0 && controller.shortcutEditorHasError && controller.window?.attachedSheet != nil)
        physicalDown=[];controller.inspectActiveShortcutCandidate(key)
        check("release and a refreshed candidate restore Save",controller.shortcutEditorCanSave && !controller.shortcutEditorHasError)
        controller.inspectSaveActiveShortcut()
        check("save uses existing transaction callback and refreshes SwiftUI",saves==1 && ends==2 && store.config.toggleTrigger==key && controller.settingsModel?.toggleAvailable==true && controller.window?.attachedSheet == nil)
        check("UI shortcut changes do not enable the new trigger path",!store.config.triggerCoordinatorEnabled && !pipeline.hasActiveSession)
        // The two shortcuts are independent; setting one switches it on
        let spec = HotkeySpec(keyCode: 2, modifiers: UInt32(controlKey) | UInt32(optionKey))
        var base = BridgeConfig.default(); base.holdShortcutEnabled = true; base.toggleTrigger = nil; base.toggleShortcutEnabled = false; base.syncInputMode()
        let withTap = base.settingShortcut(mode: "toggle", candidate: spec, enabled: nil)
        check("setting the tap shortcut switches it on and leaves the hold shortcut on", withTap.toggleActive && withTap.holdShortcutEnabled && withTap.toggleTrigger == spec && !withTap.primaryIsToggle && withTap.inputMode == "hold")
        let holdOff = withTap.settingShortcut(mode: "hold", candidate: nil, enabled: false)
        check("switching hold off leaves only the tap shortcut, and the tap wording follows", holdOff.primaryIsToggle && holdOff.inputMode == "toggle" && holdOff.anyShortcutOn && holdOff.toggleActive)
        let removed = holdOff.settingShortcut(mode: "toggle", candidate: nil, enabled: nil)
        check("removing the tap shortcut clears and switches it off", removed.toggleTrigger == nil && !removed.toggleShortcutEnabled && !removed.toggleActive && !removed.anyShortcutOn && BridgeConfig.validate(removed).isEmpty)
        let holdBack = removed.settingShortcut(mode: "hold", candidate: BridgeConfig.default().trigger, enabled: nil)
        check("setting the hold shortcut again switches it back on", holdBack.holdShortcutEnabled && holdBack.anyShortcutOn && holdBack.inputMode == "hold")
        check("a stale tap switch without a key is not active", { var c = base; c.toggleShortcutEnabled = true; return !c.toggleActive && !c.anyShortcutOn == !c.holdShortcutEnabled }())
        // The translation shortcut
        let leftOption = HotkeySpec(keyCode: 58, modifiers: UInt32(optionKey)), rightOption = HotkeySpec(keyCode: 61, modifiers: UInt32(optionKey))
        let optionT = HotkeySpec(keyCode: 17, modifiers: UInt32(optionKey) | UInt32(controlKey) | UInt32(cmdKey) , modifierKeyCodes: [58, 59, 55])
        check("overlap: only the same key with the same modifiers; a combination that contains a lone Option is fine", ShortcutPolicy.overlaps(leftOption, leftOption) && ShortcutPolicy.overlaps(optionT, optionT) && !ShortcutPolicy.overlaps(leftOption, optionT) && !ShortcutPolicy.overlaps(optionT, leftOption) && !ShortcutPolicy.overlaps(leftOption, rightOption) && !ShortcutPolicy.overlaps(rightOption, optionT))
        var withTranslate = BridgeConfig.default(); withTranslate.trigger = leftOption; withTranslate.translate.target = "English"
        let translateSet = withTranslate.settingShortcut(mode: "translate", candidate: rightOption, enabled: nil)
        check("translation shortcut: set leaves hold and tap alone and is valid next to Left Option", translateSet.translate.trigger == rightOption && translateSet.trigger == leftOption && translateSet.holdShortcutEnabled == withTranslate.holdShortcutEnabled && translateSet.toggleTrigger == withTranslate.toggleTrigger && BridgeConfig.validate(translateSet).isEmpty)
        let translateSame = withTranslate.settingShortcut(mode: "translate", candidate: leftOption, enabled: nil)
        check("translation shortcut: the same key as dictation is refused", !BridgeConfig.validate(translateSame).isEmpty)
        check("translation shortcut: removing clears only it", translateSet.settingShortcut(mode: "translate", candidate: nil, enabled: nil).translate.trigger == nil && BridgeConfig.validate(translateSet.settingShortcut(mode: "translate", candidate: nil, enabled: nil)).isEmpty)
        let saved = (try? JSONEncoder().encode(translateSet)).flatMap { try? JSONDecoder().decode(BridgeConfig.self, from: $0) }
        check("translation shortcut: survives saving, and an older file without one loads", saved?.translate.trigger == rightOption && (try? JSONDecoder().decode(TranslateSettings.self, from: Data("{\"target\":\"English\"}".utf8)))?.trigger == nil)
        // Looser, still safe: a shortcut that is switched off cannot clash, VoiceOver's pair only matters with VoiceOver on,
        // and Command with Shift is allowed for keys that are not editing or app commands.
        var holdSwitchedOff = withTranslate; holdSwitchedOff.holdShortcutEnabled = false
        let optionL = HotkeySpec(keyCode: 37, modifiers: UInt32(optionKey) | UInt32(controlKey) | UInt32(cmdKey), modifierKeyCodes: [58, 59, 55])
        check("translation shortcut: a combination with Left Option is valid next to hold-to-talk on Left Option", ShortcutPolicy.basicReason(optionL, standardFunctionKeys: true, voiceOver: false) == nil && BridgeConfig.validate(withTranslate.settingShortcut(mode: "translate", candidate: optionL, enabled: nil)).isEmpty)
        check("translation shortcut: the very same key as a hold-to-talk that is switched off is fine, as one that is on is not", BridgeConfig.validate(holdSwitchedOff.settingShortcut(mode: "translate", candidate: leftOption, enabled: nil)).isEmpty && !BridgeConfig.validate(translateSame).isEmpty)
        let ctrlOpt = HotkeySpec(keyCode: 17, modifiers: UInt32(controlKey) | UInt32(optionKey)), cmdShiftL = HotkeySpec(keyCode: 37, modifiers: UInt32(cmdKey) | UInt32(shiftKey))
        check("shortcut rules: Control+Option is refused only while VoiceOver is on", ShortcutPolicy.basicReason(ctrlOpt, voiceOver: false) == nil && ShortcutPolicy.basicReason(ctrlOpt, voiceOver: true) != nil)
        check("shortcut rules: Command variants are independent, bare Command editing stays protected",
              ShortcutPolicy.basicReason(cmdShiftL, voiceOver: false) == nil && ShortcutPolicy.basicReason(HotkeySpec(keyCode: 37, modifiers: UInt32(cmdKey)), voiceOver: false) != nil
              && ShortcutPolicy.basicReason(HotkeySpec(keyCode: 17, modifiers: UInt32(cmdKey) | UInt32(shiftKey)), voiceOver: false) == nil && ShortcutPolicy.basicReason(HotkeySpec(keyCode: 8, modifiers: UInt32(cmdKey) | UInt32(shiftKey)), voiceOver: false) == nil)
        check("shortcut rules: Control or Option with a letter works; lone letters and Shift letters remain typing",
              ShortcutPolicy.basicReason(HotkeySpec(keyCode:17,modifiers:UInt32(optionKey)),voiceOver:false) == nil && ShortcutPolicy.basicReason(HotkeySpec(keyCode:17,modifiers:UInt32(controlKey)),voiceOver:false) == nil
              && ShortcutPolicy.basicReason(HotkeySpec(keyCode:17,modifiers:0),voiceOver:false) != nil && ShortcutPolicy.basicReason(HotkeySpec(keyCode:17,modifiers:UInt32(shiftKey)),voiceOver:false) != nil)
        // Reproduce recording -> enabled Save -> persistence with actual NSEvent objects on the production handler.
        for (code,flags) in [(UInt16(17),NSEvent.ModifierFlags.option),(5,.control),(8,[.command,.shift]),(9,[.command,.option])] {
            controller.settingsModel?.onEditShortcut?("translate")
            let expected=HotkeySpec(keyCode:UInt32(code),modifiers:ShortcutPolicy.carbon(flags))
            let event=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:flags,timestamp:0,windowNumber:controller.window?.windowNumber ?? 0,context:nil,characters:"",charactersIgnoringModifiers:"",isARepeat:false,keyCode:code)!
            controller.inspectShortcutEvent(event)
            if code == 17 {
                physicalDown=[61];controller.inspectSaveActiveShortcut()
                check("a held opposite-side Option still refuses translation Save",controller.shortcutEditorHasError && controller.window?.attachedSheet != nil && store.config.translate.trigger != expected)
                physicalDown=[];controller.inspectShortcutEvent(event)
            }
            check("translation recorder accepts \(HotkeySpecDisplay.string(expected)) without physical-side metadata",controller.shortcutEditorCanSave && !controller.shortcutEditorHasError && controller.shortcutEditorText==HotkeySpecDisplay.string(expected))
            let repeated=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[.command],timestamp:0,windowNumber:0,context:nil,characters:"c",charactersIgnoringModifiers:"c",isARepeat:true,keyCode:8)!
            controller.inspectShortcutEvent(repeated)
            check("translation recorder ignores repeat events",controller.shortcutEditorCanSave && controller.shortcutEditorText==HotkeySpecDisplay.string(expected))
            controller.inspectSaveActiveShortcut()
            check("translation recorder saves and reloads \(HotkeySpecDisplay.string(expected))",store.config.translate.trigger==expected && ConfigStore(fileURL:root.appendingPathComponent("config.json")).config.translate.trigger==expected && controller.window?.attachedSheet == nil)
            for sides:Set<UInt32> in [Set(flags.contains(.option) ? [58]:flags.contains(.control) ? [59]:[55,56]),Set(flags.contains(.option) ? [61]:flags.contains(.control) ? [62]:[54,60])] {
                var down=sides
                // Command+Option needs both modifiers, on either side.
                if flags.contains(.command) && flags.contains(.option) {down.insert(sides.contains(58) ? 55:54)}
                down.insert(UInt32(code))
                var cycle=DualShortcutCycle(hold:expected,toggle:nil)
                check("recorded combination starts from either modifier side",cycle.event(type:.keyDown,code:UInt32(code),modifiers:expected.modifiers,down:down)==[.holdStart])
                check("recorded combination repeat does not start twice",cycle.event(type:.keyDown,code:UInt32(code),modifiers:expected.modifiers,down:down,repeatKey:true).isEmpty)
                down.remove(UInt32(code))
                check("recorded combination releases once",cycle.event(type:.keyUp,code:UInt32(code),modifiers:expected.modifiers,down:down)==[.holdEnd])
            }
        }
        controller.settingsModel?.onEditShortcut?("translate")
        controller.inspectActiveShortcutCandidate(store.config.trigger)
        check("translation recorder still refuses a duplicate dictation binding",controller.shortcutEditorHasError && !controller.shortcutEditorCanSave)
        controller.inspectShortcutCancellation()
        let screenshotKey=HotkeySpec(keyCode:17,modifiers:UInt32(optionKey))
        _=store.mutate{$0.screenshot.trigger=screenshotKey};_=store.save()
        controller.settingsModel?.onEditShortcut?("translate")
        controller.inspectActiveShortcutCandidate(screenshotKey)
        check("translation recorder refuses a screenshot binding before saving",controller.shortcutEditorHasError && !controller.shortcutEditorCanSave)
        controller.inspectShortcutCancellation()
        check("screenshot recorder refuses a translation binding regardless of recorded sides",ScreenshotShortcutValidation.problem(for:HotkeySpec(keyCode:9,modifiers:UInt32(cmdKey|optionKey),modifierKeyCodes:[55,58]),config:store.config,policy:{_ in nil}) != nil)
        check("shortcut rules: there are always suggestions to offer", ShortcutPolicy.suggestions(limit: 3) { ShortcutPolicy.basicReason($0, standardFunctionKeys: true, voiceOver: false) == nil }.count == 3)
        // Simulate switching apps without taking focus from the user. Verify the
        // actual observer, sheet and save callback, including a stale save attempt.
        let priorEnds = ends, priorSaves = saves
        let previous = try? Data(contentsOf: root.appendingPathComponent("config.json"))
        controller.settingsModel?.onEditShortcut?("toggle")
        controller.inspectActiveShortcutCandidate(key)
        activations.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        check("activation while still frontmost preserves the shortcut candidate",
              controller.shortcutEditorCanSave && controller.window?.attachedSheet != nil && ends == priorEnds)
        frontmost = false
        activations.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        controller.inspectSaveActiveShortcut()
        check("leaving the app cancels once and a stale Save cannot write the shortcut",
              controller.window?.attachedSheet == nil && !controller.shortcutEditorCanSave &&
              ends == priorEnds + 1 && saves == priorSaves && previous != nil &&
              (try? Data(contentsOf: root.appendingPathComponent("config.json"))) == previous)
        frontmost = true
        controller.settingsModel?.onEditShortcut?("toggle")
        controller.inspectActiveShortcutCandidate(key)
        check("shortcut editing resumes after returning to the app", controller.shortcutEditorCanSave)
        controller.inspectShortcutCancellation()
        controller.window?.close()
    }
}
