import CoreGraphics
import Foundation

/// Only split a page when a repeated, wide gutter separates prose. Small
/// labels and numeric cells are more likely to be a table than a newspaper.
enum CaptureReading {
    static func layout(_ rows: [[OCRLine]]) -> (String, [OCRLine]) {
        var output = [String](), order = [OCRLine]()
        let code = rows.count >= 3 && rows.allSatisfy { $0.count == 1 } &&
            rows.filter { row in
                let t = row[0].text
                return ["{", "}", "(", "=", ";", "def ", "func ", "return "].contains { t.contains($0) }
            }.count >= 2
        let margin = code ? rows.map { $0[0].box.minX }.min() ?? 0 : 0
        let step = code ? rows.map { $0[0].box.width / CGFloat(max(1, $0[0].text.count)) }.sorted()[rows.count/2] : 1
        func emit(_ row: [OCRLine], table: Bool = false) {
            let indent = code ? Int(min(64, max(0, ((row[0].box.minX - margin) / max(step, 0.001)).rounded()))) : 0
            output.append(String(repeating: " ", count: indent) + row.map(\.text).joined(separator: table ? "\t" : " "))
            order += row
        }
        var start = 0
        while start < rows.count {
            let first = rows[start]
            guard first.count > 1 else { emit(first); start += 1; continue }
            var end = start + 1
            while end < rows.count && rows[end].count == first.count &&
                    zip(first, rows[end]).allSatisfy({ abs($0.box.minX - $1.box.minX) < 0.045 }) {
                end += 1
            }
            let run = rows[start..<end]
            let prose = first.count == 2 && run.count >= 3 &&
                run.allSatisfy { $0[1].box.minX - $0[0].box.maxX >= 0.035 } &&
                (0..<2).allSatisfy { col in
                    run.filter { row in
                        let line = row[col]
                        return line.box.width > 0.16 && line.text.filter(\.isLetter).count >= 8
                    }.count * 3 >= run.count * 2
                }
            if prose {
                for col in 0..<2 { for row in run { emit([row[col]]) } }
            } else {
                for row in run { emit(row, table: run.count >= 3) }
            }
            start = end
        }
        return (output.joined(separator: "\n"), order)
    }

    static func slices(width: Int, height: Int) -> [CGRect] {
        guard width > 0, height > 0 else { return [] }
        let limit = min(3072, max(1600, width * 2))
        if height <= 3500 || height < width * 2 { return [CGRect(x: 0, y: 0, width: width, height: height)] }
        var y = 0, result = [CGRect]()
        while y < height {
            let h = min(height - y, limit)
            result.append(CGRect(x: 0, y: y, width: width, height: h))
            if y + h == height { break }
            y += h - 192
        }
        return result
    }

    static func merge(_ lines: [OCRLine], crop: CGRect, height: CGFloat, into result: inout [OCRLine]) {
        let boundary = 1 - crop.minY / height
        let prior = result.indices.filter { result[$0].box.minY <= boundary && result[$0].box.maxY >= boundary - 192 / height }
        for var line in lines {
            line.box.origin.y = 1 - crop.maxY / height + line.box.minY * crop.height / height
            line.box.size.height *= crop.height / height
            if let i = prior.first(where: {
                let r = result[$0].box, b = line.box, overlap = r.intersection(b)
                guard !overlap.isEmpty, overlap.height >= min(b.height, r.height) * 0.65,
                      overlap.width >= min(b.width, r.width) * 0.75 else { return false }
                let a = result[$0].text, other = line.text
                // A cut glyph can change the spelling. Near the cut, use the
                // geometry of the same ink, never the text alone.
                let cut = r.minY <= boundary - 184 / height || b.maxY >= boundary - 8 / height
                let sameInk = overlap.width >= max(b.width, r.width) * 0.8 &&
                    overlap.height >= max(b.height, r.height) * 0.45
                return (cut && sameInk) || a == other ||
                    (min(a.count, other.count) > 3 && (a.contains(other) || other.contains(a)))
            }) {
                let previousClearance = result[i].box.minY - (boundary - 192 / height)
                let newClearance = boundary - line.box.maxY
                if newClearance > previousClearance { result[i] = line }
            } else { result.append(line) }
        }
    }
}

enum CapturePriority {
    @MainActor static var busy: () -> Bool = { false }
    static func yieldToVoice() async throws {
        while await busy() { try await Task.sleep(nanoseconds: 120_000_000) }
        try Task.checkCancellation()
    }
}
