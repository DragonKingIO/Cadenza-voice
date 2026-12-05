import AppKit
import SwiftUI
import Security

// Help with the three permissions that macOS manages as a list in System Settings: ask the system (so that the app appears
// in the list), open the page, and show a small floating panel with the app icon that can be dragged into the list.
// Microphone and Speech Recognition have no such list to drag into; they only use the system prompt.

enum GuidedPermission: String, CaseIterable {
    case accessibility, inputMonitoring, screenRecording

    var settingsPane: String {
        switch self {
        case .accessibility: return "Privacy_Accessibility"
        case .inputMonitoring: return "Privacy_ListenEvent"
        case .screenRecording: return "Privacy_ScreenCapture"
        }
    }
    var title: String {
        switch self {
        case .accessibility: return L10n.tr("ui.b8f88aeead15")
        case .inputMonitoring: return L10n.tr("permission.monitoring")
        case .screenRecording: return L10n.tr("permission.screen")
        }
    }
    var symbol: String {
        switch self {
        case .accessibility: return "accessibility"
        case .inputMonitoring: return "keyboard.fill"
        case .screenRecording: return "rectangle.dashed.badge.record"
        }
    }
    /// The same colours as the rows in Settings → Privacy.
    var tint: Color {
        switch self {
        case .accessibility: return .blue
        case .inputMonitoring: return Color(nsColor: .systemGray)
        case .screenRecording: return .purple
        }
    }
    /// macOS keeps its answer for these two for the life of a process, so a new grant may need the app to be reopened.
    var mayNeedRestart: Bool { self != .accessibility }
}

/// What the app can tell about its entry in the System Settings list.
enum PermissionEntry: String, Equatable {
    case granted, missing
    /// An entry is probably there and switched on, but it does not apply to this copy: it has to be removed and added again.
    case stale

    /// - working: the permission works in this process.
    /// - systemSaysYes: macOS answers "allowed", whether or not the permission works.
    /// - grantedUnder: the code identity this app had when the permission was last seen working.
    /// - runningAs: the code identity of this process.
    static func judge(working: Bool, systemSaysYes: Bool, grantedUnder: String?, runningAs: String?) -> PermissionEntry {
        if working { return .granted }
        if systemSaysYes { return .stale }
        if let grantedUnder, let runningAs, grantedUnder != runningAs { return .stale }
        return .missing
    }
}

struct PermissionReading: Equatable {
    var entry: PermissionEntry
    /// macOS already answers "allowed" inside this process, so asking again from a new process would tell nothing.
    var processSaysYes = false
}

/// The code identity that macOS ties a grant to: the designated requirement. A build signed with a certificate keeps it
/// from one build to the next; a build signed ad hoc gets a new one every time.
enum CodeIdentity {
    static let current: String? = {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var onDisk: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &onDisk) == errSecSuccess, let onDisk else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(onDisk, [], &requirement) == errSecSuccess, let requirement else { return nil }
        var text: CFString?
        guard SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text else { return nil }
        return text as String
    }()
}

/// Remembers under which code identity each permission was last seen working. A permission that is missing now and worked
/// under another identity has an old entry in System Settings.
struct PermissionHistory {
    var defaults: UserDefaults = DataDirectory.defaults
    var identity: String? = CodeIdentity.current

    private func key(_ permission: GuidedPermission) -> String { "permissionGrantedUnder." + permission.rawValue }
    func grantedUnder(_ permission: GuidedPermission) -> String? { defaults.string(forKey: key(permission)) }
    func record(_ permission: GuidedPermission) {
        guard let identity, grantedUnder(permission) != identity else { return }
        defaults.set(identity, forKey: key(permission))
    }
    /// For the running app only: test and preview runs leave the saved history alone.
    static func noteWorking(_ permission: GuidedPermission) { if !TCC.isolated { PermissionHistory().record(permission) } }
}

