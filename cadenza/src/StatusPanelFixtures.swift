import AppKit
import SwiftUI

enum StatusPanelFixtures {
    /// Every state, with everything the menu can grow: an update, pinned images, a retained original, the remote.
    static func full(_ state: String) -> StatusMenuSnapshot {
        var s = StatusMenuFixtures.snapshot(state)
        s.update = UpdateInfo(version: "9.9.9", pageURL: URL(string: "https://github.com/")!, notes: [], published: "2026-12-01")
        s.screenshotShortcut = "⌃⇧A"; s.ocrShortcut = "⌃⇧S"; s.hasOriginalResult = true
        s.translations = [.init(title: L10n.tr("menu.translate.off"), value: "", available: true), .init(title: "English", value: "en", available: true)]
        s.pinCount = 2; s.pinsClickThrough = true
        s.hardware = (L10n.tr("hardware.title"), "43%")
        return s
    }

    private static func identifiers(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in (item.identifier == nil ? [] : [item]) + (item.submenu.map(identifiers) ?? []) }
    }

    static func run(_ check: (String, Bool) -> Void) {
        let menu = NSMenu(), target = NSObject()
        for state in ["idle", "recording", "recognizing", "paused", "error"] {
            let s = full(state)
            StatusMenuController.rebuild(menu, s: s, target: target)
            let layout = StatusPanelLayout(menu: menu)
            // A menu item with an action that cannot be reached from the panel is a lost feature.
            let wanted = Set(identifiers(menu).filter { $0.action != nil || $0.submenu != nil }.map { $0.identifier!.rawValue })
            let missing = wanted.subtracting(layout.reachable(in: menu))
            check("\(state) every menu action is reachable from the panel" + (missing.isEmpty ? "" : " missing=\(missing.sorted())"), missing.isEmpty)
            let engine = layout.dictation.first { $0.id == "engine" }
            check("\(state) rows show the label and the current value apart", engine?.title == L10n.tr("ui.8545bbfc5af9") && engine?.value == L10n.tr("engine.iflytek") && (layout.dictation + layout.screenshot + layout.device).allSatisfy { !$0.title.contains("\t") })
            let order = layout.focusOrder(s)
            check("\(state) keyboard order has no repeats and ends at the bottom bar", Set(order).count == order.count && Array(order.suffix(2)) == ["settings", "more"])
            check("\(state) keyboard order skips unavailable controls", order.contains("record") == s.canRecord && order.contains("pause") == !s.busy && order.contains("copy") == !s.busy)
        }

        let controller = StatusPanelController(menu: menu)
        var sent: [String] = [], refreshed = 0, closed = 0
        var presented: [NSMenu] = []
        controller.send = { sent.append($0.identifier?.rawValue ?? "?") }
        controller.refresh = { refreshed += 1 }
        controller.onClose = { closed += 1 }
        controller.present = { shown, _ in presented.append(shown) }
        controller.afterLeaving = { $0() }
        var keyedAtCapture: [Bool] = []
        let seen = FocusIdentity(pid: 4242, appName: "fixture", element: nil, window: nil, role: nil, readable: false, selectedTextWritable: false, value: nil)
        controller.captureTarget = { [weak controller] in keyedAtCapture.append(controller?.window?.acceptsKeyboard ?? true); return seen }
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 875), icon = NSRect(x: 1200, y: 875, width: 24, height: 24)
        func open(keyboard: Bool = false, state: String = "idle") {
            let s = full(state)
            StatusMenuController.rebuild(menu, s: s, target: target)
            controller.update(s, battery: 43)
            controller.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: keyboard)
        }

        controller.update(full("paused"), battery: 12)
        controller.update(full("recording"), battery: 29)
        check("hidden changes neither publish nor start a clock", controller.published == 0 && controller.measured == 0 && !controller.clockRunning)
        open()
        let window = controller.window
        check("opening uses just the latest menu and battery", controller.published == 1 && controller.model.battery == 43 && controller.model.snapshot.phase == .idle && !controller.clockRunning)
        let publications = controller.published
        controller.update(full("idle"), battery: 43)
        check("an identical open panel does not publish again", controller.published == publications)
        check("panel never activates the app and is not key unless asked", window?.styleMask.contains(.nonactivatingPanel) == true && window?.canBecomeKey == false && window?.canBecomeMain == false)
        check("panel reads the dictation target before it may take the keyboard", keyedAtCapture == [false] && controller.target?.pid == 4242)
        check("panel is the designed width and stays on screen", window.map { $0.frame.width == StatusPanelView.width && $0.frame.minX >= screen.minX && $0.frame.maxX <= screen.maxX && $0.frame.minY >= screen.minY && $0.frame.maxY <= screen.maxY && $0.frame.height > 300 } == true)
        check("a panel without the keyboard leaves a new dictation alone", controller.yieldToDictation() == nil && controller.isShown)
        controller.clicked(in: window, at: .zero)
        check("a click inside keeps it open", controller.isShown)
        controller.clicked(in: nil, at: NSPoint(x: icon.midX, y: icon.midY))
        check("a click on its own icon is left to the icon", controller.isShown)
        controller.clicked(in: nil, at: NSPoint(x: 100, y: 100))
        check("a click outside closes it", !controller.isShown && closed == 1)

        open(keyboard: true)
        check("opened by keyboard it may take the keyboard, after the target was read", window?.canBecomeKey == true && keyedAtCapture.last == false)
        let yielded = controller.yieldToDictation()
        check("holding the keyboard it steps aside for a dictation and hands over the target", yielded?.pid == 4242 && !controller.isShown && window?.canBecomeKey == false)
        open(keyboard: true); controller.window?.cancelOperation(nil)
        check("Escape closes", !controller.isShown)

        for id in ["record", "settings", "screenshot", "result.original", "hardware", "update"] {
            open(); sent = []
            controller.perform(id)
            check("\(id) runs its menu item after closing", sent == [id] && !controller.isShown)
        }
        for id in ["pause", "copy"] {
            open(); sent = []; refreshed = 0
            controller.perform(id)
            check("\(id) runs its menu item and stays open with a fresh state", sent == [id] && controller.isShown && refreshed == 1)
        }
        check("copy says it copied", controller.model.copied)
        open(state: "recording"); sent = []
        check("opening again forgets the copied note", !controller.model.copied)
        controller.perform("copy"); controller.perform("engine.apple"); controller.perform("nothing")
        check("unavailable or unknown rows run nothing", sent.isEmpty && controller.isShown)
        controller.recordingSeconds = { 127 }
        controller.tick()
        check("only a visible recording needs a clock", controller.clockRunning)
        check("the clock follows the running dictation", controller.model.snapshot.phase == .recording(127))
        controller.close()

        check("closing the panel stops the recording clock", !controller.clockRunning)
        check("the version label carries the build number", StatusPanelController.versionLabel(["CFBundleShortVersionString": "1.3.7", "CFBundleVersion": "15"]) == "v1.3.7 (15)" && StatusPanelController.versionLabel([:]) == "")

        open(state: "error"); sent = []
        check("a missing permission is offered in the panel", controller.model.layout.resolve == "status")
        controller.perform("status")
        check("resolving runs the menu's resolve item", sent == ["status"])

        open()
        for id in ["engine", "mic", "translate", "screenshot.more", "pins"] {
            guard let copy = controller.choices(id), let original = menu.items.first(where: { $0.identifier?.rawValue == id })?.submenu else { check("\(id) choices exist", false); continue }
            let same = copy !== original && copy.items.count == original.items.count && zip(copy.items, original.items).allSatisfy {
                $0.title == $1.title && $0.state == $1.state && $0.isEnabled == $1.isEnabled && $0.action == $1.action && $0.target === $1.target && ($0.representedObject as? String) == ($1.representedObject as? String) && $0.tag == $1.tag
            }
            check("\(id) choices repeat the submenu with ticks, availability and actions", same)
        }
        let more = controller.choices("more")
        check("the more button holds About and Quit", more?.items.map { $0.identifier?.rawValue ?? "" } == ["about", "quit"] && more?.items.last?.keyEquivalent == "q")
        presented = []; controller.pick("mic")
        check("a pill pops up its own menu and the panel stays", presented.count == 1 && controller.isShown)
        func choose(_ id: String, _ index: Int) -> (NSMenuItem?, Bool) {
            open(); sent = []; presented = []; refreshed = 0
            controller.pick(id)
            let items = presented.first?.items.filter { $0.isEnabled && $0.action != nil && $0.submenu == nil } ?? []
            guard items.indices.contains(index < 0 ? items.count + index : index) else { return (nil, false) }
            let item = items[index < 0 ? items.count + index : index]
            controller.chosen(item)
            return (item, controller.isShown)
        }
        let microphone = choose("mic", -1)
        check("choosing a microphone runs the menu's selector with its value and keeps the panel", sent.count == 1 && microphone.0?.action == NSSelectorFromString("selectMicrophone:") && microphone.0?.target === target && microphone.0?.representedObject as? String == "fixture-mic" && microphone.1 && refreshed == 1)
        let manage = choose("engine", -1)
        check("managing engines from the pill closes the panel first", sent.count == 1 && manage.0?.action == NSSelectorFromString("showEngineSettings") && !manage.1)
        var deferredCapture: (() -> Void)?
        controller.afterLeaving = { deferredCapture = $0 }
        let movie = choose("screenshot.more", -2)
        check("Region recording waits for the panel to disappear", sent.isEmpty && deferredCapture != nil && !movie.1)
        deferredCapture?()
        check("Region recording uses the capture action", sent.count == 1 && movie.0?.action == NSSelectorFromString("startScreenshotMovie"))
        controller.afterLeaving = { $0() }
        let shelf = choose("screenshot.more", -1)
        check("Recents opens from the capture submenu", sent.count == 1 && !shelf.1 && shelf.0?.action == NSSelectorFromString("showCaptureShelf"))
        let more2 = choose("screenshot.more", 0)
        check("a capture from the pill closes the panel before it starts", sent.count == 1 && more2.0?.action == NSSelectorFromString("startFullScreenshot") && !more2.1)

        open()
        check("Return does nothing before a control is chosen", !controller.handle(.activate))
        controller.handle(.next)
        check("the first arrow goes to the switch", controller.model.focus == "pause")
        controller.handle(.previous)
        check("arrows wrap around", controller.model.focus == "more")
        presented = []; controller.handle(.activate)
        check("Return on the more button opens its menu", presented.count == 1)
        controller.handle(.next); controller.handle(.next); sent = []
        controller.handle(.activate)
        check("Return on the microphone button starts recording", sent == ["record"] && !controller.isShown)
        open(); sent = []; controller.handle(.settings)
        check("Command-comma opens settings", sent == ["settings"])
        open(); sent = []; controller.handle(.quit)
        check("Command-Q quits", sent == ["quit"])

        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> StatusPanelKey? { StatusPanelKey.action(keyCode: code, flags: flags) }
        check("panel keys", key(53) == .close && key(43, .command) == .settings && key(12, .command) == .quit && key(125) == .next && key(126) == .previous && key(48) == .next && key(48, .shift) == .previous && key(36) == .activate && key(49) == .activate)
        check("other typing is left alone", key(0) == nil && key(13, .command) == nil && key(53, .command) == nil && key(12) == nil && key(43, [.command, .shift]) == nil)
        check("only close, settings and quit are taken while another app has the keyboard", [StatusPanelKey.close, .settings, .quit].allSatisfy(\.global) && [StatusPanelKey.next, .previous, .activate].allSatisfy { !$0.global })
        var failed = full("idle"); failed.phase = .previousError
        func openFailed() { StatusMenuController.rebuild(menu, s: failed, target: target); controller.update(failed, battery: 43); controller.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: true) }
        openFailed(); sent = []
        let path = controller.model.layout.focusOrder(failed)
        check("after a failed input both the microphone and the fix are on the keyboard path", controller.model.layout.resolve == "status" && Array(path.prefix(3)) == ["pause", "record", "status"])
        controller.handle(.next); controller.handle(.next); controller.handle(.activate)
        check("after a failed input Return on the microphone records again", sent == ["record"])

        open(); sent = []
        let elsewhere = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        elsewhere.isReleasedWhenClosed = false
        let untouched = [StatusPanelKey.next, .previous, .activate].allSatisfy { !controller.monitored($0, in: elsewhere) } && controller.model.focus == nil
        controller.handle(.next)
        let unpressed = !controller.monitored(.activate, in: elsewhere) && !controller.monitored(.next, in: nil)
        check("Tab, Space and Return meant for another window of the app stay there", untouched && unpressed && sent.isEmpty && controller.model.focus == "pause" && controller.isShown)
        check("the panel's own window moves and presses", controller.monitored(.next, in: controller.window) && controller.model.focus == "record" && controller.monitored(.activate, in: controller.window) && sent == ["record"])
        open()
        check("Escape from another window of the app still closes the panel", controller.monitored(.close, in: elsewhere) && !controller.isShown)

        typealias C = StatusPanelController
        check("only an Option click asks for the classic menu", C.wantsClassicMenu(type: .leftMouseDown, flags: .option) && C.wantsClassicMenu(type: .rightMouseDown, flags: .option))
        check("plain, right and Control clicks open the same panel", !C.wantsClassicMenu(type: .leftMouseDown, flags: []) && !C.wantsClassicMenu(type: .rightMouseDown, flags: []) && !C.wantsClassicMenu(type: .rightMouseUp, flags: []) && !C.wantsClassicMenu(type: .leftMouseDown, flags: .control) && !C.wantsClassicMenu(type: .keyDown, flags: .option))
        check("the keyboard is never taken during a dictation", !C.wantsKeyboard(sessionActive: true, byKeyboard: true, voiceOver: true, accessibility: false))
        check("a plain mouse open leaves the keyboard where it is", !C.wantsKeyboard(sessionActive: false, byKeyboard: false, voiceOver: false, accessibility: true))
        check("keyboard, VoiceOver or a missing grant give the panel the keyboard", C.wantsKeyboard(sessionActive: false, byKeyboard: true, voiceOver: false, accessibility: true) && C.wantsKeyboard(sessionActive: false, byKeyboard: false, voiceOver: true, accessibility: true) && C.wantsKeyboard(sessionActive: false, byKeyboard: false, voiceOver: false, accessibility: false))
        controller.close()

        open(state: "recording")
        let before = controller.measured
        var later = full("recording"); later.phase = .recording(70)
        StatusMenuController.rebuild(menu, s: later, target: target); controller.update(later, battery: 43)
        check("updates that cannot change the height do not measure the panel again", controller.measured == before && controller.model.snapshot.phase == .recording(70))
        open(state: "idle")
        check("switching to idle stops the clock without closing", !controller.clockRunning)
        var plain = full("idle"); plain.update = nil
        StatusMenuController.rebuild(menu, s: plain, target: target); controller.update(plain, battery: 43)
        let low = controller.window?.frame ?? .zero
        let grown = full("idle")
        StatusMenuController.rebuild(menu, s: grown, target: target); controller.update(grown, battery: 43)
        let high = controller.window?.frame ?? .zero
        check("a new row makes the panel taller under the same top edge", high.height > low.height && abs(high.maxY - low.maxY) < 0.5)
        controller.close()

        // How long a click takes until the panel is on screen, with the menu already built (printed, not judged).
        func milliseconds(_ work: () -> Void) -> Double { let t = ProcessInfo.processInfo.systemUptime; work(); return (ProcessInfo.processInfo.systemUptime - t) * 1000 }
        StatusMenuController.rebuild(menu, s: full("idle"), target: target)
        let cold = StatusPanelController(menu: menu); cold.captureTarget = { nil }
        cold.update(full("idle"), battery: 43)
        let first = milliseconds { cold.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: false); cold.window?.displayIfNeeded() }
        let repeats = (0..<9).map { _ -> Double in cold.close(); return milliseconds { cold.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: false); cold.window?.displayIfNeeded() } }.sorted()
        cold.close()
        check("repeat opens reuse the measured natural height", cold.measured == 1 && cold.published == 1)
        print(String(format: "[status-panel-timing] open: first %.1f ms, again median %.1f ms, max %.1f ms", first, repeats[4], repeats[8]))

        let short = StatusPanelController(menu: menu)
        short.captureTarget = { nil }
        StatusMenuController.rebuild(menu, s: full("idle"), target: target); short.update(full("idle"), battery: nil)
        short.show(under: nil, screenFrame: NSRect(x: 0, y: 0, width: 1024, height: 420), buttonFrame: NSRect(x: 900, y: 420, width: 24, height: 24), keyboard: false)
        check("a short screen scrolls instead of overflowing", short.model.scrollHeight != nil && (short.window?.frame.height ?? 9999) <= 420)
        short.close()
        short.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: false)
        check("a larger screen removes scrolling without remeasuring", short.model.scrollHeight == nil && short.measured == 1)
        short.close()

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("panel-fixture-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let pipeline = VoicePipeline(configStore: ConfigStore(fileURL: root.appendingPathComponent("config.json")), input: InputSourceController()); pipeline.selfTestMode = true
        let recorder = TriggerStage2Fixtures.Recorder(); pipeline.recorderFactory = { recorder }
        var asked = 0, probed = 0
        pipeline.snapshotFocus = { probed += 1; return nil }; pipeline.insertText = { _, _ in false }
        pipeline.yieldedFocus = { asked += 1; return seen }
        pipeline.holdStarted(source: .hotkey)
        check("a shortcut dictation asks the panel first and uses the target it hands over", asked == 1 && probed == 0 && recorder.begins == 1)
        pipeline.forceEnd(reason: "fixture"); TriggerStage2Fixtures.drain()

        // The open panel takes Escape before the shortcut listener can see it, so it has to end the dictation itself.
        let escaping = StatusPanelController(menu: menu)
        escaping.captureTarget = { nil }
        escaping.escapeCancels(pipeline)
        pipeline.yieldedFocus = { [weak escaping] in escaping?.yieldToDictation() }
        func during(_ source: HoldSource, keyboard: Bool, recognizing: Bool = false, _ act: () -> Void) -> (cancelled: Bool, running: Bool, shown: Bool) {
            pipeline.holdStarted(source: source)
            if recognizing { pipeline.holdEnded() }
            let before = recorder.aborts, started = pipeline.hasActiveSession
            escaping.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: keyboard)
            act()
            let result = (started && recorder.aborts > before, pipeline.hasActiveSession, escaping.isShown)
            escaping.close(); pipeline.forceEnd(reason: "fixture"); TriggerStage2Fixtures.drain()
            return result
        }
        let escape = StatusPanelKey.action(keyCode: 53, flags: [])
        let tapped = during(.menu, keyboard: false) { if let escape, escape.global { escaping.handle(escape) } }
        check("Escape taken by the panel's key tap cancels the recording and closes the panel", tapped == (true, false, false))
        let toggled = during(.toggle, keyboard: false) { escaping.handle(.close) }
        check("Escape cancels a toggle recording with the panel open", toggled == (true, false, false))
        let waiting = during(.menu, keyboard: false, recognizing: true) { escaping.handle(.close) }
        check("Escape cancels while the text is still being recognized", waiting == (true, false, false))
        let keyed = during(.menu, keyboard: true) { escaping.window?.cancelOperation(nil) }
        check("a panel that holds the keyboard during a recording cancels it on Escape too", keyed == (true, false, false))
        let outside = during(.menu, keyboard: false) { escaping.clicked(in: nil, at: NSPoint(x: 100, y: 100)) }
        check("closing the panel any other way leaves the recording running", outside == (false, true, false))
        escaping.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: true)
        pipeline.holdStarted(source: .hotkey)
        check("a panel holding the keyboard is gone before a new recording starts", pipeline.hasActiveSession && !escaping.isShown)
        pipeline.forceEnd(reason: "fixture"); TriggerStage2Fixtures.drain()
        escaping.show(under: nil, screenFrame: screen, buttonFrame: icon, keyboard: false)
        escaping.handle(.close)
        check("Escape without a dictation only closes the panel", !escaping.isShown && !pipeline.hasActiveSession)

        pipeline.yieldedFocus = { nil }
        probed = 0
        pipeline.holdStarted(source: .hotkey)
        check("otherwise the focus is read as before", probed >= 1)
        pipeline.forceEnd(reason: "fixture"); TriggerStage2Fixtures.drain()
    }

    /// Offscreen picture of the panel for design review, on a plain backdrop standing in for the desktop.
    static func renderImage(_ state: String, output: String) -> Int32 {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        let dark = CommandLine.arguments.contains("--preview-brand-theme=dark")
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        app.appearance = appearance
        var s = full(state)
        if !CommandLine.arguments.contains("--preview-update") { s.update = nil }
        if !CommandLine.arguments.contains("--preview-pins") { s.pinCount = 0 }
        let menu = NSMenu(); StatusMenuController.rebuild(menu, s: s, target: NSObject())
        let controller = StatusPanelController(menu: menu)
        controller.model.version = StatusPanelController.versionLabel(Bundle.main.infoDictionary ?? [:])
        controller.update(s, battery: CommandLine.arguments.contains("--preview-no-battery") ? nil : 43)
        controller.prepareForDisplay()
        if let focus = CommandLine.arguments.first(where: { $0.hasPrefix("--preview-focus=") }) { controller.model.focus = String(focus.dropFirst("--preview-focus=".count)) }
        let view = NSHostingView(rootView: StatusPanelView(model: controller.model).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
        view.appearance = appearance
        let size = view.fittingSize
        let margin: CGFloat = 24, scale: CGFloat = 2
        let canvas = NSSize(width: size.width + margin * 2, height: size.height + margin * 2)
        let host = NSWindow(contentRect: NSRect(origin: .zero, size: canvas), styleMask: [.borderless], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false; host.appearance = appearance
        let backdrop = PanelBackdrop(frame: NSRect(origin: .zero, size: canvas)); backdrop.dark = dark; backdrop.panel = NSRect(x: margin, y: margin, width: size.width, height: size.height)
        host.contentView = backdrop; backdrop.addSubview(view); view.frame = backdrop.panel
        backdrop.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        backdrop.displayIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvas.width * scale), pixelsHigh: Int(canvas.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return 3 }
        rep.size = canvas
        backdrop.cacheDisplay(in: backdrop.bounds, to: rep)
        host.close()
        guard let data = rep.representation(using: .png, properties: [:]) else { return 3 }
        do { try data.write(to: URL(fileURLWithPath: output)) } catch { return 3 }
        print("status-panel-render \(Int(size.width))x\(Int(size.height))")
        return 0
    }
}

private final class PanelBackdrop: NSView {
    var dark = false
    var panel = NSRect.zero
    override func draw(_ dirtyRect: NSRect) {
        (dark ? NSColor(white: 0.30, alpha: 1) : NSColor(white: 0.72, alpha: 1)).setFill(); bounds.fill()
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowBlurRadius = 18; shadow.shadowOffset = NSSize(width: 0, height: -6); shadow.shadowColor = NSColor.black.withAlphaComponent(0.3); shadow.set()
        (dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill()
        NSBezierPath(roundedRect: panel, xRadius: 14, yRadius: 14).fill()
        NSGraphicsContext.restoreGraphicsState()
    }
}
