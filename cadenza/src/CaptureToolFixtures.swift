import AppKit
import AVFoundation

enum CaptureToolFixtures {
    @MainActor private static func voiceGate() async throws -> Bool {
        let saved = CapturePriority.busy
        defer { CapturePriority.busy = saved }
        var polls = 0
        CapturePriority.busy = { polls += 1; return polls == 1 }
        try await CapturePriority.yieldToVoice()
        return polls == 2
    }
    static func run(_ check: (String, Bool) -> Void) {
        func line(_ text: String, _ x: CGFloat, _ y: CGFloat) -> OCRLine {
            OCRLine(text: text, box: CGRect(x: x, y: y, width: 0.32, height: 0.04))
        }
        let a = [line("First paragraph", 0, 0.8), line("Second paragraph", 0, 0.7), line("Third paragraph", 0, 0.6)]
        let b = a.map { line("Right " + $0.text, 0.55, $0.box.minY) }
        let title = line("Title", 0, 0.94)
        check("Keep header before columns", OCRLayout.join(b + [title] + a).ordered == [title] + a + b)
        let table = a.map { line("A", 0, $0.box.minY) } + b.map { line("1", 0.55, $0.box.minY) }
        check("Tables keep aligned cells", OCRLayout.join(table).text == "A\t1\nA\t1\nA\t1")
        let code = [line("func f() {", 0, 0.8), line("return 123", 0.128, 0.7), line("}", 0, 0.6)]
        check("Code indentation", OCRLayout.join(code).text.contains("\n    return"))
        let slices = CaptureReading.slices(width: 800, height: 5400)
        check("Tall images have overlap and full coverage", slices.first?.minY == 0 && slices.last?.maxY == 5400 &&
              zip(slices, slices.dropFirst()).allSatisfy { $0.maxY - $1.minY == 192 })
        var items = [OCRLine]()
        CaptureReading.merge([line("repeat", 0, 0.04)], crop: slices[0], height: 5400, into: &items)
        CaptureReading.merge([line("repeat", 0, 0.92), line("repeat", 0, 0.4)], crop: slices[1], height: 5400, into: &items)
        check("Deduplicate only in overlap", items.count == 2 && items[0].box.minY > items[1].box.maxY)
        var cut = [OCRLine]()
        CaptureReading.merge([line("DEI TA", 0.07, 0.001)], crop: slices[0], height: 5400, into: &cut)
        CaptureReading.merge([line("DELTA", 0.07, 0.88)], crop: slices[1], height: 5400, into: &cut)
        check("Prefer intact glyphs near a tile seam", cut.map(\.text) == ["DELTA"])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func accepts(_ types: [NSPasteboard.PasteboardType], _ app: String = "app.test", _ secure: Bool = false) -> Bool {
            CaptureClipboard.permits(app: app, excluded: "private.app,other.app", secure: secure, types: types)
        }
        check("Ignore concealed test token", CaptureClipboard.copy("fixture", sensitive: true, to: board) &&
              board.types?.contains(CaptureClipboard.secret) == true && !accepts(board.types ?? []))
        check("Own text stays pasteable but is ignored", CaptureClipboard.copy("normal", to: board) &&
              board.string(forType: .string) == "normal" && !accepts(board.types ?? []))
        check("Only opted-in text eligible", accepts([.string]) && !accepts([.string], "private.app") &&
              !accepts([.string], "app.test", true) && !accepts([.string], "com.1password.app") &&
              !accepts([.string, .init("org.nspasteboard.TransientType")]) && !accepts([.fileURL]))
        check("Common secrets excluded", !CaptureClipboard.safeText("123456") && !CaptureClipboard.safeText("Bearer example") &&
              !CaptureClipboard.safeText("sk-abcdefgh123456") && CaptureClipboard.safeText("A synthetic note"))
        var history = CaptureShelfBuffer()
        let start = Date()
        for i in 1...43 { history.add(.text("item \(i)"), now: start) }
        history.add(.text("item 20"), now: start)
        check("Count cap and deduplication", history.entries.count == 40 && history.entries[0].content == .text("item 20"))
        history.expire(now: start.addingTimeInterval(3600))
        check("Expiration", history.entries.isEmpty)
        check("Byte cap", !history.add(.png(Data(count: CaptureShelfBuffer.limit + 1))))
        let yielded = ScreenshotFixtures.waitFor(4) { () async throws -> Bool in
            try await voiceGate()
        }
        check("Defer image work during dictation", (try? yielded?.get()) == true)
        MainActor.assumeIsolated {
            let shelf = CaptureShelf()
            let image = ScreenshotFixtures.textImage("Sample")
            var secondSave: Bool?
            shelf.keep(image) { _ in }
            shelf.keep(image) { secondSave = $0 }
            check("A second image request gets feedback while the first is pending", secondSave == false)
            shelf.clear()
        }
        MainActor.assumeIsolated {
            let player = AVPlayer()
            let actions = NSView()
            let preview = MoviePreviewPane(player: player, actions: actions)
            preview.layoutSubtreeIfNeeded()
            check("Native video preview attaches the player outside SwiftUI", preview.video.player === player &&
                  preview.video.superview === preview && preview.video.frame.height > 200 &&
                  !preview.video.frame.intersects(actions.frame))
            preview.video.player = nil
        }
        MainActor.assumeIsolated {
            if let screen = NSScreen.main, let id = ScreenshotCapture.displayID(of: screen) {
                let full = MovieDisplayGeometry(id: id, frame: screen.frame, scale: screen.backingScaleFactor, rotation: CGDisplayRotation(id))
                check("Recording uses the full screen, independent of the Dock", MovieDisplayGeometry.current(id) == full)
            }
        }
        let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let display = MovieDisplayGeometry(id: 1, frame: frame, scale: 1, rotation: 0)
        check("Recording detects display and coordinate changes",
              display != MovieDisplayGeometry(id: 2, frame: frame, scale: 1, rotation: 0) &&
              display != MovieDisplayGeometry(id: 1, frame: frame.offsetBy(dx: 1, dy: 0), scale: 1, rotation: 0) &&
              display != MovieDisplayGeometry(id: 1, frame: frame.insetBy(dx: 0, dy: 1), scale: 1, rotation: 0))
        check("Recording detects scale and rotation changes",
              display != MovieDisplayGeometry(id: 1, frame: frame, scale: 2, rotation: 0) &&
              display != MovieDisplayGeometry(id: 1, frame: frame, scale: 1, rotation: 180))
        var clock = MovieClock()
        func t(_ n: Int64) -> CMTime { CMTime(value: n, timescale: 24) }
        check("Recording starts at zero", clock.next(t(120), voice: false) == .zero)
        clock.pause(t(132))
        check("No frames during pause", clock.next(t(140), voice: false) == nil)
        clock.resume(t(192))
        check("Paused time excluded", clock.next(t(192), voice: false) == t(12))
        check("Defer frames for voice", clock.next(t(193), voice: true) == nil && clock.next(t(196), voice: true) == t(16))
        check("Static screen retains duration", clock.end(t(240)) == t(60))
        let size = MovieSink.dimensions(CGRect(x: 12, y: 40, width: 1600, height: 901), scale: 2)
        check("Even video dimensions within budget", size.0 == 1920 && size.1 % 2 == 0)
    }
}
