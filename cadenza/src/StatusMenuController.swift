import AppKit

/// A snapshot avoids credential reads, recording and configuration writes in menu construction.
struct StatusMenuSnapshot {
    enum Phase:Equatable {
        case idle,recording(Int),recognizing,paused,issue(SettingsReadiness),previousError
        /// Recording is already shown by the system microphone indicator and the capsule; a past failed attempt is
        /// explained by the menu header. Neither replaces the app icon.
        var keepsAppIcon:Bool {switch self {case .idle,.previousError,.recording,.recognizing:return true;default:return false}}
    }
    struct Entry {let title:String,value:String,available:Bool;var header=false}
    var phase:Phase = .idle
    var shortcut:String = ""
    var engine:String = "",mode:String = "hold",microphone:String = ""
    var engines:[Entry] = [],microphones:[Entry] = [],translations:[Entry] = []
    /// The language dictation is translated into; empty = translation is off.
    var translateTarget = ""
    var toggleAvailable=false,hasResult=false,busy=false
    var hasOriginalResult = false
    /// The display text of the tap shortcut when it is on; `shortcut` is the hold shortcut when it is on.
    var toggleShortcut=""
    /// 截图快捷键的显示文字；空 = 未设置
    var screenshotShortcut="",ocrShortcut=""
    var pinCount=0,pinsHidden=false,pinsClickThrough=false
    /// A paired hardware device (the voice remote) and its state, shown as one row that opens its settings; nil = none.
    var hardware:(title:String,status:String)?
    /// A newer release the app has found and the person has not skipped; the menu offers to open its page.
    var update:UpdateInfo? = UpdateChecker.shared.available
    var canRecord:Bool {switch phase {case .idle,.previousError,.recording:return true;default:return false}}
    var recording:Bool {if case .recording=phase{return true};return false}
    var header:String {
        switch phase {
        case .idle:
            if !shortcut.isEmpty && !toggleShortcut.isEmpty {return L10n.format("menu.ready.both",shortcut,toggleShortcut)}
            if !toggleShortcut.isEmpty {return L10n.format("menu.ready.toggle",toggleShortcut)}
            return shortcut.isEmpty ? L10n.tr("menu.ready.manual"):L10n.format("menu.ready.hold",shortcut)
        case .recording:return L10n.tr("menu.recording")
        case .recognizing:return L10n.tr("menu.recognizing")
        case .paused:return L10n.tr("menu.paused")
        case .previousError:return L10n.tr("menu.previousError")
        case .issue(let reason):return reason == .credentials ? L10n.format("menu.issue.credentials",engines.first{$0.value==engine}?.title ?? engine):L10n.tr("menu.issue."+reason.rawValue)
        }
    }
    var symbol:String {switch phase {case .recording:return "waveform";case .recognizing:return "ellipsis";case .paused:return "mic.slash";case .issue,.previousError:return "exclamationmark.circle";case .idle:return "mic"}}
    var color:NSColor {switch phase {case .recording:return .systemRed;case .paused:return .secondaryLabelColor;case .issue,.previousError:return .systemOrange;case .recognizing:return .labelColor;case .idle:return NSColor(name:nil){appearance in appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? NSColor(srgbRed:0.45,green:0.85,blue:0.65,alpha:1):NSColor(srgbRed:0.05,green:0.40,blue:0.22,alpha:1)}}}
    var template:Bool {switch phase {case .idle,.paused,.recognizing:return true;default:return false}}
}

/// The Option-click menu retains native keyboard navigation, using the panel's artwork for matching actions.
enum StatusMenuController {
    private static var cachedArtwork: (skin: PlushSkin, icons: [String: NSImage])?
    private static var menuArtwork: [String: NSImage] {
        let skin = PlushTheme.shared.skin
        if let cachedArtwork, cachedArtwork.skin == skin { return cachedArtwork.icons }
        let icons: [String: SettingsArtwork] = ["engine": .wave, "mic": .microphone, "translate": .conversation,
            "screenshot.ocr": .scan, "screenshot.translate": .conversation, "hardware": .remote, "settings": .gear, "about": .information]
        let rendered: [String: NSImage] = icons.compactMapValues { art in
            guard let icon = art.image(for: skin, compact: true)?.copy() as? NSImage else { return nil }
            let scale = 17 / max(icon.size.width, icon.size.height)
            icon.size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
            return icon
        }
        cachedArtwork = (skin, rendered)
        return rendered
    }

