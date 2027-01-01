import AppKit
import AVFoundation
import AVKit
import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers
import VideoToolbox

/// Dock and menu bar changes can resize the visible work area without
/// moving the captured pixels. Only compare the display and its full geometry.
struct MovieDisplayGeometry: Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let scale: CGFloat
    let rotation: Double

    @MainActor static func current(_ id: CGDirectDisplayID) -> Self? {
        guard let screen = NSScreen.screens.first(where: { ScreenshotCapture.displayID(of: $0) == id }) else { return nil }
        return Self(id: id, frame: screen.frame, scale: screen.backingScaleFactor, rotation: CGDisplayRotation(id))
    }
}

struct MovieClock {
    private var first: CMTime?
    private var pausedAt: CMTime?
    private var removed = CMTime.zero
    private(set) var last: CMTime?
    mutating func pause(_ time: CMTime) { if pausedAt == nil { pausedAt = time } }
    mutating func resume(_ time: CMTime) {
        guard let start = pausedAt else { return }
        if first != nil { removed = removed + CMTimeMaximum(.zero, time - start) }
        pausedAt = nil
    }
    mutating func next(_ time: CMTime, voice: Bool) -> CMTime? {
        guard pausedAt == nil, time.isNumeric else { return nil }
        if first == nil { first = time }
        guard let first else { return nil }
        let point = time - first - removed
        if let last, point <= last || (voice && point - last < CMTime(value: 1, timescale: 6)) { return nil }
        last = point
        return point
    }
    func end(_ time: CMTime) -> CMTime? {
        guard let first, let last else { return nil }
        return CMTimeMaximum(last + CMTime(value: 1, timescale: 24), (pausedAt ?? time) - first - removed)
    }
}

/// Only the serial sample queue touches the writer after setup. A late encoder
/// drops frames at the input instead of retaining another screen-sized buffer.
final class MovieSink: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "local.cadenza.movie", qos: .utility)
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var clock = MovieClock()
    private var finished = false
    private var voice = false
    var failed: (@Sendable () -> Void)?
    static func dimensions(_ area: CGRect, scale: CGFloat) -> (Int, Int) {
        let ratio = min(scale, 1920 / max(1, max(area.width, area.height)))
        return (Int(area.width * ratio / 2) * 2, Int(area.height * ratio / 2) * 2)
    }
    init(url: URL, width: Int, height: Int) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoEncoderSpecificationKey: [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: min(6_000_000, max(500_000, width * height * 3)),
                                              AVVideoAllowFrameReorderingKey: false]
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        super.init()
        guard writer.canAdd(input) else { throw ShotFailure.invalid }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ShotFailure.invalid }
        writer.startSession(atSourceTime: .zero)
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { queue.async { self.failOnce() } }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let info = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let status = info.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let buffer = sampleBuffer.imageBuffer else { return }
        append(buffer, time: sampleBuffer.presentationTimeStamp)
    }
    func append(_ frame: CVPixelBuffer, time: CMTime) {
        guard !finished else { return }
        if writer.status == .failed { failOnce(); return }
        guard input.isReadyForMoreMediaData, let pts = clock.next(time, voice: voice) else { return }
        if !adaptor.append(frame, withPresentationTime: pts) { failOnce() }
    }
    private func failOnce() {
        failed?()
        failed = nil
    }
    func prioritizeVoice(_ on: Bool) { queue.async { self.voice = on } }
    func pause(_ paused: Bool) {
        let time = CMClockGetTime(CMClockGetHostTimeClock())
        queue.async {
            if paused { self.clock.pause(time) } else { self.clock.resume(time) }
        }
    }
    func finish(at time: CMTime) async -> Bool {
        await withCheckedContinuation { reply in
            queue.async { [self] in
                guard !finished else { reply.resume(returning: false); return }
                finished = true
                guard writer.status == .writing, let end = clock.end(time) else {
                    if writer.status == .writing { writer.cancelWriting() }
                    reply.resume(returning: false)
                    return
                }
                writer.endSession(atSourceTime: end)
                input.markAsFinished()
                writer.finishWriting { [self] in reply.resume(returning: writer.status == .completed) }
            }
        }
    }
}

