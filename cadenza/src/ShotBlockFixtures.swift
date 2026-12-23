import AppKit
import Translation

extension ScreenshotFixtures {
    /// A drawn page: text wrapped by AppKit inside each rectangle (top-left coordinates), read back with Vision.
    private static func page(_ w: Int, _ h: Int, dark: Bool = false, _ parts: [(String, CGRect, CGFloat)]) -> CGImage {
        let ctx = bitmapContext(w, h)
        ctx.setFillColor(CGColor(gray: dark ? 0.13 : 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        let style = NSMutableParagraphStyle(); style.lineHeightMultiple = 1.25
        for (text, rect, size) in parts {
            (text as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes:
                [.font: NSFont.systemFont(ofSize: size), .foregroundColor: dark ? NSColor.white : .black, .paragraphStyle: style])
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    static func paragraphs(_ c: (String, Bool) -> Void) {
        let env = ProcessInfo.processInfo.environment
        if let page = env["CADENZA_TEST_PAGE"], let folder = env["CADENZA_TEST_OUTPUT"] { c("Translate the given page", translatePage(page, to: folder)) }
        c("A wrapped Latin line is joined with a space", ShotBlock.join("closing this", "window") == "closing this window")
        c("Chinese lines join without a space", ShotBlock.join("请先保存您的", "修改") == "请先保存您的修改")
        c("A line-break hyphen is removed", ShotBlock.join("in-place trans-", "lation") == "in-place translation")
        c("A real hyphen before a capital stays", ShotBlock.join("Franco-", "German") == "Franco-German")
        c("The hyphen of a compound stays", ShotBlock.join("this package is self-", "contained and small") == "this package is self-contained and small"
            && ShotBlock.join("a state-of-the-", "art camera") == "a state-of-the-art camera" && ShotBlock.join("Мы думаем, что это сделал кто-", "то другой") == "Мы думаем, что это сделал кто-то другой")
        c("A hyphen between two words stays although the closed form is also a word", ShotBlock.join("this is a plan for the long-", "term storage") == "this is a plan for the long-term storage"
            && ShotBlock.join("the text appears in real-", "time on the screen") == "the text appears in real-time on the screen")
        c("Words split by a line break are whole again", ShotBlock.join("please read the infor-", "mation below") == "please read the information below"
            && ShotBlock.join("this is a page about text recog-", "nition on the Mac") == "this is a page about text recognition on the Mac")
        c("A dash after a space is not a hyphen", ShotBlock.join("one thing -", "another") == "one thing - another")

        // The same paragraph with the box heights of different macOS versions: tight, uneven and padded.
        let size = CGSize(width: 1000, height: 600)
        func line(_ text: String, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, x: CGFloat = 40) -> OCRLine {
            OCRLine(text: text, box: CGRect(x: x / size.width, y: 1 - (y + height / 2) / size.height, width: width / size.width, height: height / size.height))
        }
        for (name, heights) in [("tight", [19, 20, 19]), ("uneven", [20, 34, 18]), ("padded", [42, 44, 42])] as [(String, [CGFloat])] {
            let lines = [line("Every recording stays on this computer unless", 60, 512, heights[0]),
                         line("you decide to turn on the online review for longer", 96, 542, heights[1]), line("sentences", 133, 117, heights[2])]
            c("Wrapped lines are joined with \(name) boxes", ShotBlock.group(lines, in: size).count == 1)
            let menu = [line("New Private Window", 60, 230, heights[0]), line("Close All Windows", 96, 210, heights[1]), line("Save As", 133, 88, heights[2])]
            c("Menu items stay separate with \(name) boxes", ShotBlock.group(menu, in: size).count == 3)
        }

        // The boxes macOS 26 returned for the two columns below: the lines of one paragraph are 28, 46 and 35 pixels apart.
        let uneven: [(String, CGRect)] = [
            ("The meeting has been moved to Thursday", CGRect(x: 38, y: 54, width: 471, height: 29)),
            ("Every recording stays on this computer unless", CGRect(x: 680, y: 49, width: 511, height: 31)),
            ("because several members of the design team", CGRect(x: 32, y: 80, width: 516, height: 34)),
            ("you decide to turn on the online review for longer", CGRect(x: 677, y: 90, width: 543, height: 27)),
            ("are travelling, so please update your calendar", CGRect(x: 27, y: 124, width: 521, height: 39)),
            ("sentences", CGRect(x: 677, y: 129, width: 120, height: 24)),
            ("and tell the other groups", CGRect(x: 38, y: 165, width: 275, height: 27))]
        let area = CGSize(width: 1300, height: 620)
        // The same page on macOS 15: the translation needs three lines there.
        let sequoia: [(String, CGRect)] = [
            ("The meeting has been moved to Thursday", CGRect(x: 38.8, y: 54, width: 470.4, height: 26.1)),
            ("because several members of the design team", CGRect(x: 41.4, y: 90, width: 501.4, height: 24)),
            ("are travelling, so please update your calendar", CGRect(x: 38.8, y: 129, width: 504, height: 29)),
            ("and tell the other groups", CGRect(x: 38.8, y: 167.9, width: 274, height: 23.3)),
            ("Every recording stays on this computer unless", CGRect(x: 671.7, y: 48.5, width: 525.4, height: 37.7)),
            ("you decide to turn on the online review for longer", CGRect(x: 671.7, y: 80.9, width: 552.5, height: 38.1)),
            ("sentences", CGRect(x: 677.1, y: 128.9, width: 119, height: 23.8))]
        func measured(_ boxes: [(String, CGRect)]) -> [ShotBlock] {
            ShotBlock.group(boxes.map { text, r in
                OCRLine(text: text, box: CGRect(x: r.minX / area.width, y: 1 - r.maxY / area.height, width: r.width / area.width, height: r.height / area.height))
            }, in: area)
        }
        let unevenBlocks = measured(uneven), sequoiaBlocks = measured(sequoia)
        c("Unevenly placed boxes of macOS 26 still make two paragraphs", unevenBlocks.map(\.lines.count) == [4, 3])
        c("Boxes of macOS 15 make two paragraphs", sequoiaBlocks.map(\.lines.count) == [4, 3])
        // A blank line separates paragraphs even without a full stop.
        let apart = [line("this first paragraph is wide and has no final stop", 54, 560, 28), line("and it also continues with another full line here", 91, 555, 28),
                     line("the second paragraph begins after a visible space", 159, 560, 28), line("and it also continues with another full line here", 196, 555, 28)]
        c("A blank line separates paragraphs", ShotBlock.group(apart, in: size).map(\.lines.count) == [2, 2])

        let tight = zip(apart.map(\.text), [60, 80, 120, 140] as [CGFloat]).map { text, y in line(text, y, 24 * ShotBlock.units(text), 16) }
        c("An empty line separates tightly set paragraphs", ShotBlock.group(tight, in: CGSize(width: 1000, height: 600)).map(\.lines.count) == [2, 2])

        // Translating a selection: text beside the last line that is not selected must not be covered.
        let picked = [line("Every recording stays on this computer unless you", 50, 400, 20), line("decide otherwise", 78, 130, 20)]
        let label = line("Not selected", 78, 160, 20, x: 260)
        c("Selected lines are joined when nothing is in the way", ShotBlock.group(picked, in: size, protected: picked.map(\.box)).count == 1)
        c("Selected lines stay apart around text that is not selected", ShotBlock.group(picked, in: size, protected: (picked + [label]).map(\.box)).count == 2)

        // A code counts to its edge: at y 78 to 118 it reaches into the second line.
        let code = line("", 98, 160, 40, x: 260).box
        c("Selected lines stay apart around a code", ShotBlock.group(picked, in: size, protected: picked.map(\.box), codes: [code]).count == 2)

        func read(_ image: CGImage) -> [OCRLine] {
            (try? waitFor(40) { try await VisionOCREngine().recognize(image) }?.get())?.lines ?? []
        }
        func blocks(_ image: CGImage) -> [ShotBlock] { ShotBlock.group(read(image), in: CGSize(width: image.width, height: image.height)) }
        func has(_ list: [ShotBlock], _ text: String) -> Bool {
            let plain = { (s: String) in s.filter { $0.isLetter || $0.isNumber }.lowercased() }
            return list.contains { plain($0.text) == plain(text) }
        }
        let long = "The meeting has been moved to Thursday because several members of the design team are travelling, so please update your calendar and tell the other groups"
        let second = "Every recording stays on this computer unless you decide to turn on the online review for longer sentences"
        let article = page(1300, 620, [(long, CGRect(x: 40, y: 40, width: 540, height: 300), 26), (second, CGRect(x: 680, y: 40, width: 540, height: 300), 26)])
        let found = blocks(article)
        // Vision differs between systems: name what it read when the check fails.
        let seen = found.count == 2 && has(found, long) && has(found, second) ? "" : read(article).map { l in "\(ShotOverlay.frame(l.box, in: CGSize(width: 1300, height: 620)).integral) \(l.text)" }.joined(separator: " | ")
        c("Two columns become two whole sentences" + (seen.isEmpty ? "" : ": " + seen), found.count == 2 && has(found, long) && has(found, second))

        let items = ["New Window", "New Private Window", "Open Location", "Close All Windows", "Save As", "Share", "Export as PDF"]
        let menu = page(520, 420, items.enumerated().map { ($0.element, CGRect(x: 40, y: 20 + $0.offset * 48, width: 440, height: 44), 26) })
        let menuBlocks = blocks(menu)
        c("Menu items are never merged", menuBlocks.count == items.count && menuBlocks.allSatisfy { $0.lines.count == 1 })

        let chinese = "这个版本把截图里折成好几行的句子先合并起来再翻译这样译文读起来就是一句完整的话而不是几段互相没有关系的碎片"
        let zh = blocks(page(760, 360, [(chinese, CGRect(x: 40, y: 40, width: 660, height: 280), 28)]))
        c("A wrapped Chinese sentence stays whole", zh.count == 1 && (zh.first?.lines.count ?? 0) > 1)
        let rows = ["今天下午三点开会", "明天上午交报告", "周五检查服务器"]
        c("Short Chinese rows stay separate", blocks(page(520, 260, rows.enumerated().map { ($0.element, CGRect(x: 40, y: 20 + $0.offset * 60, width: 440, height: 50), 28) })).count == 3)

        let steps = ["1. Download the archive from the release page and unpack it into the folder that you use for tools",
                     "2. Open the settings window and choose the model that you would like to use for dictation"]
        let list = blocks(page(700, 420, [(steps[0], CGRect(x: 40, y: 30, width: 600, height: 150), 26), (steps[1], CGRect(x: 40, y: 165, width: 600, height: 150), 26)]))
        c("Numbered steps stay separate", list.count == 2)

        c("Lines without positions are left alone", ShotBlock.group([OCRLine(text: "A", box: .zero), OCRLine(text: "B", box: .zero)], in: CGSize(width: 10, height: 10)).count == 2)

        // A paragraph uses the space of all its lines, keeps a readable size and leaves nothing of the original.
        let target = ["会议改到了周四，因为设计团队有几位成员正在出差，请更新你的日历，并转告其他小组", "除非你决定为较长的句子开启在线复核，否则所有录音都只保存在这台电脑上"]
        for (name, blocks) in [("this system", found), ("macOS 26 boxes", unevenBlocks), ("macOS 15 boxes", sequoiaBlocks)] {
            if blocks.count == 2, let out = try? ShotOverlay.render(article, blocks: blocks, translated: target, target: "zh-Hans", font: "") {
                let result = read(out.image), again = result.map(\.text).joined()
                c("The paragraph translation is drawn completely and readably (\(name))", again.contains("会议改到了周四") && again.contains("其他小组") && again.contains("这台电脑上"))
                c("No original words remain (\(name))", !again.lowercased().contains("calendar") && !again.lowercased().contains("recording"))
                // The translation may need a third line down there; everything around it must be blank.
                let drawn = result.filter { $0.text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }.map { ShotOverlay.frame($0.box, in: area).insetBy(dx: -8, dy: -8) }
                let spots = PixelSampler(out.image).map { p in
                    (136..<250).reduce(0) { n, y in n + (30..<1260).filter { x in
                        (p.color(x: x, y: y)?.r ?? 255) < 235 && !drawn.contains { $0.contains(CGPoint(x: x, y: y)) }
                    }.count }
                } ?? .max
                c("No smears of the original letters below the translation (\(name))", spots == 0)
                if let folder = ProcessInfo.processInfo.environment["CADENZA_TEST_OUTPUT"] {
                    for (file, image) in [("source", article), ("overlay", out.image)] {
                        if let png = ScreenshotRenderer.pngData(image) { try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("paragraph-\(file)-\(name).png")) }
                    }
                }
            } else { c("Render paragraphs (\(name))", false) }
        }
    }

    /// Translates a given picture with the installed Apple languages: once line by line, once by paragraph.
    static func translatePage(_ path: String, to folder: String) -> Bool {
        guard #available(macOS 26, *), let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        let done = try? waitFor(80) {
            let lines = try await VisionOCREngine().recognize(image).lines
            let size = CGSize(width: image.width, height: image.height)
            for (name, blocks) in [("lines", lines.map { ShotBlock(lines: [$0]) }), ("paragraphs", ShotBlock.group(lines, in: size))] {
                let session = TranslationSession(installedSource: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "zh-Hans"))
                let text = try await ShotDevice.translate(blocks.map(\.text), using: session)
                let out = try ShotOverlay.render(image, blocks: blocks, translated: text, target: "zh-Hans", font: "")
                try ScreenshotRenderer.pngData(out.image)?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("page-\(name).png"))
            }
            return true
        }?.get()
        return done == true
    }

