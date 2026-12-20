import AppKit
import SwiftUI
import Translation

struct ShotOverlay {
    let image: CGImage
    let text: String
    let target: String

    static func frame(_ box: CGRect, in size: CGSize) -> CGRect {
        CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height,
               width: box.width * size.width, height: box.height * size.height)
            .intersection(CGRect(origin: .zero, size: size))
    }

    struct Layout {
        let rect: CGRect
        let font: NSFont
        let height: CGFloat
    }

    // Grow into empty space only. Source boxes include unselected text, and
    // already allocated space is reserved before laying out the next line.
    static func layout(_ text: String, in source: CGRect, obstacles: [CGRect], pixels: PixelSampler, family: String) -> Layout {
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
        let ideal = max(1, source.height * 0.8)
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
        let step = max(2, floor(source.height * 0.25))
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
                let below = CGRect(x: block.minX, y: block.maxY, width: block.width, height: source.height)
                let above = below.offsetBy(dx: 0, dy: -block.height - source.height)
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

    // Reconstruct each column between the two edges. Unlike a single fill,
    // this preserves both directions of a gradient and follows local texture.
    private static func repair(_ rect: CGRect, pixels: PixelSampler, context: CGContext) {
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
        let span = min(8, upper, pixels.height - 1 - lower)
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
            textured = baseline > 4 * max(1,Int(rect.width)/strideX)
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
    static func prepare(_ original: CGImage, lines: [OCRLine], translated: [String], target: String,
                        font: String, protected: [CGRect]) async throws -> ShotOverlay {
        try render(original, lines: lines, translated: translated, target: target, font: font, protected: protected)
    }

    static func render(_ original: CGImage, lines: [OCRLine], translated: [String], target: String, font: String,
                       protected: [CGRect] = []) throws -> ShotOverlay {
        try Task.checkCancellation()
        let size = CGSize(width: original.width, height: original.height)
        guard !lines.isEmpty, lines.count == translated.count,
              let pixels = PixelSampler(original),
              let ctx = CGContext(data: nil, width: original.width, height: original.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ShotFailure.invalid }
        var frames = lines.map { frame($0.box, in: size).integral }
        var texts = translated.map { $0.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
        guard frames.allSatisfy({ !$0.isNull && !$0.isEmpty && CGRect(origin:.zero, size:size).contains($0) }),
              texts.allSatisfy({ !$0.isEmpty }) else { throw ShotFailure.noBoxes }
        var occupied = frames + protected.map { frame($0, in: size).integral }
        for i in frames.indices {
            let label = labelBox(frames[i], source: lines[i].text, pixels: pixels)
            if label != frames[i] {
                frames[i] = label
                if let first = texts[i].first, "•●◉○▪◆".contains(first), texts[i].count > 1 {
                    texts[i] = String(texts[i].dropFirst()).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        ctx.draw(original, in: CGRect(origin: .zero, size: size))
        ctx.flush()
        for rect in frames {
            try Task.checkCancellation()
            repair(rect, pixels: pixels, context: ctx)
        }
        ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        for i in frames.indices {
            try Task.checkCancellation()
            let fit = layout(texts[i], in: frames[i], obstacles: occupied, pixels: pixels, family: font)
            occupied.append(fit.rect)
            let (color, outline) = ink(fit.rect, pixels: pixels)
            var attrs: [NSAttributedString.Key:Any] = [.font: fit.font, .foregroundColor: color]
            if let outline { attrs[.strokeColor] = outline; attrs[.strokeWidth] = -4.0 }
            ctx.saveGState(); ctx.clip(to: fit.rect)
            let rect = CGRect(x: fit.rect.minX, y: fit.rect.midY-fit.height/2, width: fit.rect.width, height: ceil(fit.height)+1)
            (texts[i] as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)
            ctx.restoreGState()
        }
        guard let image = ctx.makeImage() else { throw ShotFailure.invalid }
        return ShotOverlay(image: image, text: translated.joined(separator: "\n"), target: target)
    }
}

@available(macOS 15.0, *)
enum ShotDevice {
    static func translate(_ lines: [String], using session: TranslationSession) async throws -> [String] {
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
                } catch { if !Task.isCancelled { complete(nil) } }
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

    func start(on view: NSView, image: CGImage, lines: [OCRLine], service: ShotService, protected: [CGRect] = [],
               completion: @escaping (ShotOverlay?, String) -> Void) {
        cancel()
        let id = token, options = service.options, source = lines.map(\.text)
        guard !lines.isEmpty, lines.allSatisfy({ !$0.box.isEmpty }) else { completion(nil, L10n.tr("shot.boxes")); return }
        let preferred = ScreenshotTranslation.preferredTarget(for: source.joined(separator: "\n"), ui: L10n.language, supported: ShotService.targets)
        let target = options.target.isEmpty ? preferred : options.target
        let finish: @MainActor ([String]?) -> Void = { [weak self] strings in
            guard let self, self.token == id else { return }
            self.host?.removeFromSuperview(); self.host = nil
            self.task = Task { @MainActor [weak self] in
                let output = try? await ShotOverlay.prepare(image, lines: lines, translated: strings ?? [], target: target,
                                                            font: options.font, protected: protected)
                guard !Task.isCancelled, let self, self.token == id else { return }
                self.task = nil; self.token = UUID()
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
