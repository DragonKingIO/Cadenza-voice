import SwiftUI
import AppKit

/// One set of yarns and surfaces per skin. Recording style and light/dark appearance
/// are separate choices, so changing the yarn never changes how recording behaves.
enum PlushSkin: String, CaseIterable {
    case sky, mint, rose, lilac, caramel

    var title: String { L10n.tr("skin." + rawValue) }

    struct Palette {
        let thread, soft, trim: Int
        let ink, bright: Int
        let paper, dusk: Int
    }

    var palette: Palette {
        switch self {
        case .sky:     return Palette(thread: 0x527CB8, soft: 0x90B7E1, trim: 0xF7EAD2, ink: 0x2B61A5, bright: 0xA1CCFF, paper: 0xDCEBFC, dusk: 0x283A53)
        case .mint:    return Palette(thread: 0x288978, soft: 0x7AC8AA, trim: 0xFFE5AE, ink: 0x11675B, bright: 0x86E1C8, paper: 0xD5F3E6, dusk: 0x1A423A)
        case .rose:    return Palette(thread: 0xC65776, soft: 0xF29AA6, trim: 0xFFD4AB, ink: 0xA43658, bright: 0xFFAABD, paper: 0xFBE0E6, dusk: 0x522A3A)
        case .lilac:   return Palette(thread: 0x8360C0, soft: 0xB6A0ED, trim: 0xFFD6E8, ink: 0x7142AE, bright: 0xD3B8FF, paper: 0xECE2FF, dusk: 0x3F3058)
        case .caramel: return Palette(thread: 0xAD6534, soft: 0xEBA864, trim: 0xFFE4B6, ink: 0x89451B, bright: 0xFFC28D, paper: 0xFCE7CD, dusk: 0x4A3426)
        }
    }

    /// Thread indices from the crest out. Change the stitches, never the audio envelope.
    func yarn(at distance: Int) -> Int {
        switch self {
        case .sky: return distance == 2 ? 2 : distance % 2
        case .mint: return distance == 1 ? 2 : (distance == 0 || distance >= 4 ? 0 : 1)
        case .rose: return distance == 0 || distance == 4 ? 2 : distance % 2
        case .lilac: return distance == 3 ? 2 : (distance % 3 == 1 ? 0 : 1)
        case .caramel: return distance == 1 || distance == 5 ? 2 : (distance < 3 ? 0 : 1)
        }
    }

    static func rgb(_ value: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16 & 255) / 255,
                green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    private func pair(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    private func surface(_ light: CGFloat, _ dark: CGFloat) -> NSColor {
        let pale = Self.rgb(palette.paper), deep = Self.rgb(palette.dusk)
        return pair(NSColor.white.blended(withFraction: light, of: pale) ?? pale,
                    Self.rgb(0x19191C).blended(withFraction: dark, of: deep) ?? deep)
    }

    private struct Colors {
        let accent, selection, swatch, sidebar, ground, card, hud: NSColor

        init(_ skin: PlushSkin) {
            let ink = PlushSkin.rgb(skin.palette.ink)
            accent = skin.pair(ink, PlushSkin.rgb(skin.palette.bright))
            selection = ink
            swatch = skin.surface(1, 1)
            sidebar = skin.surface(0.72, 0.47)
            ground = skin.surface(0.46, 0.24)
            card = skin.surface(0.12, 0.57)
            hud = skin.surface(0.61, 0.80)
        }

        static let sky = Colors(.sky)
        static let mint = Colors(.mint)
        static let rose = Colors(.rose)
        static let lilac = Colors(.lilac)
        static let caramel = Colors(.caramel)
    }

    private var colors: Colors {
        switch self {
        case .sky: return .sky
        case .mint: return .mint
        case .rose: return .rose
        case .lilac: return .lilac
        case .caramel: return .caramel
        }
    }

    var accentNS: NSColor { colors.accent }
    var accent: Color { Color(nsColor: accentNS) }
    var selection: Color { Color(nsColor: colors.selection) }
    var swatch: Color { Color(nsColor: colors.swatch) }
    var sidebar: Color { Color(nsColor: colors.sidebar) }
    var ground: Color { Color(nsColor: colors.ground) }
    var card: Color { Color(nsColor: colors.card) }
    var hud: NSColor { colors.hud }
}

@Observable
final class PlushTheme {
    static let shared: PlushTheme = {
        guard TCC.isolated else { return PlushTheme() }
        // Offscreen inspections must never read or write the installed skin preference.
        let requested = CommandLine.arguments.first { $0.hasPrefix("--preview-skin=") }
            .flatMap { PlushSkin(rawValue: String($0.dropFirst("--preview-skin=".count))) }
        return PlushTheme(defaults: nil, initial: requested ?? .sky)
    }()
    static let key = "plushSkin"
    static let changed = Notification.Name("PlushSkinDidChange")
    private let defaults: UserDefaults?
    private(set) var skin: PlushSkin

    init(defaults: UserDefaults? = DataDirectory.defaults, initial: PlushSkin = .sky) {
        self.defaults = defaults
        skin = defaults?.string(forKey: Self.key).flatMap(PlushSkin.init(rawValue:)) ?? initial
    }

    func select(_ next: PlushSkin) {
        guard skin != next else { return }
        skin = next
        defaults?.set(next.rawValue, forKey: Self.key)
        // SwiftUI tracks skin directly. AppKit's prebuilt layers also need a refresh,
        // including the hidden panel that can be reused for the next dictation.
        if self === Self.shared { NotificationCenter.default.post(name: Self.changed, object: self) }
    }
}
