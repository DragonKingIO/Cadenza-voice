import AppKit

/// The permission helper and the launch location check. The system is replaced throughout: nothing is asked, requested or opened.
enum PermissionGuideFixtures {
    static func run(_ check: (String, Bool) -> Void) {
        func c(_ name: String, _ ok: Bool) { check("permission guide: " + name, ok) }

        // Which kind of entry is in the list
        c("a working permission is granted", PermissionEntry.judge(working: true, systemSaysYes: true, grantedUnder: "a", runningAs: "b") == .granted)
        c("allowed by the system but not working is a stale entry", PermissionEntry.judge(working: false, systemSaysYes: true, grantedUnder: nil, runningAs: "b") == .stale)
        c("worked for another build and missing now is a stale entry", PermissionEntry.judge(working: false, systemSaysYes: false, grantedUnder: "a", runningAs: "b") == .stale)
        c("missing for the same build is just missing", PermissionEntry.judge(working: false, systemSaysYes: false, grantedUnder: "b", runningAs: "b") == .missing)
        c("never seen working is just missing", PermissionEntry.judge(working: false, systemSaysYes: false, grantedUnder: nil, runningAs: "b") == .missing
          && PermissionEntry.judge(working: false, systemSaysYes: false, grantedUnder: "a", runningAs: nil) == .missing)

        let suite = "permission-guide-selftest-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        PermissionHistory(defaults: defaults, identity: "first").record(.accessibility)
        let later = PermissionHistory(defaults: defaults, identity: "second")
        c("history keeps the build each permission worked for", later.grantedUnder(.accessibility) == "first" && later.grantedUnder(.screenRecording) == nil)
        PermissionHistory(defaults: defaults, identity: nil).record(.accessibility)
        c("history: an unknown identity does not overwrite", later.grantedUnder(.accessibility) == "first")
        later.record(.accessibility)
        c("history: a new grant replaces the old build", later.grantedUnder(.accessibility) == "second")
        c("this build has a code identity", CodeIdentity.current?.isEmpty == false)

        // Reopening waits for the app to agree to quit
        var reopened = 0
        let refused = ReopenRequest(start: { reopened += 1 })
        refused.quitAndReopen {}
        refused.appWillQuit()
        c("a refused quit reopens nothing, then or at a later quit", reopened == 0)
        var accepted: ReopenRequest!
        accepted = ReopenRequest(start: { reopened += 1 })
        accepted.quitAndReopen { accepted.appWillQuit(); accepted.appWillQuit() }
        c("an accepted quit reopens once", reopened == 1)
        // The shell itself, with `touch` in place of `open`
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("reopen-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        func opens(after pid: Int32) -> Bool {
            try? FileManager.default.removeItem(at: marker)
            let task = PermissionGuide.reopenTask(pid: pid, app: marker.path, arguments: [], opener: "/usr/bin/touch", ticks: 3)
            guard (try? task.run()) != nil else { return false }
            task.waitUntilExit()
            return FileManager.default.fileExists(atPath: marker.path)
        }
        c("the reopen gives up while the old process is still there", !opens(after: ProcessInfo.processInfo.processIdentifier))
        let gone = Process(); gone.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try? gone.run(); gone.waitUntilExit()
        c("the reopen happens once the old process is gone", gone.processIdentifier > 0 && opens(after: gone.processIdentifier))

        // Asking from a new process
        c("an ordinary launch is not a status query", TCC.statusExitCode(arguments: ["Cadenza"], listen: { true }, screen: { true }) == nil
          && TCC.statusExitCode(arguments: ["Cadenza", "--permission-status=other"], listen: { true }, screen: { true }) == nil)
        c("a status query answers with its own exit codes", TCC.statusExitCode(arguments: ["Cadenza", "--permission-status=listen"], listen: { true }, screen: { false }) == 10
          && TCC.statusExitCode(arguments: ["Cadenza", "--permission-status=screen"], listen: { true }, screen: { false }) == 11)
        c("a status query really asks (it is not an isolated mode)", !TCC.isolates(arguments: ["Cadenza", "--permission-status=screen"]))
        var answers: [Bool?] = []
        TCC.askInNewProcess(.screen) { answers.append($0) }
        c("a test run starts no second process and requests nothing", answers == [nil] && !TCC.axRequest() && !TCC.listenRequest() && !TCC.hidListenRequest() && !TCC.hidListenAllowed())
        c("only the two status exit codes are an answer", TCC.statusAnswer(exited: true, status: 10) == true && TCC.statusAnswer(exited: true, status: 11) == false
          && TCC.statusAnswer(exited: true, status: 0) == nil && TCC.statusAnswer(exited: false, status: 10) == nil)

        // The flow, against a fake system
        var reading = PermissionReading(entry: .missing)
        var events: [String] = [], second: ((Bool?) -> Void)?
        let guide = PermissionGuide()
        guide.system = PermissionGuide.System(read: { _ in reading }, request: { events.append("request " + $0.rawValue) },
                                              openSettings: { events.append("open " + $0.settingsPane) },
                                              askAgain: { permission, done in events.append("again " + permission.rawValue); second = done }, showsPanel: false)
        guide.grant(.accessibility)
        c("a missing permission is requested first, then its page opens", events == ["request accessibility", "open Privacy_Accessibility"] && guide.model?.entry == .missing)
        events = []; for _ in 0..<4 { guide.check() }
        c("accessibility is watched in this process only", events.isEmpty && guide.model != nil)
        reading = PermissionReading(entry: .granted); guide.check()
        c("the panel closes once the permission works", guide.model == nil)
        events = []; guide.grant(.screenRecording)
        c("an already granted permission only opens its page", events == ["open Privacy_ScreenCapture"] && guide.model == nil)

        reading = PermissionReading(entry: .stale); events = []
        guide.grant(.inputMonitoring)
        c("a left over entry opens the replace instructions", guide.model?.entry == .stale && events == ["request inputMonitoring", "open Privacy_ListenEvent"])
        events = []; for _ in 0..<4 { guide.check() }
        c("a new process is asked, one question at a time", events == ["again inputMonitoring"])
        second?(false); events = []; for _ in 0..<2 { guide.check() }
        c("and asked again after a no", events == ["again inputMonitoring"] && guide.model?.phase == .drag)
        second?(true)
        c("a grant this process cannot see asks for a restart", guide.model?.phase == .restart)
        events = []; for _ in 0..<2 { guide.check() }
        c("the restart state keeps asking", events == ["again inputMonitoring"])
        second?(nil)
        c("a query without an answer changes nothing", guide.model?.phase == .restart)
        for _ in 0..<2 { guide.check() }; second?(false)
        c("a switch turned off again brings the instructions back", guide.model?.phase == .drag)
        reading = PermissionReading(entry: .stale, processSaysYes: true); events = []
        guide.grant(.inputMonitoring); events = []; for _ in 0..<4 { guide.check() }
        c("when this process already hears yes, a new process is not asked", events.isEmpty)
        reading = PermissionReading(entry: .missing); guide.check()
        c("removing the old entry switches to the plain instructions", guide.model?.entry == .missing)
        events = []; guide.grant(.screenRecording); for _ in 0..<2 { guide.check() }
        let outdated = second
        guide.grant(.accessibility); outdated?(true)
        c("a late answer for a replaced panel is ignored", guide.model?.permission == .accessibility && guide.model?.phase == .drag)
        guide.close()
        c("closing forgets the panel", guide.model == nil)
        guide.system.linger = 60; reading = PermissionReading(entry: .missing); guide.grant(.accessibility)
        reading = PermissionReading(entry: .granted); guide.check()
        c("a grant shows as done before the panel closes", guide.model?.phase == .done)
        events = []; reading = PermissionReading(entry: .missing); guide.check()
        c("a finished panel asks nothing more", events.isEmpty && guide.model?.phase == .done)
        guide.close()
        guide.system.linger = 60; reading = PermissionReading(entry: .missing); guide.grant(.screenRecording)
        for _ in 0..<2 { guide.check() }
        let pending = second
        reading = PermissionReading(entry: .granted); guide.check(); pending?(true)
        c("a late answer does not turn done into restart", guide.model?.phase == .done)
        guide.close()
        c("the arrows point at System Settings", PermissionGuide.side(of: CGRect(x: 0, y: 0, width: 700, height: 500), from: CGRect(x: 720, y: 0, width: 400, height: 300)) == .left
          && PermissionGuide.side(of: CGRect(x: 700, y: 0, width: 700, height: 500), from: CGRect(x: 280, y: 0, width: 400, height: 300)) == .right
          && PermissionGuide.side(of: nil, from: .zero) == .left)

        // Where the panel goes
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 870), size = CGSize(width: 380, height: 240)
        let left = PermissionGuide.origin(beside: CGRect(x: 100, y: 200, width: 700, height: 500), size: size, visible: visible)
        c("beside System Settings on the right when there is room", left == CGPoint(x: 812, y: 330))
        let right = PermissionGuide.origin(beside: CGRect(x: 700, y: 200, width: 720, height: 500), size: size, visible: visible)
        c("otherwise on the left", right == CGPoint(x: 308, y: 330))
        let full = PermissionGuide.origin(beside: CGRect(x: 0, y: 0, width: 1440, height: 870), size: size, visible: visible)
        c("otherwise over its lower right corner", full == CGPoint(x: 1048, y: 12))
        c("and never off the screen", visible.contains(CGRect(origin: PermissionGuide.origin(beside: CGRect(x: -300, y: -400, width: 600, height: 500), size: size, visible: visible), size: size))
          && visible.contains(CGRect(origin: PermissionGuide.origin(beside: nil, size: size, visible: visible), size: size)))