@Observable final class PermissionGuideModel {
    enum Phase: Equatable {
        case drag
        /// Switched on, but this process only learns about it after a restart.
        case restart
        /// Works now; shown for a moment before the panel closes.
        case done
    }
    /// The side of the panel on which System Settings is, so that the arrows point at it.
    enum Side: Equatable { case left, right }
    let permission: GuidedPermission
    var entry: PermissionEntry
    var phase: Phase = .drag
    var side: Side = .left
    init(permission: GuidedPermission, entry: PermissionEntry) { self.permission = permission; self.entry = entry }
}

final class PermissionGuide: NSObject, NSWindowDelegate {
    static let shared = PermissionGuide()

    /// Everything that touches the system, replaceable in tests.
    struct System {
        var read: (GuidedPermission) -> PermissionReading
        var request: (GuidedPermission) -> Void
        var openSettings: (GuidedPermission) -> Void
        var askAgain: (GuidedPermission, @escaping (Bool?) -> Void) -> Void
        var showsPanel: Bool
        /// How long the "all set" state stays before the panel closes.
        var linger: TimeInterval = 0
        static let live = System(read: PermissionGuide.read, request: PermissionGuide.request, openSettings: PermissionGuide.openSettings,
                                 askAgain: PermissionGuide.askAgain, showsPanel: true, linger: 1.6)
    }
    var system = System.live
    private(set) var model: PermissionGuideModel?
    private var panel: NSPanel?
    private var timer: Timer?
    private var settingsObserver: NSObjectProtocol?
    private var ticks = 0
    private var asking = false
    private var placed = false

    // MARK: The live system

