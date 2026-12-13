import AppKit
import SwiftUI

/// Sends real mouse events through the settings window and checks that the sidebar rows change the page.
enum SidebarClickFixtures {
    static func find<T:NSView>(_ root:NSView?,_ type:T.Type)->T? {
        guard let root=root else{return nil};if let hit=root as? T{return hit}
        for child in root.subviews{if let hit=find(child,type){return hit}};return nil
    }
    static func pump(_ seconds:TimeInterval){let end=Date(timeIntervalSinceNow:seconds);repeat{RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))}while Date()<end}
    /// QuietWindows deliberately makes the window click-through. Hit-test its real cell
    /// and deliver the pair in-process, without activating the app or posting system input.
    static func click(_ table: NSTableView, row: Int) -> Bool {
        guard let window = table.window, let content = window.contentView else { return false }
        table.scrollRowToVisible(row)
        content.layoutSubtreeIfNeeded()
        let rect = table.rect(ofRow: row)
        let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
        guard let hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point),
              hit === table || hit.isDescendant(of: table),
              table.row(at: table.convert(point, from: nil)) == row else { return false }
        func mouse(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: window.windowNumber, context: nil,
                               eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
        }
        guard let down = mouse(.leftMouseDown), let up = mouse(.leftMouseUp) else { return false }
        // AppKit can synchronously track until mouse-up. Queue the release before entering
        // that loop. If the view did not consume it, finish the gesture ourselves.
        NSApp.postEvent(up, atStart: true)
        NSApp.sendEvent(down)
        if let pending = NSApp.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) {
            NSApp.sendEvent(pending)
        }
        pump(0.18)
        return true
    }

    private static func checkSkinButtons(_ window: NSWindow, _ check: (String, Bool) -> Void) {
        let saved = PlushTheme.shared.skin
        defer { PlushTheme.shared.select(saved) }
        let style = IndicatorStyle.current
        for skin in PlushSkin.allCases.reversed() {
            // The sidebar selection can precede SwiftUI publishing the new form's
            // accessibility elements. Wait for the actual button, never retry a press.
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            var button: NSObject?
            var lookups = 0
            repeat {
                window.contentView?.layoutSubtreeIfNeeded()
                // A transparent, occluded panel can skip the drawing pass that
                // materializes lazy Form rows. Render it in memory before the AX query.
                if lookups == 0, let view = window.contentView,
                   let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                }
                window.displayIfNeeded()
                lookups += 1
                button = ModelsUIFixtures.find(window, label: skin.title, role: "AXButton")
                if button != nil { break }
                pump(0.05)
            } while ProcessInfo.processInfo.systemUptime < deadline
            let pressed = button.map(ModelsUIFixtures.press) ?? false
            pump(0.10)
            print("[sidebar-debug] skin=\(skin.rawValue) lookups=\(lookups) found=\(button != nil) pressed=\(pressed) selected=\(PlushTheme.shared.skin.rawValue) sameStyle=\(IndicatorStyle.current == style)")
            check("skin button \(skin.rawValue) selects its theme and keeps the indicator style",
                  pressed && PlushTheme.shared.skin == skin && IndicatorStyle.current == style)
        }
    }

    static func run(_ check:(String,Bool)->Void){
        let app=NSApplication.shared;app.setActivationPolicy(.accessory);app.finishLaunching()
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("cadenza-sidebar-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        try? FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        // Optional: run against a copy of a real configuration (never the live file) with --sidebar-config=PATH.
        if let arg=CommandLine.arguments.first(where:{$0.hasPrefix("--sidebar-config=")}) { try? FileManager.default.copyItem(at:URL(fileURLWithPath:String(arg.dropFirst("--sidebar-config=".count))),to:root.appendingPathComponent("config.json")) }
        let store=ConfigStore(fileURL:root.appendingPathComponent("config.json"))
        let pipeline=VoicePipeline(configStore:store,input:InputSourceController());pipeline.selfTestMode=true
        // A regular invisible window stays non-key in a background self-test. A nonactivating
        // panel can receive local AppKit events without bringing the app to the foreground.
        let model = SettingsModel(store: store, pipeline: pipeline)
        model.sync()
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: MainWindowLayout.defaultSize),
                             styleMask: [.titled, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.contentViewController = NSHostingController(rootView: MainSettingsView(model: model))
        window.setContentSize(MainWindowLayout.defaultSize)
        window.center()
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        pump(0.8)
        check("sidebar: the offscreen test panel accepts local events", window.isKeyWindow)

        guard let table=find(window.contentView,NSTableView.self) ?? find(window.contentView,NSOutlineView.self) else{check("sidebar: native list found",false);return}
        // Grouped sidebar: each section contributes a header row before its tabs, in the order the groups are listed.
        let sections=MainTabSection.visible(showDeveloper:model.showDeveloper)
        var rows:[(index:Int,tab:MainTab)]=[];var rowIndex=0
        for section in sections {rowIndex+=1;for tab in section.tabs {rows.append((rowIndex,tab));rowIndex+=1}}
        check("sidebar: one row per visible tab plus one header per group (\(table.numberOfRows) rows, \(rows.count) tabs, \(sections.count) headers)",table.numberOfRows==rows.count+sections.count)
        for (index,tab) in rows.reversed() {
            let delivered = click(table, row: index)
            if model.tab != tab {print("[sidebar-debug] row \(index): selectedRow=\(table.selectedRow) tab=\(model.tab.rawValue) firstResponder=\(String(describing:window.firstResponder.map{type(of:$0)}))")}
            check("sidebar: clicking row \(index) opens \(tab.rawValue) (now \(model.tab.rawValue))",delivered && model.tab == tab && table.selectedRow == index)
            if tab == .general, model.tab == .general { checkSkinButtons(window, check) }
        }
    }
}
