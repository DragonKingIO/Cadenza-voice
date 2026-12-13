import SwiftUI
import AppKit

/// The order and optical gutters of the four-by-four artwork atlas. Slice it once, not on each meter update.
enum SettingsArtwork: Int, CaseIterable {
    case microphone, wave, keyboard, book, layers, conversation, scan, remote
    case gear, lock, information, braces, flask, pencil, paragraph, quotes

    static let images: [SettingsArtwork: NSImage] = {
        guard let url = Bundle.main.url(forResource: "settings-plush", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let atlas = CGImageSourceCreateImageAtIndex(source, 0, nil),
              atlas.width == 1254, atlas.height == 1254 else { return [:] }
        let x = [0, 310, 627, 935, 1254], y = [0, 325, 637, 933, 1254]
        var result = [SettingsArtwork: NSImage]()
        for art in allCases {
            let c = art.rawValue % 4, r = art.rawValue / 4
            let rect = CGRect(x: x[c], y: y[r], width: x[c+1] - x[c], height: y[r+1] - y[r])
            guard let tile = atlas.cropping(to: rect) else { continue }
            let icon = NSImage(cgImage: tile, size: rect.size)
            icon.isTemplate = false
            result[art] = icon
        }
        return result
    }()

    /// Reuse one prefiltered raster for each small toolbar or sidebar image. The original
    /// tiles stay available to the large controls and to the recording indicator.
    static let compactImages: [SettingsArtwork: NSImage] = images.compactMapValues { image in
        guard let tile = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let factor = 84 / max(image.size.width, image.size.height)
        let width = Int((image.size.width * factor).rounded()), height = Int((image.size.height * factor).rounded())
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(tile, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let resized = ctx.makeImage() else { return nil }
        let result = NSImage(cgImage: resized, size: NSSize(width: width, height: height))
        result.isTemplate = false
        return result
    }

    /// Cache only the two display sizes. The full-resolution atlas remains the single
    /// source of fibre detail, so switching back and forth never compounds a tint.
    private struct Tile: Hashable {
        let art: SettingsArtwork
        let skin: PlushSkin
        let compact: Bool
    }
    private static var tinted: [Tile: NSImage] = [:]

    func image(for skin: PlushSkin, compact: Bool) -> NSImage? {
        let original = (compact ? Self.compactImages[self] : nil) ?? Self.images[self]
        guard skin != .sky, let original else { return original }
        let key = Tile(art: self, skin: skin, compact: compact)
        if let cached = Self.tinted[key] { return cached }
        guard let tile = original.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return original }
        let scale = min(1, (compact ? 84.0 : 156.0) / max(original.size.width, original.size.height))
        let width = Int((original.size.width * scale).rounded()), height = Int((original.size.height * scale).rounded())
        let layout = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space, bitmapInfo: layout),
              let pixels = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return original }
        ctx.interpolationQuality = .high
        ctx.draw(tile, in: CGRect(x: 0, y: 0, width: width, height: height))
        let palette = skin.palette
        // Distinguish the blue yarn from the ivory trim. Map their luminance separately
        // while leaving neutral stitches and alpha (including fuzzy edges) intact.
        for index in stride(from: 0, to: width * height * 4, by: 4) {
            let a = Int(pixels[index + 3])
            let r = Int(pixels[index]), g = Int(pixels[index + 1]), b = Int(pixels[index + 2])
            guard a > 0, r != b else { continue }
            let value = (r + 2 * g + b) * 255 / (4 * a)
            let strength = min(a, abs(b - r) * (b > r ? 5 : 9))
            let from: Int, to: Int, position: Int, length: Int
            if b < r {
                (from, to, position, length) = (0, palette.trim, min(value, 234), 234)
            } else if value < 128 {
                (from, to, position, length) = (0, palette.thread, value, 128)
            } else if value < 180 {
                (from, to, position, length) = (palette.thread, palette.soft, value - 128, 52)
            } else {
                (from, to, position, length) = (palette.soft, 0xFFFFFF, value - 180, 75)
            }
            for channel in 0..<3 {
                let shift = (2 - channel) * 8
                let low = (from >> shift) & 255, high = (to >> shift) & 255
                let tone = low + (high - low) * position / length
                let old = Int(pixels[index + channel])
                pixels[index + channel] = UInt8(old + (tone * a / 255 - old) * strength / a)
            }
        }
        guard let cg = ctx.makeImage() else { return original }
        let image = NSImage(cgImage: cg, size: NSSize(width: width, height: height))
        image.isTemplate = false
        Self.tinted[key] = image
        return image
    }

    static func artwork(for symbol: String) -> SettingsArtwork? {
        switch symbol {
        case "mic.fill", "mic": .microphone
        case "waveform", "waveform.circle.fill": .wave
        case "keyboard.fill", "keyboard", "hand.tap.fill", "hand.point.down.fill": .keyboard
        case "character.book.closed.fill", "book.closed.fill": .book
        case "square.stack.3d.up.fill", "cpu", "memorychip.fill": .layers
        case "character.bubble.fill", "globe": .conversation
        case "text.viewfinder", "viewfinder": .scan
        case "av.remote.fill": .remote
        case "gearshape.fill", "gearshape": .gear
        case "hand.raised.fill", "lock.fill", "lock.shield.fill": .lock
        case "info", "info.circle.fill": .information
        case "curlybraces": .braces
        case "wand.and.stars", "pencil", "paintbrush.pointed.fill": .pencil
        case "text.alignleft": .paragraph
        case "character.cursor.ibeam": .quotes
        default: nil
        }
    }
}

struct SettingsGlyph: View {
    let symbol: String
    let size: CGFloat
    var body: some View {
        Group {
            if let key = SettingsArtwork.artwork(for: symbol),
               let image = key.image(for: PlushTheme.shared.skin, compact: size <= 28) {
                Image(nsImage: image).renderingMode(.original).resizable().interpolation(.high)
                    .scaledToFit().shadow(color: .black.opacity(0.16), radius: size * 0.045, y: size * 0.045)
            } else {
                Image(systemName: symbol).font(.system(size: size * 0.65, weight: .semibold))
                    .symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Light from above on the same neutral material throughout the window.
struct SettingsSurface: View {
    var radius: CGFloat = SettingsMetrics.corner
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape.fill(PlushTheme.shared.skin.card)
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.08 : 0.22), .black.opacity(0.012)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(contrast == .increased ? Color.primary.opacity(0.55) : .clear, lineWidth: 1))
            .shadow(color: .black.opacity(scheme == .dark ? 0.17 : 0.065), radius: 6, y: 3)
    }
}
