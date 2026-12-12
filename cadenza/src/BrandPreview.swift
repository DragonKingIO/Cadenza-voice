import AppKit
import SwiftUI

/// Read-only rendering, with temporary config, no shortcut listeners, no recording or network.
enum BrandPreview {
    static func render(page:String,output:String)->Int32 {
        if page.hasPrefix("onboarding-"),let step=Int(page.dropFirst(11)) {return renderOnboarding(step:step,output:output)}
        if page.hasPrefix("permission-guide-"),let permission=GuidedPermission(rawValue:String(page.dropFirst(17))) {return renderPermissionGuide(permission,output:output)}
        if page.hasPrefix("launch-location-"),let location=LaunchLocation(rawValue:String(page.dropFirst(16))),location != .fine {return renderLaunchLocation(location,output:output)}
        if page.hasPrefix("capsule-") {return renderCapsule(stage:String(page.dropFirst(8)),output:output)}
        let provider=page.hasPrefix("provider-") ? ASREngine(rawValue:String(page.dropFirst(9))):nil
        guard let tab=MainTab(rawValue:page) ?? (provider != nil || page == "engines-local" ? .engines:page == "ocr-sheet" ? .ocr:page == "shortcut-editor" ? .shortcuts:nil) else{return 2}
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("brand-preview-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let app=NSApplication.shared;app.setActivationPolicy(.regular)
        let store=ConfigStore(fileURL:root.appendingPathComponent("config.json"))
        _=store.mutate{$0.engine="apple";$0.hasSeenOnboarding=true;$0.triggerCoordinatorEnabled=false;$0.appearanceMode=CommandLine.arguments.contains("--preview-brand-theme=dark") ? "dark":"light"}
        let pipeline=VoicePipeline(configStore:store,input:InputSourceController());pipeline.selfTestMode=true
        let controller=SettingsWindowController();controller.configStore=store;controller.pipeline=pipeline
        if page == "engines-local" {
            // 演示数据：只改显示状态，不下载、不写盘
            let id=LocalModelCatalog.builtin[0].id
            switch CommandLine.arguments.first(where:{$0.hasPrefix("--preview-local-state=")})?.split(separator:"=").last.map(String.init) {
            case "downloading": LocalModelCenter.shared.previewStates=[id:.downloading(done:71_300_000,total:163_646_737)]
            case "installed": LocalModelCenter.shared.previewStates=[id:.installed(version:"1.0.0")];_=store.mutate{$0.engine="local";$0.localModel.primaryModelID=id}
            case "failed": LocalModelCenter.shared.previewStates=[id:.failed(LocalModelError.checksumMismatch("model.tar.bz2").localizedDescription)]
            case "paused": LocalModelCenter.shared.previewStates=[id:.paused(done:71_300_000,total:163_646_737)]
            default: break
            }
        }
        if page == "ocr", let state = CommandLine.arguments.first(where:{$0.hasPrefix("--preview-local-ocr=")})?.split(separator:"=").last.map(String.init),
           let entry = LocalModelCatalog.builtin.first(where: LocalModelCatalog.isOCR) {
            // Demo state only: nothing is downloaded or written.
            switch state {
            case "downloading": LocalModelCenter.shared.previewStates=[entry.id:.downloading(done:6_200_000,total:entry.downloadSize)]
            case "installed": LocalModelCenter.shared.previewStates=[entry.id:.installed(version:entry.version)];_=store.mutate{$0.screenshot.ocrEngine=PaddleOCREngine.engineID;$0.screenshot.ocrLocalModel=entry.id}
            case "failed": LocalModelCenter.shared.previewStates=[entry.id:.failed(LocalModelError.checksumMismatch("rec.onnx").localizedDescription)]
            default: break
            }
        }
        controller.showSwift(tab)
        if page == "about" {
            switch CommandLine.arguments.first(where:{$0.hasPrefix("--preview-update-state=")})?.split(separator:"=").last.map(String.init) {
            case "available": UpdateChecker.shared.status = .available(UpdateInfo(version:"9.9.9",pageURL:URL(string:"https://github.com/")!,notes:["Faster local models","A clearer About page","Fixes for the menu bar icon"],published:"2026-10-06"))
            case "noRelease": UpdateChecker.shared.status = .noRelease
            case "locked": UpdateChecker.shared.status = .locked
            case "upToDate": UpdateChecker.shared.status = .upToDate("1.0.0")
            case "failed": UpdateChecker.shared.status = .failed
            case "notConfigured": UpdateChecker.shared.status = .notConfigured
            case "checking": UpdateChecker.shared.status = .checking
            case "real": UpdateChecker.shared.check() // uses --update-feed-override, loopback only
            default: break
            }
        }
        // Inspection: change the app language while the page is on screen, to prove the page redraws. Restored afterwards.
        if let flag=CommandLine.arguments.first(where:{$0.hasPrefix("--preview-switch-language=")}),let target=AppLanguage(rawValue:String(flag.dropFirst("--preview-switch-language=".count))) {
            let saved=DataDirectory.defaults.object(forKey:"appLanguage")
            if CommandLine.arguments.contains("--preview-click-segment") {
                // Drive the language menu picker through the same selection handler its menu items call, instead of calling the setter directly.
                // (SwiftUI draws the menu picker itself, so there is no AppKit pop-up or segmented control to click.)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
                    if let select=LanguagePickerHook.select {
                        select(target);print("picked-language=\(target.rawValue) language-now=\(L10n.language)")
                    } else {print("language-control-not-found")}
                    fflush(stdout)
                }
            } else {DispatchQueue.main.asyncAfter(deadline:.now()+0.5){AppLanguage.current=target}}
            defer{if let saved=saved{DataDirectory.defaults.set(saved,forKey:"appLanguage")}else{DataDirectory.defaults.removeObject(forKey:"appLanguage")}}
            return renderAfterSwitch(controller:controller,app:app,output:output,store:store)
        }
        if page == "engines-local" {controller.settingsModel?.scope = .local}
        if page == "ocr-sheet" {controller.settingsModel?.ocrDraftFactory={p in OCRProviderDraft(provider:p,settings:ScreenshotSettings(),has:{_ in false},read:{_ in nil},write:{_,_ in true},delete:{_ in true},persist:{_,_,_,_ in true})};controller.settingsModel?.configuringOCR = .baidu}
        if let name=CommandLine.arguments.first(where:{$0.hasPrefix("--preview-engine-tab=")}).map({String($0.dropFirst("--preview-engine-tab=".count))}),let tab=EngineTab(rawValue:name) {controller.settingsModel?.requestedEngineTab=tab}
        if let window=controller.window {window.ignoresMouseEvents=true}
        if let height=CommandLine.arguments.first(where:{$0.hasPrefix("--preview-brand-height=")}).flatMap({Double($0.dropFirst("--preview-brand-height=".count))}) {controller.window?.setContentSize(NSSize(width:CommandLine.arguments.first(where:{$0.hasPrefix("--preview-brand-width=")}).flatMap({Double($0.dropFirst("--preview-brand-width=".count))}) ?? 720,height:height))}
        if let provider {
            controller.settingsModel?.providerDraftFactory={engine in ProviderSettingsDraft(store:store,engine:engine,busy:{false},changed:{},writer:SettingsUIFixtures.Writer(),read:{_ in nil},has:{_ in true})}
            controller.settingsModel?.configuring=provider
        }
        if CommandLine.arguments.contains("--preview-translate") || CommandLine.arguments.contains("--preview-refine") {
            // Synthetic settings only: no key, no network.
            var deepseek=LLMProfile.make(preset:"deepseek",existing:[]);deepseek.id="aaa";deepseek.keyName=LLMProfile.keyName(for:"aaa");deepseek.model="deepseek-chat";deepseek.consent=true
            var local=LLMProfile.make(preset:"ollama",existing:[deepseek]);local.id="bbb";local.keyName=LLMProfile.keyName(for:"bbb");local.model="qwen2.5:7b";local.name="Qwen 本机"
            _=store.mutate{
                $0.llmProfiles=[deepseek,local];$0.refine.enabled=true;$0.refine.profileID="aaa";$0.translate.profileID="bbb"
                if CommandLine.arguments.contains("--preview-translate"){$0.translate.target="Japanese"}
            }
            controller.settingsModel?.sync()
        }
        if CommandLine.arguments.contains("--preview-compare"),let model=controller.settingsModel {
            // Synthetic data only: scripted recognizers, no microphone, no models, no network, no credentials.
            let entries=Array(LocalModelCatalog.builtin.prefix(2)),prompts=VoiceCompare.prompts(forLocale:"zh-CN")
            let candidates=[CompareCandidate.local(entries[0]),.local(entries[1]),.cloud(.tencent),.cloud(.deepgram),.system()]
            let compare=VoiceCompare(prompts:prompts,candidates:candidates,recognizer:{candidate in
                {samples in let i=max(0,min(prompts.count-1,Int((Double(samples.count)/16000).rounded())-2));let t=prompts[i]
                    switch candidate.id {
                    case entries[0].id: return .text(i == 2 ? "把这段代码提交到 get hub 上。":t)
                    case entries[1].id: return .text(i == 0 ? "今天下午三点开会，请提前十分。":i == 3 ? "明天我要去北京见李明和王方。":t)
                    case CompareCandidate.cloud(.tencent).id: return .text(t)
                    case CompareCandidate.cloud(.deepgram).id: return .failed(L10n.tr("compare.err.timeout"))
                    default: return .text(i == 1 ? "我想只用本地识别不想用云端":t)
                    }}
            })
            for i in 0..<prompts.count{compare.setClip(i,[Float](repeating:0.2,count:16000*(i+2)))}
            compare.analyze()
            model.compare=compare;model.showingCompare=true
        }
        if CommandLine.arguments.contains("--preview-original-result") || CommandLine.arguments.contains("--preview-original-entry"), let model = controller.settingsModel {
            // Synthetic recognizer and refiner only: no microphone, network, credentials or user text.
            _ = store.mutate { c in
                c.llmProfiles = []; c.refine = TextRefineSettings()
                c.refine.enabled = true; c.refine.baseURL = "http://localhost:11434/v1"; c.refine.model = "fixture"
            }
            let recorder = TriggerStage2Fixtures.Recorder()
            pipeline.recorderFactory = { recorder }; pipeline.snapshotFocus = { nil }
            let identical = CommandLine.arguments.contains("--preview-original-identical")
            let original = identical ? "00123 /tmp/invoice-0032.txt 1.50" : (L10n.language.hasPrefix("zh") ? "嗯单号00123金额1.50保存到/tmp/invoice-0032.txt" : "um invoice 00123 costs 1.50 save it at /tmp/invoice-0032.txt")
            let processed = identical ? original : (L10n.language.hasPrefix("zh") ? "单号00123，金额1.50。保存到/tmp/invoice-0032.txt。" : "Invoice 00123 costs 1.50. Save it at /tmp/invoice-0032.txt.")
            pipeline.textRefiner = LLMRefineFixtures.FakeRefiner(result: processed, note: nil)
            pipeline.holdStarted(source: .button, localOnly: true); pipeline.holdEnded(); recorder.onFinal?(original)
            let deadline = Date().addingTimeInterval(3)
            while pipeline.hasActiveSession && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            model.sync(); model.showingOriginalResult = CommandLine.arguments.contains("--preview-original-result")
        }
        if page == "shortcut-editor" {
            controller.editShortcut(mode:"hold")
            controller.inspectActiveShortcutCandidate(HotkeySpec(keyCode:106,modifiers:0))
        }
        controller.settingsModel?.pinPreviewFixture()
        func scrollBottom(_ node:NSView){
            if let scroll=node as? NSScrollView,let document=scroll.documentView,document.bounds.height>scroll.contentView.bounds.height {scroll.contentView.scroll(to:NSPoint(x:0,y:max(0,document.bounds.height-scroll.contentView.bounds.height)));scroll.reflectScrolledClipView(scroll.contentView)}
            for child in node.subviews{scrollBottom(child)}
        }
        if CommandLine.arguments.contains("--preview-brand-native") {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.8){
                controller.window?.attachedSheet?.ignoresMouseEvents=true
                if CommandLine.arguments.contains("--preview-brand-scroll=bottom"),let view=controller.window?.attachedSheet?.contentView {scrollBottom(view);view.layoutSubtreeIfNeeded()}
                if let parent=controller.window,let sheet=parent.attachedSheet {print("preview-sheet-height=\(sheet.frame.height) parent-content-height=\(parent.contentLayoutRect.height) contained=\(parent.frame.contains(sheet.frame))")}
                print("preview-window=\((controller.window?.attachedSheet ?? controller.window)?.windowNumber ?? 0)");fflush(stdout)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+(CommandLine.arguments.contains("--preview-brand-native") ? 8:1.5)){
            guard let view=(controller.window?.attachedSheet ?? controller.window)?.contentView else{app.stop(nil);return}
            if CommandLine.arguments.contains("--preview-brand-scroll=bottom") {
                scrollBottom(view)
            }
            view.layoutSubtreeIfNeeded()
            if CommandLine.arguments.contains("--preview-sidebar-debug") {sidebarReport(view)}
            let restore=paintSidebarSelection(view)
            defer{restore()}
            if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds){
                (controller.window?.attachedSheet ?? controller.window)?.effectiveAppearance.performAsCurrentDrawingAppearance{view.cacheDisplay(in:view.bounds,to:bitmap)}
                if let bytes=bitmap.representation(using:.png,properties:[:]){try? bytes.write(to:URL(fileURLWithPath:output))}
            }
            controller.window?.orderOut(nil);app.stop(nil)
            // Wake the native event loop so stop() returns even with no physical key events.
            if let event=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,subtype:0,data1:0,data2:0){app.postEvent(event,atStart:true)}
        }
        app.run()
        return FileManager.default.fileExists(atPath:output) ? 0:3
    }

    /// An offscreen capture cannot draw the system selection material (NSVisualEffectView, material .selection), so it
    /// comes out as a black bar. For the picture only, the selected row is shown as it looks in the key window: the accent
    /// fill and an emphasized row. Returns a closure that puts everything back.
    static func paintSidebarSelection(_ root:NSView)->()->Void {
        func all(_ v:NSView)->[NSView]{[v]+v.subviews.flatMap(all)}
        var undo:[()->Void]=[]
        for row in all(root).compactMap({$0 as? NSTableRowView}) where row.isSelected {
            let wasEmphasized=row.isEmphasized
            row.isEmphasized=true
            for effect in row.subviews.compactMap({$0 as? NSVisualEffectView}) where effect.material == .selection {
                let fill=PreviewSelectionFill(frame:effect.frame);effect.isHidden=true
                row.addSubview(fill,positioned:.above,relativeTo:effect)
                undo.append{fill.removeFromSuperview();effect.isHidden=false}
            }
            row.layoutSubtreeIfNeeded()
            undo.append{row.isEmphasized=wasEmphasized}
        }
        return {undo.forEach{$0()}}
    }

    /// Prints how the sidebar draws its selected row, to tell a drawing bug from what an offscreen capture cannot show.
    static func sidebarReport(_ root:NSView) {
        func all(_ v:NSView)->[NSView]{[v]+v.subviews.flatMap(all)}
        guard let table=all(root).compactMap({$0 as? NSTableView}).first else {print("sidebar-debug no-table");return}
        print("sidebar-debug table=\(type(of:table)) style=\(table.style.rawValue) highlight=\(table.selectionHighlightStyle.rawValue) selected=\(table.selectedRow) key=\(table.window?.isKeyWindow == true)")
        if table.selectedRow>=0,let row=table.rowView(atRow:table.selectedRow,makeIfNecessary:false) {
            print("sidebar-debug rowView=\(type(of:row)) emphasized=\(row.isEmphasized) selected=\(row.isSelected) background=\(row.backgroundColor)")
            for v in all(row) where v !== row {
                var extra=""
                if let e=v as? NSVisualEffectView {extra=" material=\(e.material.rawValue) state=\(e.state.rawValue) emphasized=\(e.isEmphasized)"}
                if let t=v as? NSTextField {extra=" text=\(t.stringValue) color=\(String(describing:t.textColor))"}
                print("sidebar-debug   \(type(of:v)) frame=\(v.frame)\(extra)")
            }
        }
        fflush(stdout)
    }

    /// Renders one first-run wizard page with a temporary config. No listeners, no recording, no network.
    static func renderOnboarding(step:Int,output:String)->Int32 {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("brand-preview-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let app=NSApplication.shared;app.setActivationPolicy(.regular)
        let dark=CommandLine.arguments.contains("--preview-brand-theme=dark")
        AppearanceController.apply(dark ? "dark":"light")
        let store=ConfigStore(fileURL:root.appendingPathComponent("config.json"))
        _=store.mutate{$0.engine="apple";$0.triggerCoordinatorEnabled=false}
        let pipeline=VoicePipeline(configStore:store,input:InputSourceController());pipeline.selfTestMode=true
        let controller=OnboardingWindowController(configStore:store,pipeline:pipeline,termsOnly:CommandLine.arguments.contains("--preview-terms-only"),onSettings:{},onConfigurationChanged:{},onDone:{})
        controller.showWindow(nil);controller.window?.ignoresMouseEvents=true;controller.inspectStep(step)
        DispatchQueue.main.asyncAfter(deadline:.now()+2.0){
            if let view=controller.window?.contentView {
                view.layoutSubtreeIfNeeded()
                if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds){
                    // The window background is not part of the view, so paint it first or dark mode renders on white.
                    let appearance=controller.window?.effectiveAppearance ?? NSApp.effectiveAppearance
                    appearance.performAsCurrentDrawingAppearance{view.cacheDisplay(in:view.bounds,to:bitmap)}
                    let image=NSImage(size:view.bounds.size)
                    image.lockFocus()
                    appearance.performAsCurrentDrawingAppearance{NSColor.windowBackgroundColor.setFill();NSRect(origin:.zero,size:view.bounds.size).fill()}
                    bitmap.draw(in:NSRect(origin:.zero,size:view.bounds.size))
                    image.unlockFocus()
                    if let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff),let bytes=rep.representation(using:.png,properties:[:]){try? bytes.write(to:URL(fileURLWithPath:output))}
                }
            }
            controller.window?.orderOut(nil);app.stop(nil)
            if let event=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,subtype:0,data1:0,data2:0){app.postEvent(event,atStart:true)}
        }
        app.run()
        return FileManager.default.fileExists(atPath:output) ? 0:3
    }

    /// The floating panel that helps add the app to a System Settings list. `--preview-permission-state=stale|restart` picks the state.
    static func renderPermissionGuide(_ permission:GuidedPermission,output:String)->Int32 {
        let app=NSApplication.shared;app.setActivationPolicy(.regular)
        AppearanceController.apply(CommandLine.arguments.contains("--preview-brand-theme=dark") ? "dark":"light")
        let model=PermissionGuideModel(permission:permission,entry:PermissionGuide.inspectionEntry ?? .missing)
        if CommandLine.arguments.contains("--preview-permission-state=restart") {model.phase = .restart}
        if CommandLine.arguments.contains("--preview-permission-state=done") {model.phase = .done}
        return renderWindow(PermissionGuide.makePanel(model:model),app:app,output:output)
    }

    static func renderLaunchLocation(_ location:LaunchLocation,output:String)->Int32 {
        let app=NSApplication.shared;app.setActivationPolicy(.regular)
        AppearanceController.apply(CommandLine.arguments.contains("--preview-brand-theme=dark") ? "dark":"light")
        let window=LaunchLocationPrompt.window(for:location)
        window.alphaValue=0;window.ignoresMouseEvents=true
        // Runs the real modal loop before the app's run loop, as at launch, and ends it after the picture.
        var written=false
        let timer=Timer(timeInterval:1.2,repeats:false){_ in written=writePicture(window,output);NSApp.abortModal()}
        RunLoop.main.add(timer,forMode:.modalPanel)
        let started=Date()
        let answer=NSApp.runModal(for:window)
        print("launch-location modal ended=\(answer == .abort ? "by-timer":"early") seconds=\(String(format:"%.1f",Date().timeIntervalSince(started)))")
        window.orderOut(nil)
        return written ? 0:3
    }

    private static func renderWindow(_ window:NSWindow,app:NSApplication,output:String)->Int32 {
        window.ignoresMouseEvents=true;window.orderFront(nil)
        var written=false
        DispatchQueue.main.asyncAfter(deadline:.now()+1.2){
            written=writePicture(window,output)
            window.orderOut(nil);app.stop(nil)
            if let event=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,subtype:0,data1:0,data2:0){app.postEvent(event,atStart:true)}
        }
        app.run()
        return written ? 0:3
    }

    /// The content of a window as a picture, on the window background. True only when this call wrote the file.
    private static func writePicture(_ window:NSWindow,_ output:String)->Bool {
        guard let view=window.contentView else{return false}
        view.layoutSubtreeIfNeeded()
        guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{return false}
        let appearance=window.effectiveAppearance
        appearance.performAsCurrentDrawingAppearance{view.cacheDisplay(in:view.bounds,to:bitmap)}
        let image=NSImage(size:view.bounds.size)
        image.lockFocus()
        appearance.performAsCurrentDrawingAppearance{NSColor.windowBackgroundColor.setFill();NSRect(origin:.zero,size:view.bounds.size).fill()}
        bitmap.draw(in:NSRect(origin:.zero,size:view.bounds.size))
        image.unlockFocus()
        guard let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff),let bytes=rep.representation(using:.png,properties:[:]) else{return false}
        return (try? bytes.write(to:URL(fileURLWithPath:output))) != nil
    }

    private static func renderAfterSwitch(controller:SettingsWindowController,app:NSApplication,output:String,store:ConfigStore)->Int32 {
        DispatchQueue.main.asyncAfter(deadline:.now()+2.0){
            if let view=controller.window?.contentView {
                view.layoutSubtreeIfNeeded()
                if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds){
                    controller.window?.effectiveAppearance.performAsCurrentDrawingAppearance{view.cacheDisplay(in:view.bounds,to:bitmap)}
                    if let bytes=bitmap.representation(using:.png,properties:[:]){try? bytes.write(to:URL(fileURLWithPath:output))}
                }
            }
            print("language-after-switch=\(L10n.language) name=\(Brand.name)");fflush(stdout)
            controller.window?.orderOut(nil);app.stop(nil)
            if let event=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,subtype:0,data1:0,data2:0){app.postEvent(event,atStart:true)}
        }
        app.run()
        return FileManager.default.fileExists(atPath:output) ? 0:3
    }

    /// Renders the recording bar in one state. `--preview-character` temporarily switches to the character style.
    static func renderCapsule(stage:String,output:String)->Int32 {
        let app=NSApplication.shared;app.setActivationPolicy(.regular)
        AppearanceController.apply(CommandLine.arguments.contains("--preview-brand-theme=dark") ? "dark":"light")
        let savedStyle=DataDirectory.defaults.object(forKey:"recordingIndicatorStyle")
        defer{if let savedStyle=savedStyle{DataDirectory.defaults.set(savedStyle,forKey:"recordingIndicatorStyle")}else{DataDirectory.defaults.removeObject(forKey:"recordingIndicatorStyle")}}
        if CommandLine.arguments.contains("--preview-character") {
            DataDirectory.defaults.set("character",forKey:"recordingIndicatorStyle");CharacterAssets.prewarm()
            let end=Date().addingTimeInterval(10);while !CharacterAssets.ready && Date()<end {RunLoop.current.run(until:Date().addingTimeInterval(0.05))}
        } else {
            let style = CommandLine.arguments.contains("--preview-waveform") ? "waveform" : "plush"
            DataDirectory.defaults.set(style, forKey: "recordingIndicatorStyle")
        }
        let capsule=CapsuleWindowController()
        switch stage {
        case "error": capsule.showError(L10n.tr("ui.79250fdff1f6"),action:.retry)
        case "retained": capsule.showError(L10n.tr("ui.a193c59bb0c6"),action:.result)
        case "record": capsule.showRecord(elapsed:0);capsule.inspectWave("record")
        case "recognize": capsule.showRecognize()
        default: return 2
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+1.2){
            if let row=capsule.inspectErrorRow() {print("error-row panel=\(row.panel) icon=\(row.icon) character=\(row.character) label=\(row.label) button=\(row.button) labelH=\(row.labelHeight) textH=\(row.textHeight) labelMaxX=\(row.labelMaxX) buttonMinX=\(row.buttonMinX)")}
            if let view=capsule.inspectionContentView {
                view.layoutSubtreeIfNeeded()
                if let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds){
                    view.cacheDisplay(in:view.bounds,to:bitmap)
                    let image=NSImage(size:view.bounds.size)
                    image.lockFocus();NSColor(calibratedWhite:0.55,alpha:1).setFill();NSRect(origin:.zero,size:view.bounds.size).fill();bitmap.draw(in:NSRect(origin:.zero,size:view.bounds.size));image.unlockFocus()
                    if let tiff=image.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff),let bytes=rep.representation(using:.png,properties:[:]){try? bytes.write(to:URL(fileURLWithPath:output))}
                }
            }
            fflush(stdout);capsule.hide();app.stop(nil)
            if let event=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,subtype:0,data1:0,data2:0){app.postEvent(event,atStart:true)}
        }
        app.run()
        return FileManager.default.fileExists(atPath:output) ? 0:3
    }
}

/// The accent selection pill drawn in place of the selection material in offscreen previews.
final class PreviewSelectionFill:NSView {
    override func draw(_ dirtyRect:NSRect) {
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(roundedRect:bounds,xRadius:6,yRadius:6).fill()
    }
}
