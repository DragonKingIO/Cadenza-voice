import AppKit
import SwiftUI

/// Real hosted settings content, temporary configuration, no listeners, audio or credentials.
enum AppearanceTransitionFixtures {
    private final class Reading { var scheme: ColorScheme? }
    private struct Probe: View {
        @Environment(\.colorScheme) private var scheme
        let reading: Reading
        var body: some View {
            Color.clear.onAppear { reading.scheme = scheme }
                .onChange(of: scheme) { _, value in reading.scheme = value }
        }
    }

    /// Check actual text pixels after AppKit draws the sidebar. Ignore the icon gutter,
    /// selection and dividers: a correct environment alone cannot catch black-on-black text.
    private static func readableSidebar(_ view: NSView, dark: Bool) -> Bool {
        let bounds = view.bounds
        guard bounds.width >= 500, bounds.height >= 240,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: bounds) else { return false }
        view.layoutSubtreeIfNeeded()
        view.window?.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: bounds, to: bitmap)
        }
        // SwiftUI may use either an outline view or a lazy stack for its list. Sample the
        // title column directly, inside the minimum 180 pt sidebar, without depending on either.
        let sx = CGFloat(bitmap.pixelsWide) / bounds.width, sy = CGFloat(bitmap.pixelsHigh) / bounds.height
        var textBands = 0, lastInkY = -20, backing = 0
        for y in 14..<224 {
            var ink = 0
            for x in stride(from: 55, to: 163, by: 2) {
                guard let c = bitmap.colorAt(x: Int(CGFloat(x) * sx), y: Int(CGFloat(y) * sy))?.usingColorSpace(.sRGB),
                      c.alphaComponent > 0.9 else { continue }
                if dark ? c.greenComponent > 0.64 : c.greenComponent < 0.44 { ink += 1 }
                if dark ? c.greenComponent < 0.30 : c.greenComponent > 0.75 { backing += 1 }
            }
            if ink >= 2 {
                if y - lastInkY > 8 { textBands += 1 }
                lastInkY = y
            }
        }
        print("[appearance] sidebar text bands=\(textBands) backing=\(backing) dark=\(dark)")
        return textBands >= 3 && backing >= 4500
    }

    static func run(_ check: (String, Bool) -> Void) {
        let app = NSApplication.shared
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let dark = SettingsSidebarColors(scheme: .dark, contrast: contrast)
            let light = SettingsSidebarColors(scheme: .light, contrast: contrast)
            check("dark sidebar: every menu label stays white, contrast=\(contrast)",
                  dark.label(selected: true) == .white && dark.label(selected: false) == .white)
            check("light sidebar: selection stays legible on the dark yarn, contrast=\(contrast)",
                  light.label(selected: true) == .white && light.label(selected: false) != .white)
        }
        let original = app.appearance
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("appearance-test-" + UUID().uuidString)
        let store = ConfigStore(fileURL: root.appendingPathComponent("config.json"))
        _ = store.mutate { $0.engine = "apple"; $0.hasSeenOnboarding = true; $0.triggerCoordinatorEnabled = false }
        let pipeline = VoicePipeline(configStore: store, input: InputSourceController())
        pipeline.selfTestMode = true
        let model = SettingsModel(store: store, pipeline: pipeline)
        model.tab = .general
        let reading = Reading()
        let hosted = NSHostingController(rootView: MainSettingsView(model: model).background(Probe(reading: reading)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = hosted
        // Materialize the lazily hosted sidebar rows. QuietWindows suppresses display and input for self-tests.
        window.setContentSize(NSSize(width: 900, height: 640))
        window.orderFront(nil)
        defer {
            window.close()
            app.appearance = original
            try? FileManager.default.removeItem(at: root)
        }
        // Offscreen rendering still exercises SwiftUI's environment and native grouped Form.
        func update() {
            hosted.view.layoutSubtreeIfNeeded()
            if let rep = hosted.view.bitmapImageRepForCachingDisplay(in: hosted.view.bounds) {
                hosted.view.cacheDisplay(in: hosted.view.bounds, to: rep)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        }
        // Reuse one hosted window to catch stale sidebar colours and incomplete redraws.
        let originalSkin = PlushTheme.shared.skin
        defer { PlushTheme.shared.select(originalSkin) }
        var sidebarSamples = Set<Int>()
        for skin in PlushSkin.allCases {
            PlushTheme.shared.select(skin)
            update()
            let view = hosted.view
            if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                }
                if let sample = bitmap.colorAt(x: 6, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB) {
                    let rgb = [sample.redComponent, sample.greenComponent, sample.blueComponent]
                    sidebarSamples.insert(rgb.reduce(0) { $0 * 256 + Int(($1 * 255).rounded()) })
                }
            }
            check("changing \(skin.rawValue) keeps General open", model.tab == .general)
        }
        check("the open sidebar redraws each palette", sidebarSamples.count == PlushSkin.allCases.count)
        for mode in ["light", "system", "dark", "system", "light", "dark", "system"] {
            _ = store.mutate { $0.appearanceMode = mode }
            model.sync()
            AppearanceController.apply(mode)
            update()
            let nativeDark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let expected: ColorScheme = nativeDark ? .dark : .light
            check("hosted settings \(mode): content matches window within 150ms", reading.scheme == expected)
            check("hosted settings \(mode): no window override", window.appearance == nil)
            check("hosted settings \(mode): unselected sidebar titles contrast with the surface",
                  readableSidebar(hosted.view, dark: nativeDark))
            if mode == "system" { check("system choice clears app override", app.appearance == nil) }
        }
    }
}
