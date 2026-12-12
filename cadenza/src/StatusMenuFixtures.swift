import AppKit

enum StatusMenuFixtures {
    static func snapshot(_ state:String)->StatusMenuSnapshot {
        var s=StatusMenuSnapshot();s.shortcut="左 Option";s.engine="iflytek";s.mode="hold"
        if !L10n.language.hasPrefix("zh") {s.shortcut="Left Option"}
        s.engines=[.init(title:L10n.tr("engine.apple"),value:"apple",available:true),.init(title:L10n.tr("engine.iflytek"),value:"iflytek",available:true),.init(title:L10n.tr("engine.volcengine"),value:"volcengine",available:false)]
        s.microphones=[.init(title:L10n.tr("ui.04b77083689b"),value:"",available:true),.init(title:"USB Microphone",value:"fixture-mic",available:true)]
        s.hasResult=true;s.toggleAvailable=true
        switch state {case "recording":s.phase = .recording(65);s.busy=true
        case "recognizing":s.phase = .recognizing;s.busy=true
        case "paused":s.phase = .paused
        case "error":s.phase = .issue(.accessibility)
        default:break}
        return s
    }
    static func run(_ check:(String,Bool)->Void) {
        let target=NSObject(),menu=NSMenu()
        func entry(_ id:String)->NSMenuItem?{menu.items.first{$0.identifier?.rawValue==id}}
        for state in ["idle","recording","recognizing","paused","error"] {
            let s=snapshot(state);StatusMenuController.rebuild(menu,s:s,target:target)
            check("\(state) native manual enablement",!menu.autoenablesItems && entry("record")?.isEnabled==s.canRecord)
            check("\(state) status uses readable colored text",entry("status")?.attributedTitle != nil)
            check("\(state) settings and quit shortcuts",entry("settings")?.keyEquivalent=="," && entry("quit")?.keyEquivalent=="q" && entry("settings")?.keyEquivalentModifierMask == .command)
            check("\(state) copy protects empty or active results",entry("copy")?.isEnabled == !s.busy)
            check("\(state) busy blocks config and pause",entry("engine")?.submenu?.items.first?.isEnabled == !s.busy && entry("pause")?.isEnabled == !s.busy)
            check("\(state) current values are right-aligned in the title",entry("engine")?.subtitleText==L10n.tr("engine.iflytek") && entry("mic")?.subtitleText==L10n.tr("ui.04b77083689b") && (entry("engine")?.attributedTitle?.string.hasSuffix("\t"+L10n.tr("engine.iflytek")) ?? false))
            check("\(state) unconfigured engine disabled",entry("engine")?.submenu?.items[2].isEnabled==false)
            check("\(state) symbol respects template color",StatusMenuController.image(s)?.isTemplate==s.template)
            check("\(state) compact menu artwork is original and sized for a row", ["engine", "mic", "settings", "about"].allSatisfy { id in
                guard let icon = entry(id)?.image else { return false }
                return !icon.isTemplate && max(icon.size.width, icon.size.height) <= 17.01
            })
            check("\(state) quit targets the application",entry("quit")?.target === NSApplication.shared)
            check("\(state) only one root settings entry",menu.items.filter{$0.action==NSSelectorFromString("showSettings")}.count==1)
        }
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("menu-fixture-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let store=ConfigStore(fileURL:root.appendingPathComponent("config.json"))
        let pipeline=VoicePipeline(configStore:store,input:InputSourceController());pipeline.selfTestMode=true
        let recorder=TriggerStage2Fixtures.Recorder();pipeline.recorderFactory={recorder}
        pipeline.snapshotFocus={nil};pipeline.insertText={_,_ in assertionFailure("menu fixture must never insert");return false}
        for mode in ["hold","toggle"] {
            _=store.mutate{$0.inputMode=mode}
            pipeline.holdStarted(source:.menu)
            check("menu starts a single latched session in \(mode) mode",recorder.begins==(mode == "hold" ? 1:2) && pipeline.session?.source == .menu && pipeline.session?.state == .voiceStarted)
            pipeline.holdEnded()
            check("menu stop ends collection once in \(mode) mode",recorder.ends==(mode == "hold" ? 1:2) && pipeline.session?.state == .awaitingConfirm)
            recorder.onFinal?("");TriggerStage2Fixtures.drain()
            check("empty menu result never becomes copyable in \(mode) mode",pipeline.lastTranscript==nil && !pipeline.hasActiveSession)
        }
        check("menu tests leave new coordinator disabled",!store.config.triggerCoordinatorEnabled)
        var s=snapshot("idle");s.toggleAvailable=false;s.hasResult=false
        s.hasOriginalResult = false; StatusMenuController.rebuild(menu,s:s,target:target)
        check("no original action without a retained original", entry("result.original") == nil)
        s.hasOriginalResult = true; s.hasResult = true; StatusMenuController.rebuild(menu,s:s,target:target)
        check("original result is an explicit menu action", entry("result.original")?.action == NSSelectorFromString("showOriginalRecognition") && entry("result.original")?.isEnabled == true)
        s.busy = true; StatusMenuController.rebuild(menu,s:s,target:target)
        check("busy original action disabled", entry("result.original")?.isEnabled == false)
        s.hasOriginalResult = false; s.hasResult = false; s.busy = false
        StatusMenuController.rebuild(menu,s:s,target:target)
        check("the menu no longer has a trigger-mode picker that could silently fall back",entry("mode")==nil)
        var h=StatusMenuSnapshot();h.phase = .idle
        h.shortcut="左 Option";h.toggleShortcut=""
        check("header: only the hold shortcut on",h.header==L10n.format("menu.ready.hold","左 Option"))
        h.shortcut="";h.toggleShortcut="⌃⌥D"
        check("header: only the tap shortcut on",h.header==L10n.format("menu.ready.toggle","⌃⌥D"))
        h.shortcut="左 Option";h.toggleShortcut="⌃⌥D"
        check("header: both shortcuts on name both",h.header==L10n.format("menu.ready.both","左 Option","⌃⌥D"))
        h.shortcut="";h.toggleShortcut=""
        check("header: no shortcut on points to the menu",h.header==L10n.tr("menu.ready.manual"))
        check("empty result disables copy",entry("copy")?.isEnabled==false)
        s.microphone="fixture-mic";s.microphones.removeLast();s.microphones.append(.init(title:L10n.tr("menu.disconnected"),value:"fixture-mic",available:false))
        StatusMenuController.rebuild(menu,s:s,target:target)
        check("hotplug rebuild shows disconnected selected device",entry("mic")?.submenu?.items.last?.state == .on && entry("mic")?.submenu?.items.last?.isEnabled==false)
        s.phase = .recording(65);StatusMenuController.rebuild(menu,s:s,target:target)
        check("recording shows elapsed minutes and seconds",entry("record")?.title.contains("01:05")==true)
        for reason:SettingsReadiness in [.microphone,.speech,.accessibility,.monitoring,.credentials,.consent,.unavailable,.shortcut] {
            s.phase = .issue(reason);StatusMenuController.rebuild(menu,s:s,target:target)
            check("\(reason) actionable prerequisite header",entry("status")?.action==NSSelectorFromString("resolveMenuIssue") && entry("status")?.isEnabled==true && entry("record")?.isEnabled==false && !s.header.hasPrefix("menu."))
        }
    }
    /// Native menu preview exits before AppDelegate, config, credentials or microphone setup.
    static func preview(_ state:String)->Int32 {
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        if state == "manual" {
            let capsule=CapsuleWindowController()
            DispatchQueue.main.asyncAfter(deadline:.now()+0.2){capsule.showRecord(elapsed:0,manual:true);capsule.tick(elapsed:0,level:0.4)}
            DispatchQueue.main.asyncAfter(deadline:.now()+8){capsule.hide();app.stop(nil);if let e=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,subtype:0,data1:0,data2:0){app.postEvent(e,atStart:true)}}
            app.run();return 0
        }
        let menu=NSMenu();let target=NSObject();StatusMenuController.rebuild(menu,s:snapshot(state),target:target)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.2) {
            DispatchQueue.main.asyncAfter(deadline:.now()+8){menu.cancelTracking();app.stop(nil);if let e=NSEvent.otherEvent(with:.applicationDefined,location:.zero,modifierFlags:[],timestamp:0,windowNumber:0,context:nil,subtype:0,data1:0,data2:0){app.postEvent(e,atStart:true)}}
            menu.popUp(positioning:nil,at:NSPoint(x:100,y:(NSScreen.main?.frame.maxY ?? 800)-60),in:nil)
        }
        app.run();return 0
    }

    /// Offscreen picture of the menu for design review: the real header view, and every item's real image, title,
    /// attributed title, value and key equivalent laid out the way AppKit lays out a menu. An approximation of the
    /// system menu chrome (material, highlight), not a screenshot of NSMenu.
    static func renderImage(_ state:String,output:String)->Int32 {
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        let dark=CommandLine.arguments.contains("--preview-brand-theme=dark")
        let appearance=NSAppearance(named:dark ? .darkAqua:.aqua)!
        NSApp.appearance=appearance
        var s=snapshot(state)
        s.update=CommandLine.arguments.contains("--preview-update") ? UpdateInfo(version:"1.3.7",pageURL:URL(string:"https://github.com/")!,notes:[],published:"2026-11-01"):nil
        s.screenshotShortcut="⌃⇧A";s.ocrShortcut="⌃⇧S";s.hasOriginalResult=true
        s.translations=[.init(title:L10n.tr("menu.translate.off"),value:"",available:true)]
        s.hardware=(L10n.tr("hardware.title"),"43%")
        let menu=NSMenu();StatusMenuController.rebuild(menu,s:s,target:NSObject())
        let font=NSFont.menuFont(ofSize:0)
        func titleWidth(_ i:NSMenuItem)->CGFloat {(i.attributedTitle?.size().width ?? (i.title as NSString).size(withAttributes:[.font:font]).width)}
        let contentWidth=max(StatusMenuHeaderView.width,(menu.items.map{titleWidth($0)+44+($0.keyEquivalent.isEmpty ? 0:40)+($0.submenu == nil ? 0:24)}.max() ?? 0)+28)
        let w=ceil(contentWidth),pad:CGFloat=6
        var rows:[(NSMenuItem,CGFloat)]=[]
        for i in menu.items {
            if let v=i.view {v.appearance=appearance;v.frame.size.width=w;v.layoutSubtreeIfNeeded();rows.append((i,v.frame.height))}
            else if i.isSeparatorItem {rows.append((i,11))}
            else if i.isSectionHeader {rows.append((i,24))}
            else {rows.append((i,24))}
        }
        let h=rows.reduce(pad*2){$0+$1.1}
        let scale:CGFloat=2,margin:CGFloat=24
        let size=NSSize(width:w+margin*2,height:h+margin*2)
        guard let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(size.width*scale),pixelsHigh:Int(size.height*scale),bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else {return 3}
        rep.size=size
        // Menu item views draw only when hosted in a window; snapshot them first in a clear offscreen one.
        var viewImages:[ObjectIdentifier:NSBitmapImageRep]=[:]
        for (i,_) in rows {
            guard let v=i.view else {continue}
            let host=NSWindow(contentRect:v.bounds,styleMask:[.borderless],backing:.buffered,defer:false)
            host.isReleasedWhenClosed=false;host.backgroundColor = .clear;host.isOpaque=false;host.appearance=appearance
            let holder=NSView(frame:v.bounds);host.contentView=holder;holder.addSubview(v);v.frame=holder.bounds
            holder.layoutSubtreeIfNeeded();holder.displayIfNeeded()
            if let bitmap=holder.bitmapImageRepForCachingDisplay(in:holder.bounds) {
                holder.cacheDisplay(in:holder.bounds,to:bitmap);viewImages[ObjectIdentifier(i)]=bitmap
            }
            v.removeFromSuperview();host.close()
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:rep)
        appearance.performAsCurrentDrawingAppearance {
            (dark ? NSColor(white:0.12,alpha:1):NSColor(white:0.86,alpha:1)).setFill();NSRect(origin:.zero,size:size).fill()
            let panel=NSRect(x:margin,y:margin,width:w,height:h)
            NSGraphicsContext.saveGraphicsState()
            let shadow=NSShadow();shadow.shadowBlurRadius=18;shadow.shadowOffset=NSSize(width:0,height:-6);shadow.shadowColor=NSColor.black.withAlphaComponent(0.25);shadow.set()
            (dark ? NSColor(white:0.20,alpha:0.97):NSColor(white:0.97,alpha:0.97)).setFill()
            NSBezierPath(roundedRect:panel,xRadius:12,yRadius:12).fill()
            NSGraphicsContext.restoreGraphicsState()
            NSColor.separatorColor.setStroke();let border=NSBezierPath(roundedRect:panel.insetBy(dx:0.5,dy:0.5),xRadius:12,yRadius:12);border.lineWidth=0.5;border.stroke()
            var y=panel.maxY-pad
            for (i,height) in rows {
                y-=height
                let row=NSRect(x:panel.minX,y:y,width:w,height:height)
                if let v=i.view {
                    _=v;viewImages[ObjectIdentifier(i)]?.draw(in:row,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
                    continue
                }
                if i.isSeparatorItem {NSColor.separatorColor.setFill();NSRect(x:row.minX+12,y:row.midY,width:row.width-24,height:1).fill();continue}
                if i.isSectionHeader {
                    (i.title as NSString).draw(at:NSPoint(x:row.minX+14,y:row.minY+4),withAttributes:[.font:NSFont.systemFont(ofSize:11,weight:.semibold),.foregroundColor:NSColor.secondaryLabelColor]);continue
                }
                let textColor:NSColor=i.isEnabled ? .labelColor:.tertiaryLabelColor
                if let image=i.image {
                    let tinted=image.isTemplate ? image.tinted(textColor):image
                    let r=NSRect(x:row.minX+14+(16-image.size.width)/2,y:row.midY-image.size.height/2,width:image.size.width,height:image.size.height)
                    tinted.draw(in:r)
                }
                let titleOrigin=NSPoint(x:row.minX+38,y:row.minY+4)
                if let attributed=i.attributedTitle {
                    let m=NSMutableAttributedString(attributedString:attributed)
                    if !i.isEnabled {m.addAttribute(.foregroundColor,value:NSColor.tertiaryLabelColor,range:NSRange(location:0,length:(i.title as NSString).length))}
                    m.draw(at:titleOrigin)
                } else {(i.title as NSString).draw(at:titleOrigin,withAttributes:[.font:font,.foregroundColor:textColor])}
                if !i.keyEquivalent.isEmpty {
                    let k="⌘"+i.keyEquivalent.uppercased() as NSString,a:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:NSColor.secondaryLabelColor]
                    k.draw(at:NSPoint(x:row.maxX-14-k.size(withAttributes:a).width,y:titleOrigin.y),withAttributes:a)
                }
                if i.submenu != nil, let chevron=NSImage(systemSymbolName:"chevron.right",accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:10,weight:.semibold)) {
                    chevron.tinted(.secondaryLabelColor).draw(in:NSRect(x:row.maxX-20,y:row.midY-chevron.size.height/2,width:chevron.size.width,height:chevron.size.height))
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let data=rep.representation(using:.png,properties:[:]) else {return 3}
        do {try data.write(to:URL(fileURLWithPath:output))} catch {return 3}
        return 0
    }
}

private extension NSImage {
    func tinted(_ color:NSColor)->NSImage {
        let image=NSImage(size:size,flipped:false){rect in
            self.draw(in:rect);color.set();rect.fill(using:.sourceAtop);return true
        }
        return image
    }
}
