import AppKit
import Darwin

/// Two running copies each hear the shortcut and each type the text, so every dictation appears twice.
/// That happened when macOS reopened an unpacked backup at login next to the installed app.
/// Exactly one ordinary launch may run: the copy in /Applications wins over any other copy.
enum SingleInstance {
    enum Decision: Equatable { case proceed, yield, replace }

    private static var descriptor: Int32 = -1

    /// Self-tests, probes and previews carry a "--" flag and end by themselves; they never compete with the app.
    static func applies(_ arguments: [String]) -> Bool {
        !arguments.dropFirst().contains { $0.hasPrefix("--") && $0 != "--show-main" }
    }

    static func isInstalled(_ path: String) -> Bool {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path.hasPrefix("/Applications/")
    }

    /// `other` is the bundle path of a copy that is already running, or nil.
    static func decide(own: String, other: String?) -> Decision {
        guard let other else { return .proceed }
        return isInstalled(own) && !isInstalled(other) ? .replace : .yield
    }

    /// Opens the lock file and takes it without waiting. nil: the file can't be used, so there is nothing to compare.
    static func lock(_ url: URL) -> (descriptor: Int32, held: Bool)? {
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        return (fd, flock(fd, LOCK_EX | LOCK_NB) == 0)
    }

    /// Arguments of another process, to leave self-tests of the same app alone.
    static func arguments(of pid: pid_t) -> [String]? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &data, &size, nil, 0) == 0, size > 4 else { return nil }
        let count = Int(data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        var parts = data[4..<size].split(separator: 0, omittingEmptySubsequences: true).map { String(decoding: $0, as: UTF8.self) }
        guard !parts.isEmpty else { return nil }
        parts.removeFirst() // the executable path precedes argv
        return Array(parts.prefix(count))
    }

    private static func others() -> [NSRunningApplication] {
        guard let id = Bundle.main.bundleIdentifier else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).filter {
            $0.processIdentifier != me && !$0.isTerminated && applies(arguments(of: $0.processIdentifier) ?? [])
        }
    }

    private static func waitUntil(_ seconds: Double, _ done: () -> Bool) -> Bool {
        let end = ProcessInfo.processInfo.systemUptime + seconds
        while !done() {
            if ProcessInfo.processInfo.systemUptime >= end { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return true
    }

    /// Repeats `attempt` until it works or the user gives up.
    static func settle(attempt: () -> Bool, askAgain: () -> Bool) -> Bool {
        while !attempt() { if !askAgain() { return false } }
        return true
    }

    private static func askToRetry(_ path: String) -> Bool {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.format("instance.other.title", Brand.name)
        alert.informativeText = L10n.tr("instance.other.body") + (path.isEmpty ? "" : "\n\n" + path)
        alert.addButton(withTitle: L10n.tr("ui.b8784c8dd563"))
        alert.addButton(withTitle: L10n.format("ui.86a56484fcd8", Brand.name))
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Returns only if this copy should keep running.
    static func claim() {
        guard applies(CommandLine.arguments) else { return }
        let own = Bundle.main.bundlePath
        // The lock lives on this Mac, not in the data folder: that one may be on a disk that is not connected.
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local", isDirectory: true)
        try? FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let file = caches.appendingPathComponent("running.lock")
        var held = false
        if let result = lock(file) { descriptor = result.descriptor; held = result.held }
        func lockTaken() -> Bool { descriptor < 0 || held || { held = flock(descriptor, LOCK_EX | LOCK_NB) == 0; return held }() }

        // Copies from before this check hold no lock, so running apps are compared as well.
        // A copy that is just quitting (update, restart) gets a moment to leave.
        if waitUntil(others().isEmpty && lockTaken() ? 0 : 3, { others().isEmpty && lockTaken() }) { return }
        let rivals = others()
        // Two new copies starting together: the lock decides, unless only one of them is the installed app.
        let strongest = rivals.first { isInstalled($0.bundleURL?.path ?? "") } ?? rivals.first
        switch decide(own: own, other: strongest?.bundleURL?.path) {
        case .proceed:
            return
        case .replace:
            // A copy may refuse to quit, for example while it is cleaning up. Never run beside it: ask the user.
            let gone = settle(attempt: {
                others().forEach { _ = $0.terminate() }
                let gone = waitUntil(6) { others().isEmpty && lockTaken() }
                Log.write("single-instance replaced-other-copy=\(gone) count=\(rivals.count)")
                return gone
            }, askAgain: { others().isEmpty || askToRetry(others().first?.bundleURL?.path ?? "") })
            if !gone { exit(0) }
        case .yield:
            // Same rank and this copy has the lock: the other one is waiting too and will yield to it.
            if held, let strongest, isInstalled(own) == isInstalled(strongest.bundleURL?.path ?? ""),
               waitUntil(4, { others().isEmpty }) { return }
            Log.write("single-instance yielded=true")
            strongest?.activate()
            // A request to see the window goes to the running copy as an ordinary reopen, which shows Settings.
            if CommandLine.arguments.contains("--show-main"), let url = strongest?.bundleURL {
                var answered = false
                NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in DispatchQueue.main.async { answered = true } }
                _ = waitUntil(3) { answered }
            }
            exit(0)
        }
    }
}