    static func image(_ s:StatusMenuSnapshot)->NSImage? {
        let config=NSImage.SymbolConfiguration(pointSize:17,weight:.semibold).applying(.init(paletteColors:[s.color]))
        let image=NSImage(systemSymbolName:s.symbol,accessibilityDescription:s.header)?.withSymbolConfiguration(config)
        image?.isTemplate=s.template
        return image
    }
    /// A menu-row symbol: monochrome (follows highlight) unless a colour is given.
    static func symbol(_ name:String,_ color:NSColor?=nil)->NSImage? {
        var config=NSImage.SymbolConfiguration(pointSize:13,weight:.regular)
        if let color {config=config.applying(.init(paletteColors:[color]))}
        let image=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(config)
        image?.isTemplate=color == nil
        return image
    }
    static func rebuild(_ menu:NSMenu,s:StatusMenuSnapshot,target:AnyObject) {
        menu.removeAllItems();menu.autoenablesItems=false
        var valued:[(NSMenuItem,String)]=[]
        func item(_ id:String,_ title:String,_ selector:String?=nil,enabled:Bool=true,key:String="",symbol name:String?=nil,tint:NSColor?=nil)->NSMenuItem {
            let i=NSMenuItem(title:title,action:selector.map{NSSelectorFromString($0)},keyEquivalent:key)
            i.identifier=NSUserInterfaceItemIdentifier(id);i.target=target;i.isEnabled=enabled
            if !key.isEmpty {i.keyEquivalentModifierMask = .command}
            if let name { i.image = menuArtwork[id] ?? symbol(name, tint) }
            return i
        }
        func value(_ i:NSMenuItem,_ text:String) {i.valueText=text;valued.append((i,text))}
        let actionable:Bool
        switch s.phase {case .issue,.previousError:actionable=true;default:actionable=false}
        // The header: app glyph, coloured state dot, the shortcut as keycaps, the engine as a pill. It keeps the "status" identity,
        // its action and its colored attributed title, so accessibility and the issue shortcut behave as before.
        let header=item("status",s.header,actionable ? "resolveMenuIssue":nil,enabled:actionable)
        header.attributedTitle=NSAttributedString(string:s.header,attributes:[.foregroundColor:s.color,.font:NSFont.systemFont(ofSize:13,weight:.medium)])
        header.image=image(s)
        header.view=StatusMenuHeaderView(snapshot:s,item:header)
        menu.addItem(header);menu.addItem(.separator())
        if let update=s.update {
            let i=NSMenuItem(title:L10n.format("menu.update",update.version),action:#selector(UpdateMenuAction.open(_:)),keyEquivalent:"")
            i.identifier=NSUserInterfaceItemIdentifier("update");i.target=UpdateMenuAction.shared;i.representedObject=update.pageURL
            i.image=NSImage(systemSymbolName:"arrow.down.circle.fill",accessibilityDescription:nil)?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize:13,weight:.regular).applying(.init(paletteColors:[.white,.controlAccentColor])))
            i.attributedTitle=NSAttributedString(string:i.title,attributes:[.font:NSFont.menuFont(ofSize:0).withWeight(.semibold),.foregroundColor:NSColor.controlAccentColor])
            menu.addItem(i);menu.addItem(.separator())
        }
        menu.addItem(.sectionHeader(title:L10n.tr("menu.section.dictation")))
        let recordingTitle:String
        if case .recording(let seconds)=s.phase {recordingTitle=L10n.format("menu.stop",String(format:"%02d:%02d",max(0,seconds)/60,max(0,seconds)%60))}
        else {recordingTitle=L10n.tr("menu.start")}
        menu.addItem(item("record",recordingTitle,"menuRecording",enabled:s.canRecord,symbol:s.recording ? "stop.circle.fill":"mic.circle",tint:s.recording ? .systemRed:nil))
        func submenu(_ id:String,_ title:String,_ entries:[StatusMenuSnapshot.Entry],_ selected:String,_ selector:String,symbol name:String)->NSMenu {
            let top=item(id,title,symbol:name),sub=NSMenu();sub.autoenablesItems=false
            value(top,entries.first{$0.value==selected}?.title ?? L10n.tr("menu.unavailable"))
            for entry in entries {
                if entry.header {sub.addItem(NSMenuItem.sectionHeader(title:entry.title));continue}
                let label=entry.title+(entry.available ? "":L10n.tr(id == "engine" ? "menu.notConfigured":"menu.unavailableSuffix"))
                let child=item(id+"."+entry.value,label,selector,enabled:!s.busy && entry.available)
                child.representedObject=entry.value;child.state=entry.value==selected ? .on:.off;sub.addItem(child)
            }
            top.submenu=sub;menu.addItem(top);return sub
        }
        let engines=submenu("engine",L10n.tr("ui.8545bbfc5af9"),s.engines,s.engine,"selectEngine:",symbol:"waveform")
        engines.addItem(.separator());engines.addItem(item("manage",L10n.tr("menu.manageEngines"),"showEngineSettings",symbol:"slider.horizontal.3"))
        _=submenu("mic",L10n.tr("ui.714cac30e2ff"),s.microphones,s.microphone,"selectMicrophone:",symbol:"mic")
        if !s.translations.isEmpty {
            let translate=submenu("translate",L10n.tr("menu.translate"),s.translations,s.translateTarget,"selectTranslate:",symbol:"character.bubble")
            translate.addItem(.separator());translate.addItem(item("translate.manage",L10n.tr("menu.translate.manage"),"showTranslateSettings",symbol:"globe"))
        }
        menu.addItem(item("copy",L10n.tr("menu.copyLast"),"copyLastRecognition",enabled:s.hasResult && !s.busy,symbol:"doc.on.doc"))
        if s.hasOriginalResult { menu.addItem(item("result.original",L10n.tr("result.original.view"),"showOriginalRecognition",enabled:!s.busy,symbol:"text.magnifyingglass")) }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title:L10n.tr("menu.section.screenshot")))
        let shot=item("screenshot",L10n.tr("menu.screenshot"),"startScreenshot",enabled:!s.busy,symbol:"camera.viewfinder")
        if !s.screenshotShortcut.isEmpty {value(shot,s.screenshotShortcut)}
        menu.addItem(shot)
        // 更多截图方式：全屏、延时、重复上次区域、直接识字
        let more=item("screenshot.more",L10n.tr("menu.screenshot.more"),symbol:"rectangle.dashed"),moreMenu=NSMenu();moreMenu.autoenablesItems=false
        moreMenu.addItem(item("screenshot.full",L10n.tr("menu.screenshot.full"),"startFullScreenshot",enabled:!s.busy,symbol:"macwindow"))
        let delayTop=item("screenshot.delay",L10n.tr("menu.screenshot.delay"),symbol:"timer"),delayMenu=NSMenu();delayMenu.autoenablesItems=false
        for seconds in [3,5,10] {let d=item("screenshot.delay.\(seconds)",L10n.format("menu.screenshot.delaySeconds",seconds),"startDelayedScreenshot:",enabled:!s.busy);d.tag=seconds;delayMenu.addItem(d)}
        delayTop.submenu=delayMenu;moreMenu.addItem(delayTop)
        moreMenu.addItem(item("screenshot.repeat",L10n.tr("menu.screenshot.repeat"),"repeatScreenshot",enabled:!s.busy,symbol:"arrow.counterclockwise"))
        moreMenu.addItem(.separator())
        let direct=item("screenshot.ocr",L10n.tr("menu.screenshot.ocr"),"startDirectOCR",enabled:!s.busy,symbol:"text.viewfinder")
        if !s.ocrShortcut.isEmpty {direct.valueText=s.ocrShortcut;alignValues([(direct,s.ocrShortcut)])}
        moreMenu.addItem(direct)
        moreMenu.addItem(item("screenshot.translate", L10n.tr("menu.screenshot.translate"), "startScreenshotTranslation", enabled: !s.busy, symbol: "character.bubble"))
        moreMenu.addItem(item("screenshot.movie", L10n.tr("capture.record"), NSStringFromSelector(#selector(AppDelegate.startScreenshotMovie)), enabled: !s.busy, symbol: "record.circle"))
        moreMenu.addItem(item("screenshot.shelf", L10n.tr("capture.shelf"), NSStringFromSelector(#selector(AppDelegate.showCaptureShelf)), symbol: "tray.full"))
        more.submenu=moreMenu;menu.addItem(more)
        if s.pinCount>0 {
            let pins=item("pins",L10n.format("menu.pins",s.pinCount),symbol:"pin"),pinMenu=NSMenu();pinMenu.autoenablesItems=false
            pinMenu.addItem(item("pins.hide",L10n.tr(s.pinsHidden ? "menu.pins.show":"menu.pins.hide"),"togglePinsHidden",symbol:s.pinsHidden ? "eye":"eye.slash"))
            if s.pinsClickThrough {pinMenu.addItem(item("pins.interact",L10n.tr("menu.pins.interact"),"restorePinInteraction",symbol:"cursorarrow.click"))}
            pinMenu.addItem(item("pins.close",L10n.tr("menu.pins.close"),"closeAllPins",symbol:"xmark.circle"))
            pins.submenu=pinMenu;menu.addItem(pins)
        }
        menu.addItem(.separator())
        // Everything about the app itself sits in the last group: pause, the connected remote, settings.
        menu.addItem(item("pause",L10n.tr(s.phase == .paused ? "menu.resume":"menu.pause"),"toggleEnabled",enabled:!s.busy,symbol:s.phase == .paused ? "play.circle":"pause.circle"))
        if let hardware=s.hardware {
            let i=item("hardware",hardware.title,"showHardwareSettings",symbol:"av.remote")
            value(i,hardware.status)
            menu.addItem(i)
        }
        menu.addItem(.separator())
        menu.addItem(item("settings",L10n.tr("menu.settings"),"showSettings",key:",",symbol:"gearshape"))
        menu.addItem(item("about",L10n.format("ui.0bf588b9906c",String(describing:Brand.name)),"showAbout",symbol:"info.circle"))
        let quit=item("quit",L10n.format("ui.86a56484fcd8",Brand.name),"terminate:",key:"q",symbol:"power");quit.target=NSApplication.shared;menu.addItem(quit)
        alignValues(valued)
    }
    /// Puts each current value on the right of its row, in the secondary colour, all ending on one tab stop.
    static func alignValues(_ list:[(NSMenuItem,String)]) {
        guard !list.isEmpty else {return}
        let font=NSFont.menuFont(ofSize:0)
        func width(_ t:String)->CGFloat {ceil((t as NSString).size(withAttributes:[.font:font]).width)}
        let stop=max(200,list.map{width($0.0.title)+36+width($0.1)}.max() ?? 0)
        let paragraph=NSMutableParagraphStyle();paragraph.tabStops=[NSTextTab(textAlignment:.right,location:stop)]
        for (item,value) in list {
            let text=NSMutableAttributedString(string:item.title,attributes:[.font:font,.paragraphStyle:paragraph])
            text.append(NSAttributedString(string:"\t"+value,attributes:[.font:font,.paragraphStyle:paragraph,.foregroundColor:NSColor.secondaryLabelColor]))
            item.attributedTitle=text
        }
    }
}

private extension NSFont {
    func withWeight(_ weight:NSFont.Weight)->NSFont {NSFont.systemFont(ofSize:pointSize,weight:weight)}
}

/// The top of the status menu: what the app is doing, how to start, and with which engine.
final class StatusMenuHeaderView:NSView {
    private weak var item:NSMenuItem?
    private let actionable:Bool
    static let width:CGFloat=300

    init(snapshot s:StatusMenuSnapshot,item:NSMenuItem) {
        self.item=item
        switch s.phase {case .issue,.previousError:actionable=true;default:actionable=false}
        super.init(frame:NSRect(x:0,y:0,width:Self.width,height:10))
        autoresizingMask=[.width]
        let stack=NSStackView();stack.orientation = .vertical;stack.alignment = .leading;stack.spacing=5
        stack.translatesAutoresizingMaskIntoConstraints=false
        // Line 1: brand name and the engine pill.
        let name=Self.label(Brand.name,size:14,weight:.bold,color:.labelColor)
        let top=NSStackView(views:[name]);top.orientation = .horizontal;top.spacing=8;top.alignment = .centerY
        if let engine=s.engines.first(where:{$0.value==s.engine && !$0.header})?.title {
            let spacer=NSView();spacer.setContentHuggingPriority(.init(1),for:.horizontal)
            top.addArrangedSubview(spacer);top.addArrangedSubview(MenuPill(text:engine,symbol:"waveform"))
        }
        stack.addArrangedSubview(top);top.translatesAutoresizingMaskIntoConstraints=false
        // Line 2: the coloured state dot and the state.
        let parts=Self.split(s)
        let dot=MenuDot(color:Self.dotColor(s.phase))
        let state=Self.label(parts.state,size:12,weight:.medium,color:.labelColor)
        state.lineBreakMode = .byTruncatingTail;state.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        let stateRow=NSStackView(views:[dot,state]);stateRow.orientation = .horizontal;stateRow.spacing=6;stateRow.alignment = .centerY
        stack.addArrangedSubview(stateRow)
        // Line 3: how to start (keycaps) or what to do.
        if let hint=Self.hintRow(s,parts:parts) {stack.addArrangedSubview(hint)}
        let glyph = NSImageView(image: SettingsArtwork.microphone.image(for: PlushTheme.shared.skin, compact: false) ?? NSApp.applicationIconImage ?? NSImage())
        glyph.imageScaling = .scaleProportionallyUpOrDown;glyph.translatesAutoresizingMaskIntoConstraints=false
        addSubview(glyph);addSubview(stack)
        NSLayoutConstraint.activate([
            glyph.leadingAnchor.constraint(equalTo:leadingAnchor,constant:12),glyph.topAnchor.constraint(equalTo:topAnchor,constant:8),
            glyph.widthAnchor.constraint(equalToConstant:38),glyph.heightAnchor.constraint(equalToConstant:38),
            stack.leadingAnchor.constraint(equalTo:glyph.trailingAnchor,constant:10),stack.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-14),
            stack.topAnchor.constraint(equalTo:topAnchor,constant:9),stack.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-9),
            top.trailingAnchor.constraint(equalTo:stack.trailingAnchor),
        ])
        frame.size.height=max(56,fittingSize.height)
        setAccessibilityElement(true);setAccessibilityRole(actionable ? .button:.staticText);setAccessibilityLabel(Brand.name+" · "+s.header)
    }
    required init?(coder:NSCoder) {nil}

    /// The state words and the rest of the sentence ("Microphone access needed", "open settings").
    static func split(_ s:StatusMenuSnapshot)->(state:String,detail:String?) {
        if case .idle=s.phase {return (L10n.tr("menu.state.ready"),nil)}
        if case .recording(let seconds)=s.phase {return (L10n.tr("menu.state.recording")+"  "+String(format:"%02d:%02d",max(0,seconds)/60,max(0,seconds)%60),nil)}
        let text=s.header
        for separator in [" · "," — "] {
            if let range=text.range(of:separator) {return (String(text[..<range.lowerBound]),String(text[range.upperBound...]))}
        }
        return (text,nil)
    }
    static func dotColor(_ phase:StatusMenuSnapshot.Phase)->NSColor {
        switch phase {
        case .idle:return .systemGreen
        case .recording,.previousError:return .systemRed
        case .recognizing:return .controlAccentColor
        case .paused:return .tertiaryLabelColor
        case .issue:return .systemOrange
        }
    }
    private static func hintRow(_ s:StatusMenuSnapshot,parts:(state:String,detail:String?))->NSView? {
        switch s.phase {
        case .idle:
            let keys=[s.shortcut,s.toggleShortcut].filter{!$0.isEmpty}
            let format = !s.shortcut.isEmpty && !s.toggleShortcut.isEmpty ? "menu.hint.both" : !s.toggleShortcut.isEmpty ? "menu.hint.toggle" : !s.shortcut.isEmpty ? "menu.hint.hold":"menu.hint.manual"
            return keycapLine(L10n.tr(format),keys:keys)
        case .issue,.previousError:
            let button=NSButton(title:parts.detail.map{$0.prefix(1).uppercased()+$0.dropFirst()} ?? L10n.tr("ready.action"),target:nil,action:nil)
            button.bezelStyle = .push;button.controlSize = .small;button.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
            button.contentTintColor = .controlAccentColor
            return button
        case .recording:
            return label(L10n.tr("menu.hint.recording"),size:11,weight:.regular,color:.secondaryLabelColor)
        case .paused,.recognizing:
            return nil
        }
    }
    /// "Hold [Left ⌥ Option] to speak": the format's %@ become keycaps.
    private static func keycapLine(_ format:String,keys:[String])->NSView {
        let pieces=format.components(separatedBy:"%@")
        var views:[NSView]=[]
        for (index,piece) in pieces.enumerated() {
            let text=piece.trimmingCharacters(in:.whitespaces)
            if !text.isEmpty {views.append(label(text,size:11.5,weight:.regular,color:.secondaryLabelColor))}
            if index<pieces.count-1,index<keys.count {views.append(MenuKeycap(text:keys[index]))}
        }
        let row=NSStackView(views:views);row.orientation = .horizontal;row.spacing=4;row.alignment = .centerY
        return row
    }
    static func label(_ text:String,size:CGFloat,weight:NSFont.Weight,color:NSColor)->NSTextField {
        let l=NSTextField(labelWithString:text);l.font = .systemFont(ofSize:size,weight:weight);l.textColor=color;l.lineBreakMode = .byTruncatingTail
        return l
    }
    static func icon(_ name:String,color:NSColor)->NSImageView {
        let v=NSImageView(image:NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(.init(pointSize:10,weight:.semibold)) ?? NSImage())
        v.contentTintColor=color;return v
    }
    override func mouseUp(with event:NSEvent) {dispatchResolve()}
    override func accessibilityPerformPress()->Bool {dispatchResolve()}
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The action button in an issue header runs the same resolve action as clicking the header.
        func wire(_ v:NSView){ if let b=v as? NSButton {b.target=self;b.action=#selector(resolve)}; v.subviews.forEach(wire) }
        wire(self)
    }
    @objc private func resolve() {dispatchResolve()}
    /// The one guarded dispatcher behind a click, the child button and the accessibility press. Static headers never dispatch.
    @discardableResult
    private func dispatchResolve()->Bool {
        guard actionable,let item,let action=item.action else {return false}
        item.menu?.cancelTracking()
        return NSApp.sendAction(action,to:item.target,from:item)
    }
}

/// A small coloured state dot with a soft halo.
final class MenuDot:NSView {
    let color:NSColor
    init(color:NSColor) {self.color=color;super.init(frame:NSRect(x:0,y:0,width:10,height:10));translatesAutoresizingMaskIntoConstraints=false
        widthAnchor.constraint(equalToConstant:10).isActive=true;heightAnchor.constraint(equalToConstant:10).isActive=true}
    required init?(coder:NSCoder) {nil}
    override func draw(_ dirtyRect:NSRect) {
        color.withAlphaComponent(0.22).setFill();NSBezierPath(ovalIn:bounds).fill()
        color.setFill();NSBezierPath(ovalIn:bounds.insetBy(dx:2,dy:2)).fill()
    }
}

/// A key cap: rounded, hairline border, a little raised.
final class MenuKeycap:NSView {
    private let field:NSTextField
    init(text:String) {
        field=NSTextField(labelWithString:text);field.font = .systemFont(ofSize:11,weight:.medium);field.textColor = .labelColor
        super.init(frame:.zero)
        translatesAutoresizingMaskIntoConstraints=false;field.translatesAutoresizingMaskIntoConstraints=false;addSubview(field)
        NSLayoutConstraint.activate([field.leadingAnchor.constraint(equalTo:leadingAnchor,constant:6),field.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-6),
                                     field.topAnchor.constraint(equalTo:topAnchor,constant:1.5),field.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-2.5)])
    }
    required init?(coder:NSCoder) {nil}
    override func draw(_ dirtyRect:NSRect) {
        let r=bounds.insetBy(dx:0.5,dy:0.5)
        let dark=effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        NSColor.black.withAlphaComponent(dark ? 0.35:0.10).setFill();NSBezierPath(roundedRect:r,xRadius:4.5,yRadius:4.5).fill()
        let face=NSRect(x:r.minX,y:r.minY+1,width:r.width,height:r.height-1)
        (dark ? NSColor.white.withAlphaComponent(0.14):NSColor.white).setFill()
        let path=NSBezierPath(roundedRect:face,xRadius:4.5,yRadius:4.5);path.fill()
        NSColor.separatorColor.setStroke();path.lineWidth=0.5;path.stroke()
    }
}

/// The engine in a quiet capsule.
final class MenuPill:NSView {
    init(text:String,symbol:String) {
        super.init(frame:.zero);translatesAutoresizingMaskIntoConstraints=false
        let icon=StatusMenuHeaderView.icon(symbol,color:.secondaryLabelColor)
        let label=StatusMenuHeaderView.label(text,size:11,weight:.medium,color:.secondaryLabelColor)
        let row=NSStackView(views:[icon,label]);row.orientation = .horizontal;row.spacing=4;row.alignment = .centerY;row.translatesAutoresizingMaskIntoConstraints=false
        addSubview(row)
        NSLayoutConstraint.activate([row.leadingAnchor.constraint(equalTo:leadingAnchor,constant:8),row.trailingAnchor.constraint(equalTo:trailingAnchor,constant:-8),
                                     row.topAnchor.constraint(equalTo:topAnchor,constant:2.5),row.bottomAnchor.constraint(equalTo:bottomAnchor,constant:-2.5),
                                     widthAnchor.constraint(lessThanOrEqualToConstant:150)])
        label.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
    }
    required init?(coder:NSCoder) {nil}
    override func draw(_ dirtyRect:NSRect) {
        (effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? NSColor.white.withAlphaComponent(0.10):NSColor.black.withAlphaComponent(0.06)).setFill()
        NSBezierPath(roundedRect:bounds,xRadius:bounds.height/2,yRadius:bounds.height/2).fill()
    }
}

private var menuValueKey:UInt8=0
extension NSMenuItem {
    /// `NSMenuItem.subtitle` exists from macOS 14.4; touching it earlier would crash. Before that the text is appended to the title.
    func setSubtitle(_ text:String) {
        if #available(macOS 14.4, *) { subtitle=text } else { title=title+" · "+text }
    }
    /// The current value shown on the right of the row (see `StatusMenuController.alignValues`).
    var valueText:String? {
        get { objc_getAssociatedObject(self,&menuValueKey) as? String }
        set { objc_setAssociatedObject(self,&menuValueKey,newValue,.OBJC_ASSOCIATION_COPY_NONATOMIC) }
    }
    /// The secondary text of a row: its right-aligned value, or a native subtitle.
    var subtitleText:String? {
        if let valueText { return valueText }
        if #available(macOS 14.4, *) { return subtitle }
        return nil
    }
}