        // The drag itself
        let app = URL(fileURLWithPath: "/Applications/Example.app")
        c("the drag carries the app as a file", (app as NSURL).writableTypes(for: NSPasteboard(name: .drag)).contains(.fileURL))
        c("the drag can never move or delete the app", !AppIconDragView.operations(.outsideApplication).contains(.move) && !AppIconDragView.operations(.outsideApplication).contains(.delete)
          && AppIconDragView.operations(.outsideApplication).contains(.copy) && AppIconDragView.operations(.withinApplication).isEmpty)
        c("a test or preview copy cannot be dragged into a list", !AppIconDragView(appURL: app).draggable)
        let panel = PermissionGuide.makePanel(model: PermissionGuideModel(permission: .screenRecording, entry: .missing))
        c("the panel floats without taking over the app in front", panel.level == .floating && panel.styleMask.contains(.nonactivatingPanel) && !panel.hidesOnDeactivate && panel.frame.height > 150)

        // Where the app runs from
        func place(_ path: String, readOnly: Bool = false) -> LaunchLocation { LaunchLocation.classify(path: path, home: "/Users/example", readOnlyVolume: readOnly) }
        c("launch: Applications is fine", place("/Applications/Cadenza.app") == .fine && place("/Users/example/Applications/Cadenza.app") == .fine)
        c("launch: a read-only volume is a disk image", place("/Volumes/Cadenza 1.0/Cadenza.app", readOnly: true) == .diskImage)
        c("launch: an app installed on another drive is fine", place("/Volumes/External/Applications/Cadenza.app") == .fine)
        c("launch: the Downloads folder", place("/Users/example/Downloads/Cadenza.app") == .downloads && place("/Users/example/Downloads/Cadenza-1.0/Cadenza.app") == .downloads)
        c("launch: a translocated copy", place("/private/var/folders/ab/cd/T/AppTranslocation/0A1B/d/Cadenza.app", readOnly: true) == .translocated)
        c("launch: a bare executable is left alone", place("/Users/example/Downloads/Cadenza") == .fine)
        c("launch: a test run never prompts", LaunchLocationPrompt.runIfNeeded(.diskImage))
        c("self-tests draw the app's own icon", !FileIcon.systemService && FileIcon.image("/Applications").isValid && FileIcon.image("/Applications").size.width > 0)
        let prompt = LaunchLocationPrompt.window(for: .downloads)
        c("launch: the prompt cannot be closed without an answer", !prompt.styleMask.contains(.closable) && prompt.frame.height > 250 && abs(prompt.frame.width - LaunchLocationView.width) < 1)
    }
}