    static func read(_ permission: GuidedPermission) -> PermissionReading {
        // Inspection runs ask the system nothing; they can name the state to draw.
        if TCC.isolated { return PermissionReading(entry: inspectionEntry ?? .missing) }
        let working: Bool, saysYes: Bool
        switch permission {
        case .accessibility: working = FocusProbe.accessibilityTrusted; saysYes = TCC.axTrusted()
        case .inputMonitoring: let state = PermissionProbe.monitor(); working = state == .granted; saysYes = state != .denied
        case .screenRecording: working = TCC.screenGranted(); saysYes = working
        }
        let history = PermissionHistory()
        if working { history.record(permission) }
        return PermissionReading(entry: .judge(working: working, systemSaysYes: saysYes, grantedUnder: history.grantedUnder(permission), runningAs: history.identity),
                                 processSaysYes: saysYes)
    }
    static var inspectionEntry: PermissionEntry? {
        guard TCC.isolated, let flag = CommandLine.arguments.first(where: { $0.hasPrefix("--preview-permission-state=") }) else { return nil }
        return PermissionEntry(rawValue: String(flag.dropFirst("--preview-permission-state=".count)))
    }
    /// The system request puts the app into the list (switched off) and may show macOS's own notice.
    static func request(_ permission: GuidedPermission) {
        switch permission {
        case .accessibility: TCC.axRequest()
        case .inputMonitoring: TCC.listenRequest()
        case .screenRecording: TCC.screenRequest()
        }
    }
    static func openSettings(_ permission: GuidedPermission) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + permission.settingsPane) { NSWorkspace.shared.open(url) }
    }
    static func askAgain(_ permission: GuidedPermission, _ done: @escaping (Bool?) -> Void) {
        switch permission {
        case .accessibility: done(nil)
        case .inputMonitoring: TCC.askInNewProcess(.listen, done)
        case .screenRecording: TCC.askInNewProcess(.screen, done)
        }
    }

    // MARK: Flow

    /// The "allow" button of one of the three permissions.
    func grant(_ permission: GuidedPermission) {
        let reading = system.read(permission)
        if reading.entry == .granted { close(); system.openSettings(permission); return }
        system.request(permission)
        system.openSettings(permission)
        close()
        model = PermissionGuideModel(permission: permission, entry: reading.entry)
        Log.write("permission-guide open permission=\(permission.rawValue) entry=\(reading.entry.rawValue)")
        if system.showsPanel { showPanel() }
    }

    /// Called every second while the panel is open: close it once the permission works.
    func check() {
        guard let model, model.phase != .done else { return }
        ticks += 1
        PermissionProbe.forget()
        let reading = system.read(model.permission)
        if reading.entry == .granted {
            Log.write("permission-guide granted permission=\(model.permission.rawValue)")
            finish(model)
            NotificationCenter.default.post(name: .permissionsChanged, object: nil)
            return
        }
        // An entry that was removed or added again changes what the panel should say.
        if model.entry != reading.entry { model.entry = reading.entry; resizePanel() }
        // Asked in the restart state too: the switch can be turned off again before the app is reopened.
        guard model.permission.mayNeedRestart, !reading.processSaysYes, !asking, ticks % 2 == 0 else { return }
        asking = true
        system.askAgain(model.permission) { [weak self, weak model] allowed in
            guard let self, let model, self.model === model else { return } // an answer for a panel that is gone
            self.asking = false
            // The grant may have reached this process meanwhile, and a query that failed says nothing.
            guard model.phase != .done, let allowed else { return }
            let next: PermissionGuideModel.Phase = allowed ? .restart : .drag
            guard model.phase != next else { return }
            Log.write("permission-guide \(allowed ? "needs-restart" : "withdrawn") permission=\(model.permission.rawValue)")
            model.phase = next
            self.resizePanel()
        }
    }

    private func finish(_ model: PermissionGuideModel) {
        guard system.linger > 0 else { close(); return }
        timer?.invalidate(); timer = nil
        model.phase = .done
        resizePanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + system.linger) { [weak self, weak model] in
            guard let self, let model, self.model === model else { return }
            self.close()
        }
    }

    func close() {
        timer?.invalidate(); timer = nil
        if let settingsObserver { NSWorkspace.shared.notificationCenter.removeObserver(settingsObserver) }
        settingsObserver = nil
        let closing = panel
        panel = nil; model = nil; ticks = 0; asking = false; placed = false
        closing?.delegate = nil
        closing?.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) { close() }

    // MARK: Panel

    private static let settingsBundleID = "com.apple.systempreferences"

    static func makePanel(model: PermissionGuideModel) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: PermissionGuideView.width, height: 360),
                            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = Brand.name
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { panel.standardWindowButton(button)?.isHidden = true }
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: PermissionGuideView(model: model, restart: { PermissionGuide.relaunch() }))
        host.safeAreaRegions = [] // the content runs under the transparent title bar and sets its own top margin
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
        return panel
    }

    private func showPanel() {
        guard let model else { return }
        let panel = Self.makePanel(model: model)
        panel.delegate = self
        self.panel = panel
        place()
        panel.orderFrontRegardless()
        // System Settings takes a moment to open; move next to its window once it is there.
        for delay in [0.5, 1.2, 2.4] { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak panel] in guard let self, panel != nil, self.panel === panel, !self.placed else { return }; self.place() } }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        settingsObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == Self.settingsBundleID { self?.close() }
        }
    }

    private func resizePanel() {
        DispatchQueue.main.async { [weak self] in
            guard let panel = self?.panel, let host = panel.contentView else { return }
            host.layoutSubtreeIfNeeded()
            let top = panel.frame.maxY
            panel.setContentSize(host.fittingSize)
            panel.setFrameOrigin(NSPoint(x: panel.frame.minX, y: top - panel.frame.height))
        }
    }

    private func place() {
        guard let panel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let settings = Self.settingsWindowFrame()
        let target = settings.flatMap { frame in NSScreen.screens.first { $0.frame.intersects(frame) } } ?? screen
        panel.setFrameOrigin(Self.origin(beside: settings, size: panel.frame.size, visible: target.visibleFrame))
        model?.side = Self.side(of: settings, from: panel.frame)
        if settings != nil { placed = true }
    }

    /// Beside the System Settings window when there is room, otherwise over its lower right corner. Never off the screen.
    static func origin(beside settings: CGRect?, size: CGSize, visible: CGRect) -> CGPoint {
        let gap: CGFloat = 12
        var point: CGPoint
        if let settings {
            if settings.maxX + gap + size.width <= visible.maxX { point = CGPoint(x: settings.maxX + gap, y: settings.midY - size.height / 2) }
            else if settings.minX - gap - size.width >= visible.minX { point = CGPoint(x: settings.minX - gap - size.width, y: settings.midY - size.height / 2) }
            else { point = CGPoint(x: settings.maxX - size.width - gap, y: settings.minY + gap) }
        } else { point = CGPoint(x: visible.maxX - size.width - 24, y: visible.midY - size.height / 2) }
        point.x = min(max(point.x, visible.minX), max(visible.minX, visible.maxX - size.width))
        point.y = min(max(point.y, visible.minY), max(visible.minY, visible.maxY - size.height))
        return point
    }

    static func side(of settings: CGRect?, from panel: CGRect) -> PermissionGuideModel.Side {
        guard let settings else { return .left }
        return panel.midX >= settings.midX ? .left : .right
    }

    /// Where the System Settings window is, in AppKit coordinates. Window positions need no permission.
    private static func settingsWindowFrame() -> CGRect? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID).first?.processIdentifier,
              let height = NSScreen.screens.first?.frame.height,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let frames = windows.compactMap { info -> CGRect? in
            guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid, (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 300 else { return nil }
            return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
        }
        return frames.max { $0.width * $0.height < $1.width * $1.height }
    }

    /// The reopen asked for by the panel; `AppDelegate` tells it when the app really quits.
    static let reopen = ReopenRequest(start: {
        let task = reopenTask(pid: ProcessInfo.processInfo.processIdentifier, app: Bundle.main.bundlePath,
                              arguments: Array(CommandLine.arguments.dropFirst()))
        do { try task.run() } catch { Log.write("permission-guide relaunch-failed") }
    })

    /// Quits and opens this same copy again, with the same arguments. Nothing is opened if the app refuses to quit.
    static func relaunch() {
        guard !TCC.isolated else { return }
        reopen.quitAndReopen { NSApp.terminate(nil) }
    }

    /// A shell that waits for the old process to be gone and then opens the app. If the process is still there after the
    /// wait (`ticks` tenths of a second), it gives up.
    static func reopenTask(pid: Int32, app: String, arguments: [String], opener: String = "/usr/bin/open", ticks: Int = 100) -> Process {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        let script = "pid=$1; opener=$2; app=$3; ticks=$4; shift 4; n=0; " +
            "while kill -0 \"$pid\" 2>/dev/null; do [ $n -ge $ticks ] && exit 0; sleep 0.1; n=$((n+1)); done; " +
            "if [ $# -gt 0 ]; then \"$opener\" \"$app\" --args \"$@\"; else \"$opener\" \"$app\"; fi"
        task.arguments = ["-c", script, "sh", String(pid), opener, app, String(ticks)] + arguments
        return task
    }
}