@MainActor final class CaptureMovie: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = CaptureMovie()
    enum Phase { case idle, starting, running, paused, ending, preview }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var seconds = 0
    private(set) var player: AVPlayer?
    @Published var warning = false
    private var window: NSPanel?
    private var stream: SCStream?
    private var sink: MovieSink?
    private var file: URL?
    private var timer: Timer?
    private var started = Date()
    private var elapsed: TimeInterval = 0
    private var voice = false
    private var token = UUID()
    private var observers: [NSObjectProtocol] = []

    func start(id: CGDirectDisplayID, area: CGRect, screenSize: CGSize) {
        guard phase == .idle else { window?.makeKeyAndOrderFront(nil); return }
        phase = .starting
        warning = false
        seconds = 0
        elapsed = 0
        let ticket = UUID()
        token = ticket
        show(preview: false)
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard token == ticket, phase == .starting else { return }
                guard let display = content.displays.first(where: { $0.displayID == id }),
                      let app = content.applications.first(where: { $0.processID == ProcessInfo.processInfo.processIdentifier }),
                      let geometry = MovieDisplayGeometry.current(id),
                      geometry.frame.size == screenSize, CGRect(origin: .zero, size: screenSize).contains(area) else { throw ShotFailure.invalid }
                let filter = SCContentFilter(display: display, excludingApplications: [app], exceptingWindows: [])
                let config = SCStreamConfiguration()
                config.sourceRect = area
                (config.width, config.height) = MovieSink.dimensions(area, scale: CGFloat(filter.pointPixelScale))
                guard min(config.width, config.height) >= 32 else { throw ShotFailure.invalid }
                config.minimumFrameInterval = CMTime(value: 1, timescale: 24)
                config.queueDepth = 3
                config.showsCursor = true
                config.capturesAudio = false
                config.pixelFormat = kCVPixelFormatType_32BGRA
                let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RegionCapture-" + UUID().uuidString)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                let url = directory.appendingPathComponent("Capture.mp4")
                file = url
                guard Self.hasSpace(url) else { throw ShotFailure.invalid }
                let output = try MovieSink(url: url, width: config.width, height: config.height)
                output.failed = { Task { @MainActor in
                    if CaptureMovie.shared.token == ticket { CaptureMovie.shared.stop(interrupted: true) }
                } }
                sink = output
                let session = SCStream(filter: filter, configuration: config, delegate: output)
                try session.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
                stream = session
                guard !CapturePriority.busy() else { throw ShotFailure.invalid }
                try await session.startCapture()
                guard token == ticket, phase == .starting else { try? await session.stopCapture(); return }
                phase = .running
                started = Date()
                voice = false
                watch(geometry, ticket: ticket)
                if MovieDisplayGeometry.current(id) != geometry { stop(interrupted: true) }
            } catch {
                if token == ticket { stop(interrupted: true) }
            }
        }
    }

    private static func hasSpace(_ file: URL) -> Bool {
        let free = try? file.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        return (free ?? 0) > 200 * 1024 * 1024
    }
    private func watch(_ geometry: MovieDisplayGeometry, ticket: UUID) {
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append(center.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop(interrupted: true) }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.token == ticket,
                      MovieDisplayGeometry.current(geometry.id) != geometry else { return }
                self.stop(interrupted: true)
            }
        })
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }
    private func tick() {
        let busy = CapturePriority.busy()
        if busy != voice { voice = busy; sink?.prioritizeVoice(busy) }
        if phase == .running {
            let duration = Int(elapsed + max(0, Date().timeIntervalSince(started)))
            if duration != seconds {
                seconds = duration
                if seconds % 5 == 0, let file, !Self.hasSpace(file) { stop(interrupted: true) }
            }
        }
    }
    func toggle() {
        if phase == .running {
            sink?.pause(true)
            elapsed += max(0, Date().timeIntervalSince(started))
            phase = .paused
        } else if phase == .paused {
            sink?.pause(false)
            started = Date()
            phase = .running
        }
    }
    func stop(interrupted: Bool = false) {
        guard [.running, .paused, .starting].contains(phase) else { return }
        let fileWasExpected = phase != .starting
        phase = .ending
        token = UUID()
        timer?.invalidate(); timer = nil
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        let end = CMClockGetTime(CMClockGetHostTimeClock())
        Task {
            try? await stream?.stopCapture()
            let ok = await sink?.finish(at: end) == true
            stream = nil
            sink = nil
            if ok, let file {
                warning = interrupted
                player = AVPlayer(url: file)
                phase = .preview
                show(preview: true)
            } else {
                discard()
                if interrupted || fileWasExpected { ScreenshotOutputs.alert(title: L10n.tr("capture.record"), message: L10n.tr("capture.failed")) }
            }
        }
    }
    func save() {
        guard phase == .preview, let file else { return }
        player?.pause()
        let picker = NSSavePanel()
        picker.allowedContentTypes = [.mpeg4Movie]
        picker.nameFieldStringValue = "Capture-" + String(Int(Date().timeIntervalSince1970)) + ".mp4"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            let fm = FileManager.default
            let temp = url.deletingLastPathComponent().appendingPathComponent("." + UUID().uuidString + ".mp4")
            defer { try? fm.removeItem(at: temp) }
            try fm.copyItem(at: file, to: temp)
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: temp) }
            else { try fm.moveItem(at: temp, to: url) }
            CaptureShelf.shared.add(.movie(url))
            discard()
        } catch { warning = true }
    }
    func discard() {
        player?.pause()
        player = nil
        window?.orderOut(nil)
        window = nil
        if let file {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
        }
        file = nil
        phase = .idle
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if phase == .preview { discard() } else { stop() }
        return false
    }
    func bringForward() { window?.makeKeyAndOrderFront(nil) }
    private func show(preview: Bool) {
        window?.orderOut(nil)
        let size = preview ? NSSize(width: 660, height: 440) : NSSize(width: 360, height: 82)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.level = .floating
        panel.delegate = self
        let actions = NSHostingView(rootView: CaptureMovieControls(movie: self))
        if preview, let player {
            panel.contentView = MoviePreviewPane(player: player, actions: actions)
        } else {
            panel.contentView = actions
        }
        panel.center()
        if !preview, let screen = NSScreen.main { panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.minY + 30)) }
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }
}