    static func codes(_ c: (String, Bool) -> Void) {
        let ctx = bitmapContext(200, 120)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        for x in stride(from: 20, to: 180, by: 6) { ctx.fill(CGRect(x: x, y: 64, width: 3, height: 6)) } // rows 50..<56 from the top
        guard let pixels = PixelSampler(ctx.makeImage()!) else { c("Sample code picture", false); return }
        let text = CGRect(x: 20, y: 20, width: 160, height: 30), code = CGRect(x: 20, y: 50, width: 160, height: 6)
        // Clean rows follow the code within reach, so only the protection stops the clearing.
        c("Clearing without protection would cross the code", ShotOverlay.cleared(text, pixels: pixels).maxY >= code.maxY)
        c("Clearing text next to a code never touches the code", ShotOverlay.cleared(text, keeping: [code], pixels: pixels).maxY <= code.minY)
    }

    /// A paragraph with wide line spacing is drawn a little below its box. A code there keeps every pixel.
    static func codeBesideParagraph(_ c: (String, Bool) -> Void) {
        // Powers of two keep the normalized boxes exact, so rounding does not change the layout.
        let size = CGSize(width: 1024, height: 256), code = CGRect(x: 40, y: 170, width: 520, height: 60)
        func box(_ r: CGRect) -> CGRect { CGRect(x: r.minX / size.width, y: 1 - r.maxY / size.height, width: r.width / size.width, height: r.height / size.height) }
        let lines = [OCRLine(text: "Every recording stays on this computer unless", box: box(CGRect(x: 40, y: 100, width: 520, height: 24))),
                     OCRLine(text: "you decide to turn on the online review today", box: box(CGRect(x: 40, y: 144, width: 520, height: 24)))]
        let ctx = bitmapContext(Int(size.width), Int(size.height))
        ctx.setFillColor(CGColor(gray: 1, alpha: 1)); ctx.fill(CGRect(origin: .zero, size: size))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        for x in stride(from: code.minX, to: code.maxX, by: 6) { ctx.fill(CGRect(x: x, y: size.height - code.maxY, width: 3, height: code.height)) }
        let image = ctx.makeImage()!
        // Changed pixels inside and outside the code.
        func changes(_ codes: [CGRect]) -> (code: Int, page: Int)? {
            guard let out = try? ShotOverlay.render(image, blocks: [ShotBlock(lines: lines)], translated: ["除非你决定开启在线复核，否则所有录音都只保存在这台电脑上，绝不上传"],
                                                    target: "zh-Hans", font: "", codes: codes),
                  let before = PixelSampler(image), let after = PixelSampler(out.image) else { return nil }
            var result = (code: 0, page: 0)
            for y in 0..<Int(size.height) { for x in 0..<Int(size.width) {
                guard let a = before.color(x: x, y: y), let b = after.color(x: x, y: y), abs(a.r - b.r) > 8 else { continue }
                if code.contains(CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5)) { result.code += 1 } else { result.page += 1 }
            } }
            return result
        }
        let without = changes([]), with = changes([box(code)])
        c("A translated paragraph would reach a code below it: \(without.map { "\($0)" } ?? "none")", (without?.code ?? 0) > 0)
        c("A code below a translated paragraph is untouched: \(with.map { "\($0)" } ?? "none")", with?.code == 0 && (with?.page ?? 0) > 200)
    }

    static func singleInstance(_ c: (String, Bool) -> Void) {
        let app = "/Applications/随言.app", old = "/Volumes/Disk/Backups/Build-52.noindex"
        c("Nothing else running: start", SingleInstance.decide(own: app, other: nil) == .proceed)
        c("The installed app replaces a stray copy", SingleInstance.decide(own: app, other: old) == .replace)
        c("A stray copy gives way to the installed app", SingleInstance.decide(own: old, other: app) == .yield)
        c("A second launch of the same app gives way", SingleInstance.decide(own: app, other: app) == .yield && SingleInstance.decide(own: old, other: old) == .yield)
        c("Self-tests and probes are never affected", !SingleInstance.applies(["Cadenza", "--selftest-screenshot"]) && SingleInstance.applies(["Cadenza"]) && SingleInstance.applies(["Cadenza", "--show-main"]))
        var attempts = 0, questions = 0
        c("A copy that refuses to quit is asked again", SingleInstance.settle(attempt: { attempts += 1; return attempts == 3 }, askAgain: { questions += 1; return true }) && questions == 2)
        c("Giving up never leaves two copies running", !SingleInstance.settle(attempt: { false }, askAgain: { false }))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lock-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let first = SingleInstance.lock(file), other = SingleInstance.lock(file)
        c("Only one holder of the lock", first?.held == true && other?.held == false)
        if let first { close(first.descriptor) }
        let third = SingleInstance.lock(file)
        c("The lock is free again after the holder ends", third?.held == true)
        for fd in [other?.descriptor, third?.descriptor].compactMap({ $0 }) { close(fd) }
        c("Arguments of a process are readable", SingleInstance.arguments(of: getpid()) == CommandLine.arguments)
    }
}