/// A reopen that waits for the app to agree to quit. The app can refuse, or take a while to answer.
final class ReopenRequest {
    private var pending = false
    private let start: () -> Void
    init(start: @escaping () -> Void) { self.start = start }

    /// `quit` comes back only when the app stays. Then nothing is reopened, neither now nor at a later quit.
    func quitAndReopen(_ quit: () -> Void) { pending = true; quit(); pending = false }

    /// The app is really quitting.
    func appWillQuit() {
        guard pending else { return }
        pending = false
        start()
    }
}

// MARK: - Views

/// The drag card. The whole card starts the drag; what travels is the app itself as a file, the same thing Finder hands
/// over when the app is dragged from a folder.
final class AppIconDragView: NSView, NSDraggingSource {
    static let iconSize: CGFloat = 76
    static let iconTop: CGFloat = 16
    let appURL: URL
    /// Off in test and preview runs: such a copy shares the Bundle ID of the installed app, and adding it to a list would
    /// replace the installed app's entry.
    let draggable: Bool
    private let icon: NSImage
    private var pressed: NSEvent?
    private var hovering = false { didSet { if oldValue != hovering { needsDisplay = true } } }

    init(appURL: URL = Bundle.main.bundleURL, draggable: Bool = !TCC.isolated) {
        self.appURL = appURL; self.draggable = draggable
        icon = NSWorkspace.shared.icon(forFile: appURL.path)
        super.init(frame: NSRect(x: 0, y: 0, width: 200, height: 130))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(L10n.format("permission.guide.icon", String(describing: Brand.name)))
        toolTip = L10n.format("permission.guide.icon", String(describing: Brand.name))
    }
    required init?(coder: NSCoder) { fatalError("unsupported") }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var iconRect: NSRect { NSRect(x: (bounds.width - Self.iconSize) / 2, y: Self.iconTop, width: Self.iconSize, height: Self.iconSize) }