/// Keep video outside the SwiftUI hosting tree. On some runtimes the
/// SwiftUI VideoPlayer bridge aborts while constructing its view metadata.
@MainActor final class MoviePreviewPane: NSView {
    let video = AVPlayerView()
    init(player: AVPlayer, actions: NSView) {
        super.init(frame: NSRect(x: 0, y: 0, width: 660, height: 440))
        video.controlsStyle = .inline
        video.showsFullScreenToggleButton = false
        video.player = player
        for part in [video, actions] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            video.topAnchor.constraint(equalTo: topAnchor),
            video.leadingAnchor.constraint(equalTo: leadingAnchor),
            video.trailingAnchor.constraint(equalTo: trailingAnchor),
            video.bottomAnchor.constraint(equalTo: actions.topAnchor),
            actions.leadingAnchor.constraint(equalTo: leadingAnchor),
            actions.trailingAnchor.constraint(equalTo: trailingAnchor),
            actions.bottomAnchor.constraint(equalTo: bottomAnchor),
            actions.heightAnchor.constraint(equalToConstant: 96)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private struct CaptureMovieControls: View {
    @ObservedObject var movie: CaptureMovie
    var body: some View {
        let skin = PlushTheme.shared.skin
        VStack(spacing: 10) {
            if movie.warning { Text(L10n.tr("capture.failed")).foregroundStyle(.secondary) }
            HStack(spacing: 14) {
                if movie.phase == .preview {
                    Button(L10n.tr("capture.discard")) { movie.discard() }
                    Button(L10n.tr("action.save")) { movie.save() }.buttonStyle(.borderedProminent)
                } else if movie.phase == .running || movie.phase == .paused {
                    Circle().fill(movie.phase == .paused ? Color.secondary : Color.red).frame(width: 11, height: 11)
                    Text(String(format: "%02d:%02d", movie.seconds / 60, movie.seconds % 60)).monospacedDigit().bold()
                    Image(systemName: "mic.slash.fill").accessibilityLabel(L10n.tr("capture.record"))
                    Button(L10n.tr(movie.phase == .paused ? "local.resume" : "local.pause")) { movie.toggle() }
                    Button(L10n.tr("compare.stop")) { movie.stop() }.buttonStyle(.borderedProminent)
                } else {
                    ProgressView().controlSize(.small)
                    if movie.phase == .starting { Button(L10n.tr("action.cancel")) { movie.stop() } }
                }
            }
        }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(skin.ground).tint(skin.accent)
    }
}
