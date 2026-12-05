import Foundation
import AVFoundation
import Speech
import ApplicationServices
import CoreGraphics
import IOKit.hid

/// Every question the app asks macOS about privacy permissions goes through here.
///
/// Why: macOS keeps one permission record per bundle identifier, tied to the code signature that was granted it. A copy of
/// the app with the same identifier but another signature (a staged build signed ad hoc, a release candidate, a test run)
/// that merely asks "am I allowed?" makes the system distrust the record, and the installed app silently loses its
/// Accessibility, Input Monitoring and Screen Recording grants. The symptom is dictated text that is "kept for you" in the
/// Try card instead of landing in the text field.
///
/// So every mode that is not the real app (self-tests, previews, benchmarks, resource checks) answers "not granted" here
/// without asking the system.
enum TCC {
    /// Command-line modes that must never touch the permission database.
    static let isolatedPrefixes = ["--selftest", "--preview", "--check-", "--bench", "--accuracy-benchmark", "--local-accuracy-probe", "--inspect"]

    static func isolates(arguments: [String]) -> Bool { arguments.contains { argument in isolatedPrefixes.contains { argument.hasPrefix($0) } } }
    static let isolated: Bool = isolates(arguments: CommandLine.arguments)

    // MARK: Accessibility

    /// What the system says right now.
    static func axTrusted() -> Bool { isolated ? false : AXIsProcessTrusted() }

    /// Asks macOS to list the app under Accessibility (switched off) and to show its own notice. Returns whether it is trusted.
    @discardableResult static func axRequest() -> Bool {
        isolated ? false : AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// Trusted according to the system *and* answering. After a grant is reset behind a running app's back,
    /// `AXIsProcessTrusted()` can keep saying yes while every accessibility call fails with "API disabled" (-25211).
    static func axWorking(trusted: () -> Bool = TCC.axTrusted, probe: () -> AXError = TCC.systemProbe) -> Bool {
        guard trusted() else { return false }
        return probe() != .apiDisabled
    }

    static func systemProbe() -> AXError {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(system, kAXFocusedApplicationAttribute as CFString, &value)
    }

    private static let cacheLock = NSLock()
    private static var cached: (at: TimeInterval, value: Bool)?
    static func forgetAXAnswer() { cacheLock.lock(); cached = nil; cacheLock.unlock() }
    /// `axWorking()`, remembered for a second: the settings page asks twice a second and the answer costs a round trip.
    static func axWorkingCached(now: TimeInterval = ProcessInfo.processInfo.systemUptime, compute: () -> Bool = { axWorking() }) -> Bool {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cached, now - cached.at < 1 { return cached.value }
        let value = compute()
        cached = (now, value)
        return value
    }

    // MARK: Input Monitoring and Screen Recording

    static func listenAllowed() -> Bool { isolated ? false : CGPreflightListenEventAccess() }
    /// The first request lists the app under Input Monitoring and shows macOS's own notice; later ones only answer.
    @discardableResult static func listenRequest() -> Bool { isolated ? false : CGRequestListenEventAccess() }
    /// The same permission as asked by the HID layer, for the voice remote.
    static func hidListenAllowed() -> Bool { isolated ? false : IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }
    @discardableResult static func hidListenRequest() -> Bool { isolated ? false : IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }
    static func screenGranted() -> Bool { isolated ? false : CGPreflightScreenCaptureAccess() }
    @discardableResult static func screenRequest() -> Bool { isolated ? false : CGRequestScreenCaptureAccess() }

    // MARK: A second answer from a new process

    /// macOS keeps its Input Monitoring and Screen Recording answers for the life of a process. A short-lived copy of this
    /// executable, started only to ask, sees a grant that was made after the app started.
    enum Question: String { case listen, screen }
    static let statusFlag = "--permission-status="
    private static let allowedExit: Int32 = 10, deniedExit: Int32 = 11

    /// main.swift asks this before anything else: non-nil means this process was started only to answer, with this exit code.
    static func statusExitCode(arguments: [String], listen: () -> Bool = TCC.listenAllowed, screen: () -> Bool = TCC.screenGranted) -> Int32? {
        guard let flag = arguments.first(where: { $0.hasPrefix(statusFlag) }), let question = Question(rawValue: String(flag.dropFirst(statusFlag.count))) else { return nil }
        return (question == .listen ? listen() : screen()) ? allowedExit : deniedExit
    }

    /// What an ended status process says; nil when it ended any other way, which says nothing about the permission.
    static func statusAnswer(exited: Bool, status: Int32) -> Bool? {
        guard exited, status == allowedExit || status == deniedExit else { return nil }
        return status == allowedExit
    }

    static func askInNewProcess(_ question: Question, _ done: @escaping (Bool?) -> Void) {
        guard !isolated, let executable = Bundle.main.executableURL else { done(nil); return }
        let task = Process()
        task.executableURL = executable
        task.arguments = [statusFlag + question.rawValue]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.terminationHandler = { finished in
            let answer = statusAnswer(exited: finished.terminationReason == .exit, status: finished.terminationStatus)
            DispatchQueue.main.async { done(answer) }
        }
        do { try task.run() } catch { done(nil); return }
        // A copy that hangs must not stay around.
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if task.isRunning { task.terminate() } }
    }

    // MARK: Microphone and speech

    static func micStatus() -> AVAuthorizationStatus { isolated ? .notDetermined : AVCaptureDevice.authorizationStatus(for: .audio) }
    static func requestMic(_ done: @escaping (Bool) -> Void) {
        if isolated { done(false) } else { AVCaptureDevice.requestAccess(for: .audio, completionHandler: done) }
    }
    static func speechStatus() -> SFSpeechRecognizerAuthorizationStatus { isolated ? .notDetermined : SFSpeechRecognizer.authorizationStatus() }
    static func requestSpeech(_ done: @escaping (SFSpeechRecognizerAuthorizationStatus) -> Void) {
        if isolated { done(.notDetermined) } else { SFSpeechRecognizer.requestAuthorization(done) }
    }
}
