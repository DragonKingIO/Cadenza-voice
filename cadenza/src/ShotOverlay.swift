import AppKit
import NaturalLanguage
import SwiftUI
import Translation

/// Lines of one wrapped sentence or paragraph. Translating them together keeps the sentence whole.
struct ShotBlock: Equatable {
    var lines: [OCRLine]

    var text: String {
        lines.dropFirst().reduce(lines.first?.text.trimmingCharacters(in: .whitespaces) ?? "") { Self.join($0, $1.text) }
    }

    private static func wide(_ c: Character?) -> Bool {
        guard let v = c?.unicodeScalars.first?.value else { return false }
        return (0x2E80...0x9FFF).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFFEF).contains(v) || (0x20000...0x3FFFF).contains(v)
    }

    static func join(_ a: String, _ b: String) -> String {
        let b = b.trimmingCharacters(in: .whitespaces)
        if a.isEmpty || b.isEmpty { return a + b }
        if a.last == "-", a.dropLast().last?.isLetter == true, b.first?.isLetter == true {
            // "trans-" + "lation": the hyphen only marks the line break. "self-" + "contained" and "long-" + "term" keep it.
            let head = String(a.dropLast().reversed().prefix { $0.isLetter }.reversed()), tail = String(b.prefix { $0.isLetter })
            return b.first?.isLowercase == true && splitsWord(head, tail, in: a) ? a.dropLast() + b : a + b
        }
        return wide(a.last) || wide(b.first) ? a + b : a + " " + b
    }

    /// Whether a line break split one word: the system dictionary of the language of `context` knows the whole word but not
    /// both parts. When both parts are words, the hyphen may belong to a compound, so the answer is false.
    private static func splitsWord(_ head: String, _ tail: String, in context: String) -> Bool {
        let detector = NLLanguageRecognizer()
        detector.processString(context)
        guard let code = detector.dominantLanguage?.rawValue else { return false }
        let checker = NSSpellChecker.shared
        guard let language = [code, code + "_PT"].first(where: checker.availableLanguages.contains) else { return false }
        func known(_ word: String) -> Bool {
            checker.checkSpelling(of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
        }
        return known(head + tail) && !(known(head) && known(tail))
    }

    /// Groups lines that clearly continue each other. Menu items, table cells, list entries and
    /// headings stay separate: a wrong merge is worse than a line translated by itself.
    /// Both hold normalized boxes that must stay visible: `protected` text that is not being translated, `codes` QR codes and barcodes.
    static func group(_ lines: [OCRLine], in size: CGSize, protected: [CGRect] = [], codes: [CGRect] = []) -> [ShotBlock] {
        let frames = lines.map { ShotOverlay.frame($0.box, in: size) }
        guard frames.allSatisfy({ !$0.isNull && !$0.isEmpty }) else { return lines.map { ShotBlock(lines: [$0]) } }
        let kept = protected.filter { box in !lines.contains { $0.box == box } }.map { ShotOverlay.frame($0, in: size) }.filter { !$0.isNull && !$0.isEmpty }
        let codeFrames = codes.map { ShotOverlay.frame($0, in: size) }.filter { !$0.isNull && !$0.isEmpty }
        var blocks = [[Int]]()
        for i in lines.indices.sorted(by: { (frames[$0].minY, $0) < (frames[$1].minY, $1) }) {
            if let b = blocks.lastIndex(where: { continues($0, i, lines, frames) }) { blocks[b].append(i) } else { blocks.append([i]) }
        }
        blocks = blocks.flatMap { block -> [[Int]] in
            let area = block.map { frames[$0] }.reduce(CGRect.null) { $0.union($1) }
            let others = frames.indices.filter { !block.contains($0) }.map { frames[$0] } + kept
            // Text boxes are padded and touch their neighbours; codes count to their edge.
            let crossed = others.contains { $0.insetBy(dx: 0, dy: $0.height * 0.3).intersects(area) } || codeFrames.contains { $0.intersects(area) }
            return block.count > 1 && crossed ? block.map { [$0] } : [block]
        }
        return blocks.sorted { $0.min()! < $1.min()! }.map { ShotBlock(lines: $0.map { lines[$0] }) }
    }

    private static func isMark(_ c: Character) -> Bool { "•●◉○▪◆·-–—*".contains(c) }
    private static func startsItem(_ text: String) -> Bool {
        guard let c = text.first else { return true }
        return isMark(c) || text.range(of: #"^[(（]?([0-9]{1,3}|[A-Za-z]|[一二三四五六七八九十]{1,2})[.、)）]"#, options: .regularExpression) != nil
    }

    /// Approximate width of a text in ems.
    static func units(_ text: String) -> CGFloat {
        max(0.3, text.reduce(CGFloat(0)) { $0 + (wide($1) ? 1 : $1.isUppercase ? 0.68 : $1.isLetter || $1.isNumber ? 0.53 : 0.28) })
    }

    private static func continues(_ block: [Int], _ next: Int, _ lines: [OCRLine], _ frames: [CGRect]) -> Bool {
        let last = frames[block.last!], first = frames[block[0]], b = frames[next]
        let above = lines[block.last!].text.trimmingCharacters(in: .whitespaces)
        let text = lines[next].text.trimmingCharacters(in: .whitespaces)
        guard let end = above.last, let start = text.first, !startsItem(text), !".。!?！？:：;；…".contains(end) else { return false }
        // Vision's box heights depend on the letters ("sentences" is lower than "types") and on the macOS version.
        // The character width gives a steadier font size, and the middle of a box a steadier position.
        let em = last.width / units(above), step = b.midY - last.midY
        guard step > 0.8 * em, step < 2.4 * em, max(last.height, b.height) < 2.6 * min(last.height, b.height) else { return false }
        let ratio = em / (b.width / units(text))
        guard units(text) < 4 || (ratio > 0.74 && ratio < 1.35) else { return false }
        // Keep the line pitch of the paragraph. Single boxes sit up to a third of a line too high or too low on
        // macOS 26, so compare with the average pitch. An empty line doubles the step, also in tightly set text.
        if block.count > 1 {
            let pitch = (last.midY - first.midY) / CGFloat(block.count - 1)
            guard abs(step - pitch) < 0.9 * em, step < 1.8 * pitch else { return false }
        }
        // Same left edge; only the first line may be indented or carry a bullet.
        let shift = b.minX - last.minX
        let marked = lines[block[0]].text.trimmingCharacters(in: .whitespaces).first.map(isMark) ?? false
        guard abs(shift) < em || (block.count == 1 && shift < 0 && shift > -3 * em) || (block.count == 1 && marked && shift > 0 && shift < 3 * em)
        else { return false }
        // The line above must be full: the next word would not have fitted in the column.
        let cjk = wide(start), latinCapital = start.isUppercase || start.isNumber
        let word = cjk ? em : b.width * CGFloat(text.prefix { !$0.isWhitespace }.count + 1) / CGFloat(max(1, text.count))
        let column = max(block.map { frames[$0].maxX }.max()!, b.maxX)
        guard last.maxX + word + 0.75 * em >= column else { return false }
        // Short lines are usually separate labels. A capital letter after an unfinished line is a new label unless the line is long.
        return last.width >= (cjk ? 9.5 : latinCapital ? 18 : 7) * em && first.width > 0
    }
}

struct ShotOverlay {
    let image: CGImage
    let text: String
    let target: String
    var regions: [OCRLine] = []

    static func frame(_ box: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
               width: box.width * size.width, height: box.height * size.height)
            .intersection(CGRect(origin: .zero, size: size))
    }

    struct Layout {
        let rect: CGRect
        let font: NSFont
        let height: CGFloat
        var style: NSParagraphStyle? = nil
    }

    // Grow into empty space only. Source boxes include unselected text, and
    // already allocated space is reserved before laying out the next line.
    static func layout(_ text: String, in source: CGRect, obstacles: [CGRect], pixels: PixelSampler, family: String,
                       lineHeight: CGFloat? = nil, pitch: CGFloat = 0, codes: [CGRect] = []) -> Layout {
        let line = lineHeight ?? source.height
        let bounds = CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height)
        let descriptor = family.isEmpty ? nil : NSFontDescriptor(fontAttributes: [.family:family])
        let string = text as NSString
        func measure(_ rect: CGRect, _ points: CGFloat) -> Layout? {
            let face = descriptor.flatMap { NSFont(descriptor: $0, size: points) } ?? NSFont.systemFont(ofSize: points, weight: .medium)
            let size = string.boundingRect(with: CGSize(width: rect.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: face]).size
            guard size.width <= rect.width + 0.1, size.height <= rect.height + 0.1 else { return nil }
            return Layout(rect: rect, font: face, height: size.height)
        }
        let ideal = max(1, line * 0.8)
        // A paragraph keeps the original line spacing when the translation fits that way. The spacing reaches a little
        // above and below the box, which must not cover a code.
        if pitch > 0, !codes.contains(where: { $0.intersects(source.insetBy(dx: 0, dy: -max(0, pitch - line) / 2)) }) {
            let face = descriptor.flatMap { NSFont(descriptor: $0, size: ideal) } ?? NSFont.systemFont(ofSize: ideal, weight: .medium)
            let style = NSMutableParagraphStyle()
            style.minimumLineHeight = pitch; style.maximumLineHeight = pitch
            let size = string.boundingRect(with: CGSize(width: source.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: face, .paragraphStyle: style]).size
            if size.width <= source.width + 0.1, size.height <= source.height + max(0, pitch - line) + 0.1 {
                return Layout(rect: source, font: face, height: size.height, style: style)
            }
        }
        if let exact = measure(source, ideal) { return exact }
        func room(_ strip: CGRect) -> Bool {
            guard !strip.isEmpty, bounds.contains(strip),
                  !obstacles.contains(where: { !$0.intersection(strip).isEmpty }) else { return false }
            // An icon, rule or change of panel is also an obstacle, even if OCR
            // produced no box for it. Check for edges in the proposed strip.
            for y in stride(from: Int(strip.minY), to: Int(strip.maxY), by: 2) {
                for x in stride(from: Int(strip.minX), to: Int(strip.maxX), by: 2) {
                    guard let a = pixels.color(x: x, y: y) else { return false }
                    for b in [pixels.color(x: x + 1, y: y), pixels.color(x: x, y: y + 1),
                              pixels.color(x: x - 1, y: y), pixels.color(x: x, y: y - 1)].compactMap({ $0 }) {
                        if max(abs(a.r-b.r), abs(a.g-b.g), abs(a.b-b.b)) > 32 { return false }
                    }
                }
            }
            return true
        }
        let step = max(2, floor(line * 0.25))
        var wide = source
        for _ in 0..<16 {
            let strip = CGRect(x: wide.maxX, y: wide.minY, width: step, height: wide.height)
            guard room(strip) else { break }
            wide = wide.union(strip)
        }
        var candidates = [source, wide]
        for base in [source, wide] {
            var block = base
            for _ in 0..<3 {
                let below = CGRect(x: block.minX, y: block.maxY, width: block.width, height: line)
                let above = below.offsetBy(dx: 0, dy: -block.height - line)
                if room(below) { block = block.union(below) }
                else if room(above) { block = block.union(above) }
                else { break }
                candidates.append(block)
            }
        }
        // Prefer the original line and a modest width increase before moving
        // the baseline. Use natural word wrapping, including CJK line breaks.
        candidates.sort { ($0.height, $0.width) < ($1.height, $1.width) }
        var points = ideal
        while points >= 1 {
            for candidate in candidates {
                if let fit = measure(candidate, points) { return fit }
            }
            points *= 0.91
        }
        return Layout(rect: source, font: .systemFont(ofSize: 1), height: 1)
    }

    // Vision sometimes groups a leading icon with the label as a bullet.
    // Keep the actual graphic only when a column gap separates it from text.
    static func labelBox(_ r: CGRect, source: String, pixels: PixelSampler) -> CGRect {
        guard let first = source.trimmingCharacters(in: .whitespaces).first, "•●◉○▪◆".contains(first),
              r.height >= 8, r.width > r.height else { return r }
        var start: Int?, last: Int?
        for x in Int(r.minX)..<Int(min(r.maxX, r.minX + 3 * r.height)) {
            guard let top = pixels.color(x:x, y:max(0, Int(r.minY)-1)),
                  let bottom = pixels.color(x:x, y:min(pixels.height-1, Int(r.maxY))) else { continue }
            let active = (Int(r.minY)..<Int(r.maxY)).contains { y in
                guard let c = pixels.color(x:x,y:y) else { return false }
                return max(abs(2*c.r-top.r-bottom.r), abs(2*c.g-top.g-bottom.g), abs(2*c.b-top.b-bottom.b)) > 115
            }
            if !active { continue }
            if let a = start, let b = last, CGFloat(x-b) > max(3,r.height*0.13), CGFloat(b-a) >= r.height*0.08,
               CGFloat(b-a) < r.height, r.maxX-CGFloat(x) > r.height*0.35 {
                return CGRect(x: CGFloat(x-1), y: r.minY, width: r.maxX-CGFloat(x-1), height: r.height)
            }
            if start == nil { start = x }
            last = x
        }
        return r
    }

    /// Vision's box often cuts off the tops of tall letters and the tails of "g" and "y". The rows next to the box
    /// then hold ink, which would smear into the repaired background. Move each edge outward to the nearest clean row.
    static func cleared(_ rect: CGRect, keeping codes: [CGRect] = [], pixels: PixelSampler) -> CGRect {
        let left = max(1, Int(rect.minX)), right = min(pixels.width - 1, Int(rect.maxX))
        guard right - left > 4 else { return rect }
        func roughness(_ y: Int) -> Int {
            var sum = 0
            for x in left..<right {
                guard let a = pixels.color(x: x - 1, y: y), let b = pixels.color(x: x, y: y) else { return .max }
                sum += max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b))
            }
            return sum
        }
        // Returns how many rows to add; `row(n)` is the row outside the box after adding n.
        func grow(_ row: (Int) -> Int) -> Int {
            let limit = Int((rect.height * 0.4).rounded(.up))
            // Never grow into a QR code or barcode.
            let free = (0...limit).prefix { n in !codes.contains { $0.minX < rect.maxX && $0.maxX > rect.minX && $0.minY <= CGFloat(row(n)) && $0.maxY > CGFloat(row(n)) } }
            guard !free.isEmpty else { return 0 }
            let costs = free.map { row($0) }.map { $0 >= 0 && $0 < pixels.height ? roughness($0) : .max }
            guard let best = costs.min(), best != .max, costs[0] == .max || costs[0] > 2 * best + 16 else { return 0 }
            return costs.firstIndex { $0 <= best + max(8, best / 4) } ?? 0
        }
        let up = grow { Int(rect.minY) - 1 - $0 }, down = grow { Int(rect.maxY) + $0 }
        return CGRect(x: rect.minX, y: rect.minY - CGFloat(up), width: rect.width, height: rect.height + CGFloat(up + down))
    }

    // Reconstruct each column between the two edges. Unlike a single fill,
    // this preserves both directions of a gradient and follows local texture.
    private static func repair(_ rect: CGRect, others: [CGRect], pixels: PixelSampler, context: CGContext) {
        guard let data = context.data else { return }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        let top = Int(rect.minY), bottom = Int(rect.maxY)
        func edge(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let y = min(pixels.height - 1, max(0, y))
            let a = pixels.color(x: max(0, x-1), y: y)!
            let b = pixels.color(x: x, y: y)!
            let c = pixels.color(x: min(pixels.width-1, x+1), y: y)!
            func median(_ i: Int, _ j: Int, _ k: Int) -> Int { i+j+k-min(i,j,k)-max(i,j,k) }
            return (median(a.r,b.r,c.r), median(a.g,b.g,c.g), median(a.b,b.b,c.b))
        }
        let upper = top > 0 ? top-1 : min(bottom, pixels.height-1)
        let lower = bottom < pixels.height ? bottom : upper
        // Estimate the direction of repeated edges using the rows outside
        // the text. Flat panels need no search. Prefer zero shift on ties.
        var span = min(8, upper, pixels.height - 1 - lower)
        // Neighbouring lines of text are not background texture.
        for other in others where other != rect && other.minX < rect.maxX && other.maxX > rect.minX {
            if other.maxY <= rect.minY { span = min(span, top - Int(other.maxY) - 1) }
            else if other.minY >= rect.maxY { span = min(span, Int(other.minY) - bottom - 1) }
            else { span = 0 }
        }
        var slope: CGFloat = 0
        var textured = false
        if span >= 3, rect.width >= 16 {
            let strideX = max(1, Int(rect.width / 128))
            let range = stride(from: Int(rect.minX)+span, to: Int(rect.maxX)-span, by: strideX)
            func distance(_ a: (Int,Int,Int), _ b: (Int,Int,Int)) -> Int {
                max(abs(a.0-b.0), abs(a.1-b.1), abs(a.2-b.2))
            }
            func score(_ shift: Int) -> Int {
                var sum = 0
                for x in range {
                    sum += distance(edge(x,upper), edge(x-shift,upper-span))
                    sum += distance(edge(x,lower), edge(x+shift,lower+span))
                }
                return sum
            }
            let baseline = score(0)
            // The border of a button differs from its inside but is even along the line: that is not texture.
            let uneven = range.reduce(0) { $0 + distance(edge($1, upper), edge($1+1, upper)) + distance(edge($1, lower), edge($1+1, lower)) }
            let samples = max(1, Int(rect.width) / strideX)
            textured = baseline > 4 * samples && uneven > samples
            if textured {
                var best = baseline
                for shift in -span...span {
                    let cost = score(shift)
                    if cost < best && cost * 2 < baseline {
                        best = cost; slope = CGFloat(shift) / CGFloat(span)
                    }
                }
            }
        }
        let left = Int(rect.minX), right = Int(rect.maxX)-1
        let upperColors = (left...right).map { edge($0, upper) }
        let lowerColors = (left...right).map { edge($0, lower) }
        for x in Int(rect.minX)..<Int(rect.maxX) {
            for y in top..<bottom {
                let u = x - Int((CGFloat(y-top+1)*slope).rounded())
                let l = x + Int((CGFloat(bottom-y)*slope).rounded())
                let a = upperColors[min(right,max(left,u))-left]
                let b = lowerColors[min(right,max(left,l))-left]
                let offset = context.bytesPerRow * y + x * 4
                func blend(_ start: Int, _ end: Int) -> UInt8 {
                    UInt8((start * (bottom-y) + end * (y-top+1)) / (bottom-top+1))
                }
                let red = blend(a.0,b.0), green = blend(a.1,b.1), blue = blend(a.2,b.2)
                // Retain the original texture wherever there is no likely ink.
                let delta = max(abs(Int(bytes[offset])-Int(red)), abs(Int(bytes[offset+1])-Int(green)),
                                abs(Int(bytes[offset+2])-Int(blue)))
                if textured && delta < (slope == 0 ? 28 : 8) { continue }
                bytes[offset] = red; bytes[offset+1] = green; bytes[offset+2] = blue; bytes[offset+3] = 255
            }
        }
    }

    private static func ink(_ rect: CGRect, pixels: PixelSampler) -> (NSColor, NSColor?) {
        var levels = [Int]()
        for i in 0..<16 {
            let x = Int(rect.minX + rect.width * (CGFloat(i) + 0.5) / 16)
            for y in [Int(rect.minY)-1, Int(rect.maxY)] {
                if let p = pixels.color(x: x, y: min(pixels.height-1, max(0,y))) {
                    levels.append((p.r * 21 + p.g * 72 + p.b * 7) / 100)
                }
            }
        }
        levels.sort()
        let dark = levels[levels.count/2] < 138
        let variable = levels[levels.count-3] - levels[2] > 65
        return (dark ? .white : NSColor(white: 0.06, alpha: 1),
                variable ? NSColor(white: dark ? 0 : 1, alpha: 0.85) : nil)
    }

    // Leave the UI thread free while preparing large, multi-column captures.
    static func prepare(_ original: CGImage, blocks: [ShotBlock], translated: [String], target: String,
                        font: String, protected: [CGRect], codes: [CGRect]) async throws -> ShotOverlay {
        try await CapturePriority.yieldToVoice()
        return try render(original, blocks: blocks, translated: translated, target: target, font: font, protected: protected, codes: codes)
    }

    static func render(_ original: CGImage, lines: [OCRLine], translated: [String], target: String, font: String,
                       protected: [CGRect] = [], codes: [CGRect] = []) throws -> ShotOverlay {
        try render(original, blocks: lines.map { ShotBlock(lines: [$0]) }, translated: translated, target: target, font: font, protected: protected, codes: codes)
    }

    static func render(_ original: CGImage, blocks: [ShotBlock], translated: [String], target: String, font: String,
                       protected: [CGRect] = [], codes: [CGRect] = []) throws -> ShotOverlay {
        try Task.checkCancellation()
        let size = CGSize(width: original.width, height: original.height)
        guard !blocks.isEmpty, blocks.count == translated.count,
              let pixels = PixelSampler(original),
              let ctx = CGContext(data: nil, width: original.width, height: original.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ShotFailure.invalid }
        var rows = blocks.map { $0.lines.map { frame($0.box, in: size).integral } }
        var texts = translated.map { $0.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        guard rows.allSatisfy({ !$0.isEmpty }), rows.joined().allSatisfy({ !$0.isNull && !$0.isEmpty && CGRect(origin:.zero, size:size).contains($0) }),
              texts.allSatisfy({ !$0.isEmpty }) else { throw ShotFailure.noBoxes }
        let codeRects = codes.map { frame($0, in: size).integral }
        let kept = protected.map { frame($0, in: size).integral } + codeRects
        var occupied = rows.flatMap { $0 } + kept
        for i in rows.indices {
            let label = labelBox(rows[i][0], source: blocks[i].lines[0].text, pixels: pixels)
            if label != rows[i][0] {
                rows[i][0] = label
                if let first = texts[i].first, "•●◉○▪◆".contains(first), texts[i].count > 1 {
                    texts[i] = String(texts[i].dropFirst()).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        ctx.draw(original, in: CGRect(origin: .zero, size: size))
        ctx.flush()
        // `protected` may also list the boxes of the text being translated.
        let textBoxes = Array(rows.joined()), others = kept.filter { !textBoxes.contains($0) }
        let marks = rows.joined().map { cleared($0, keeping: others, pixels: pixels) }
        for rect in marks {
            try Task.checkCancellation()
            repair(rect, others: marks, pixels: pixels, context: ctx)
        }
        ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        // Box heights depend on the letters, so menu entries in one font would get different sizes.
        // Blocks with about the same character width share one height.
        let ems = blocks.indices.map { i in
            zip(rows[i], blocks[i].lines).map { $0.width / ShotBlock.units($1.text) }.sorted()[rows[i].count / 2]
        }
        let own = rows.map { $0.map(\.height).sorted()[$0.count / 2] }
        let shared = blocks.indices.map { i -> CGFloat in
            let alike = blocks.indices.filter { ems[$0] / ems[i] > 0.86 && ems[$0] / ems[i] < 1.16 && own[$0] < own[i] * 1.6 && own[i] < own[$0] * 1.6 }
                .map { own[$0] }.sorted()
            return alike[alike.count / 2]
        }
        var regions = [OCRLine]()
        for i in rows.indices {
            try Task.checkCancellation()
            var area = rows[i].dropFirst().reduce(rows[i][0]) { $0.union($1) }
            let count = rows[i].count, height = shared[i]
            if count == 1, area.height < height {
                let taller = CGRect(x: area.minX, y: (area.midY - height / 2).rounded(), width: area.width, height: height)
                if CGRect(origin: .zero, size: size).contains(taller),
                   !occupied.contains(where: { !$0.contains(area) && !$0.intersection(taller).isEmpty }) { area = taller }
            }
            let pitch = count > 1 ? (rows[i][count - 1].midY - rows[i][0].midY) / CGFloat(count - 1) : 0
            let fit = layout(texts[i], in: area, obstacles: occupied, pixels: pixels, family: font, lineHeight: height, pitch: pitch, codes: codeRects)
            occupied.append(fit.rect)
            regions.append(OCRLine(text: translated[i], box: CGRect(
                x: fit.rect.minX / size.width, y: 1 - fit.rect.maxY / size.height,
                width: fit.rect.width / size.width, height: fit.rect.height / size.height)))
            let (color, outline) = ink(fit.rect, pixels: pixels)
            var attrs: [NSAttributedString.Key:Any] = [.font: fit.font, .foregroundColor: color]
            if let outline { attrs[.strokeColor] = outline; attrs[.strokeWidth] = -4.0 }
            if let style = fit.style { attrs[.paragraphStyle] = style }
            ctx.saveGState(); ctx.clip(to: fit.style == nil ? fit.rect : fit.rect.insetBy(dx: 0, dy: -max(0, pitch - height) / 2))
            // One line stays centred on its place; a paragraph starts where the original started.
            let top = count > 1 ? fit.rect.minY - (fit.style == nil ? 0 : max(0, pitch - height) / 2) : fit.rect.midY-fit.height/2
            let rect = CGRect(x: fit.rect.minX, y: top, width: fit.rect.width, height: ceil(fit.height)+1)
            (texts[i] as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
            ctx.restoreGState()
        }
        guard let image = ctx.makeImage() else { throw ShotFailure.invalid }
        return ShotOverlay(image: image, text: translated.joined(separator: "\n"), target: target, regions: regions)
    }
}

@available(macOS 15.0, *)
enum ShotDevice {
    static func translate(_ lines: [String], using session: TranslationSession) async throws -> [String] {
        try Task.checkCancellation()
        guard !lines.isEmpty else { return [] }
        return try await withRecovery(lines, using: session) { current in
            try await request(lines, using: current)
        }
    }

    /// A translation session can report a missing resource even though the
    /// language pair is installed. Confirm availability again before opening
    /// one local-only session. It cannot start a download or ask the user twice.
    static func withRecovery(_ lines: [String], using session: TranslationSession,
                             perform: (TranslationSession) async throws -> [String]) async throws -> [String] {
        try Task.checkCancellation()
        do { return try await perform(session) }
        catch {
            try Task.checkCancellation()
            guard #available(macOS 26, *), TranslationError.notInstalled ~= error,
                  let target = session.targetLanguage,
                  let source = session.sourceLanguage ?? recoverySource(lines),
                  source.languageCode != target.languageCode else { throw error }
            let installed = try await confirmInstallation {
                await LanguageAvailability().status(from: source, to: target)
            }
            guard installed else {
                Log.write("screenshot-translation-resource-unavailable")
                throw error
            }
            let local = TranslationSession(installedSource: source, target: target)
            guard !local.canRequestDownloads else { throw error }
            Log.write("screenshot-translation-retry installed=1")
            return try await perform(local)
        }
    }

    /// When the local translation service starts, its first status can be
    /// stale. Recheck availability only on a missing-resource error. There is
    /// still just one translation retry, and only after explicit confirmation.
    static func confirmInstallation(_ status: () async -> LanguageAvailability.Status) async throws -> Bool {
        for pause: UInt64 in [0, 120_000_000, 320_000_000, 700_000_000] {
            try Task.checkCancellation()
            if pause > 0 { try await Task.sleep(nanoseconds: pause) }
            let value = await status()
            try Task.checkCancellation()
            switch value {
            case .installed: return true
            case .supported: continue
            case .unsupported: return false
            @unknown default: return false
            }
        }
        return false
    }

    /// With automatic detection, never impose one source on a mixed-language
    /// selection or on a line whose language could not be established.
    static func recoverySource(_ lines: [String]) -> Locale.Language? {
        var source: Locale.Language?
        for line in lines {
            guard line.contains(where: { $0.isLetter }),
                  let detected = ScreenshotTranslation.confidentLanguage(of: line),
                  source == nil || source == detected else { return nil }
            source = detected
        }
        return source
    }

    private static func request(_ lines: [String], using session: TranslationSession) async throws -> [String] {
        try Task.checkCancellation()
        if lines.count == 1 {
            // A single paragraph needs no batch identifier round trip.
            let reply = try await session.translate(lines[0])
            try Task.checkCancellation()
            return [reply.targetText]
        }
        let input = lines.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
        let replies = try await session.translations(from: input)
        try Task.checkCancellation()
        var map = [String:String]()
        for item in replies { if let id = item.clientIdentifier { map[id] = item.targetText } }
        let ordered = input.indices.compactMap { map[String($0)] }
        guard ordered.count == input.count else { throw ShotFailure.invalid }
        return ordered
    }
}

@available(macOS 15.0, *)
private struct ShotDeviceTask: View {
    let lines: [String]
    let target: String
    let complete: @MainActor ([String]?) -> Void

    var body: some View {
        Color.clear.allowsHitTesting(false)
            .translationTask(source: nil, target: Locale.Language(identifier: target)) { session in
                do {
                    let ordered = try await ShotDevice.translate(lines, using: session)
                    complete(ordered)
                } catch {
                    guard !Task.isCancelled else { return }
                    Log.write("screenshot-translation-failed stage=device code=\((error as NSError).code)")
                    complete(nil)
                }
            }
    }
}

/// Exactly one job per canvas or pin. Removing its host also detaches Apple's translation task.
final class ShotOverlayJob {
    private var host: NSView?
    private var task: Task<Void, Never>?
    private var token = UUID()

    func cancel() {
        token = UUID(); task?.cancel(); task = nil
        host?.removeFromSuperview(); host = nil
    }

    func start(on view: NSView, image: CGImage, lines: [OCRLine], service: ShotService, protected: [CGRect] = [], codes: [CGRect] = [],
               completion: @escaping (ShotOverlay?, String) -> Void) {
        cancel()
        let id = token, options = service.options
        let blocks = ShotBlock.group(lines, in: CGSize(width: image.width, height: image.height), protected: protected, codes: codes), source = blocks.map(\.text)
        guard !lines.isEmpty, lines.allSatisfy({ !$0.box.isEmpty }) else { completion(nil, L10n.tr("shot.boxes")); return }
        let preferred = ScreenshotTranslation.preferredTarget(for: source.joined(separator: "\n"), ui: L10n.language, supported: ShotService.targets)
        let target = options.target.isEmpty ? preferred : options.target
        let finish: @MainActor ([String]?) -> Void = { [weak self] strings in
            guard let self, self.token == id else { return }
            self.host?.removeFromSuperview(); self.host = nil
            self.task = Task { @MainActor [weak self] in
                let output = try? await ShotOverlay.prepare(image, blocks: blocks, translated: strings ?? [], target: target,
                                                            font: options.font, protected: protected, codes: codes)
                guard !Task.isCancelled, let self, self.token == id else { return }
                self.task = nil; self.token = UUID()
                if output == nil, strings != nil {
                    Log.write("screenshot-translation-failed stage=render")
                }
                let error = options.engine == .device ? "screenshot.translate.failed" : "shot.service.error"
                completion(output, output == nil ? L10n.tr(error) : "")
            }
        }
        if options.engine == .device {
            if #available(macOS 15, *) {
                let child = NSHostingView(rootView: ShotDeviceTask(lines: source, target: target, complete: finish))
                child.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
                host = child; view.addSubview(child)
            } else { completion(nil, L10n.tr("shot.device.version")) }
        } else {
            task = Task { @MainActor in
                let result = try? await service.translate(source, target: target)
                if !Task.isCancelled { finish(result) }
            }
        }
    }
}