    override func draw(_ dirtyRect: NSRect) {
        let rect = hovering && draggable ? iconRect.insetBy(dx: -4, dy: -4) : iconRect
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(hovering ? 0.32 : 0.22)
        shadow.shadowBlurRadius = hovering ? 14 : 9
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.set()
        icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func resetCursorRects() { if draggable { addCursorRect(bounds, cursor: .openHand) } }
    override func mouseDown(with event: NSEvent) { pressed = event }
    override func mouseDragged(with event: NSEvent) {
        guard draggable, let start = pressed, hypot(event.locationInWindow.x - start.locationInWindow.x, event.locationInWindow.y - start.locationInWindow.y) > 3 else { return }
        pressed = nil
        let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        item.setDraggingFrame(iconRect, contents: icon)
        beginDraggingSession(with: [item], event: start, source: self)
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        Self.operations(context)
    }
    /// Never move or delete: dropping the icon on a folder or the Trash must not take the app away.
    static func operations(_ context: NSDraggingContext) -> NSDragOperation { context == .outsideApplication ? [.copy, .link, .generic] : [] }
}

private struct AppIconDrag: NSViewRepresentable {
    func makeNSView(context: Context) -> AppIconDragView { AppIconDragView() }
    func updateNSView(_ view: AppIconDragView, context: Context) {}
}

/// Three chevrons that light up one after another, pointing at the System Settings window.
private struct PointingChevrons: View {
    let side: PermissionGuideModel.Side
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion || TCC.isolated)) { context in
            let step = reduceMotion || TCC.isolated ? -1 : Int(context.date.timeIntervalSinceReferenceDate * 4) % 4
            HStack(spacing: 1) {
                ForEach(0..<3, id: \.self) { index in
                    let order = side == .left ? 2 - index : index
                    Image(systemName: side == .left ? "chevron.compact.left" : "chevron.compact.right")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color(nsColor: DesignTokens.accent))
                        .opacity(step < 0 ? 0.35 + 0.25 * Double(order) : step == order ? 1 : 0.28)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A filled jade button that looks the same whether or not its window is the key one; a system prominent button turns grey
/// in a panel that does not take over from the app in front.
struct JadeButtonStyle: ButtonStyle {
    var fills = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 20).frame(maxWidth: fills ? .infinity : nil, minHeight: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LinearGradient(colors: [Color(nsColor: DesignTokens.jade).opacity(0.9), Color(nsColor: DesignTokens.jade)], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.78 : 1)
            .contentShape(Rectangle())
    }
}

struct PermissionGuideView: View {
    static let width: CGFloat = 400
    var model: PermissionGuideModel
    var restart: () -> Void

    private var name: String { Brand.name }
    private var accent: Color { Color(nsColor: DesignTokens.accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch model.phase {
            case .drag: dragContent
            case .restart: finished(L10n.tr("permission.guide.restart.title"), L10n.format("permission.guide.restart.body", name), button: true)
            case .done: finished(L10n.tr("permission.guide.done.title"), L10n.format("permission.guide.done.body", name, model.permission.title), button: false)
            }
        }
        .padding(.horizontal, 20).padding(.top, 36).padding(.bottom, 18)
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(alignment: .top) {
            LinearGradient(colors: [accent.opacity(0.16), accent.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 130)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func wrapped(_ text: String) -> some View { Text(text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }

    private var header: some View {
        HStack(spacing: 12) {
            RowIcon(symbol: model.permission.symbol, tint: model.permission.tint, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.entry == .stale ? L10n.format("permission.guide.stale.title", name) : L10n.format("permission.guide.title", name, model.permission.title))
                    .font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(L10n.format("permission.guide.where", model.permission.title)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var dragCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(accent.opacity(0.08))
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(accent.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5]))
            VStack(spacing: 0) {
                HStack {
                    if model.side == .left { PointingChevrons(side: .left) }
                    Spacer()
                    if model.side == .right { PointingChevrons(side: .right) }
                }
                .padding(.horizontal, 26).frame(height: AppIconDragView.iconSize).padding(.top, AppIconDragView.iconTop)
                Spacer(minLength: 0)
                Text(L10n.tr("permission.guide.dragMe")).font(.callout.weight(.semibold)).foregroundStyle(accent).padding(.bottom, 12)
            }
            AppIconDrag()
        }
        .frame(height: 134)
    }

    private func step<Extra: View>(_ number: Int, _ text: String, @ViewBuilder extra: () -> Extra) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: String(number)).font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color(nsColor: .windowBackgroundColor)).frame(width: 20, height: 20).background(Circle().fill(accent))
            wrapped(text).font(.callout)
            extra()
        }
    }

    /// What the step ends with, drawn small: a switch that is on, or the minus button under the list.
    private var switchPicture: some View {
        Capsule().fill(Color.green).frame(width: 30, height: 17)
            .overlay(alignment: .trailing) { Circle().fill(.white).padding(1.5) }
            .accessibilityHidden(true)
    }
    private var minusPicture: some View {
        Image(systemName: "minus").font(.system(size: 11, weight: .bold)).frame(width: 30, height: 19)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var dragContent: some View {
        header
        dragCard
        VStack(spacing: 9) {
            if model.entry == .stale {
                step(1, L10n.format("permission.guide.step.remove", name)) { minusPicture }
                step(2, L10n.tr("permission.guide.step.drag")) { EmptyView() }
                step(3, L10n.format("permission.guide.step.switch", name)) { switchPicture }
            } else {
                step(1, L10n.tr("permission.guide.step.drag")) { EmptyView() }
                step(2, L10n.format("permission.guide.step.switch", name)) { switchPicture }
            }
        }
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: model.entry == .stale ? "arrow.triangle.2.circlepath" : "lightbulb").foregroundStyle(model.entry == .stale ? Color.orange : .secondary)
            VStack(alignment: .leading, spacing: 5) {
                wrapped(model.entry == .stale ? L10n.format("permission.guide.stale.why", name) : L10n.tr("permission.guide.oldHint"))
                if model.permission.mayNeedRestart { wrapped(L10n.format("permission.guide.reopenHint", name)) }
                wrapped(L10n.format("permission.guide.fallback", name))
                Button(L10n.tr("permission.guide.reveal")) { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(accent)
            }
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(11).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
    }

    private func finished(_ title: String, _ body: String, button: Bool) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                .frame(width: 58, height: 58).background(Circle().fill(LinearGradient(colors: [Color.green.opacity(0.8), .green], startPoint: .top, endPoint: .bottom)))
                .shadow(color: .green.opacity(0.35), radius: 10, y: 4).accessibilityHidden(true)
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(body).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if button { Button(L10n.tr("permission.guide.restart.button"), action: restart).buttonStyle(JadeButtonStyle()).keyboardShortcut(.defaultAction).padding(.top, 4) }
        }
        .frame(maxWidth: .infinity).padding(.bottom, 8)
    }
}
