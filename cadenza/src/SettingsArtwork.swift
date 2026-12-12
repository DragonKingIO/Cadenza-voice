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
               let image = (size <= 28 ? SettingsArtwork.compactImages[key] : nil) ?? SettingsArtwork.images[key] {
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
        shape.fill(Color(nsColor: .controlBackgroundColor))
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.08 : 0.22), .black.opacity(0.012)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(contrast == .increased ? Color.primary.opacity(0.55) : .clear, lineWidth: 1))
            .shadow(color: .black.opacity(scheme == .dark ? 0.17 : 0.065), radius: 6, y: 3)
    }
}
