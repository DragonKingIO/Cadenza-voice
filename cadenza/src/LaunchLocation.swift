import AppKit
import SwiftUI

/// macOS records privacy permissions for the copy of an app that asks for them. A copy that runs from a disk image, from the
/// Downloads folder or from a translocated path (the temporary read-only copy macOS makes of a downloaded app) is not the
/// one the person keeps, so the app asks to be moved to Applications before any permission is requested.
enum LaunchLocation: String, CaseIterable {
    case fine, diskImage, downloads, translocated

    static func classify(path: String, home: String, readOnlyVolume: Bool) -> LaunchLocation {
        guard path.hasSuffix(".app") else { return .fine }
        if path.contains("/AppTranslocation/") { return .translocated }
        if path.hasPrefix("/Volumes/") && readOnlyVolume { return .diskImage }
        if path.hasPrefix(home + "/Downloads/") { return .downloads }
        return .fine
    }

    static func of(_ bundle: URL, home: String = NSHomeDirectory()) -> LaunchLocation {
        let url = bundle.resolvingSymlinksInPath()
        let readOnly = (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? false
        return classify(path: url.path, home: home, readOnlyVolume: readOnly)
    }

    static var current: LaunchLocation {
        // Inspection runs can name a location to draw its warning.
        if TCC.isolated, let flag = CommandLine.arguments.first(where: { $0.hasPrefix("--preview-launch-location=") }),
           let named = LaunchLocation(rawValue: String(flag.dropFirst("--preview-launch-location=".count))) { return named }
        return of(Bundle.main.bundleURL)
    }

    /// "a disk image", "the Downloads folder": for sentences about where the app runs from.
    var place: String { self == .fine ? "" : L10n.tr("location.place." + rawValue) }
}

enum FileIcon {
    /// Self-tests use the icon inside the app: on some build machines the system's icon service never answers,
    /// and each request then blocks for an hour or more.
    static let systemService = !CommandLine.arguments.contains { $0.hasPrefix("--selftest") }

    static func image(_ path: String) -> NSImage {
        if systemService { return NSWorkspace.shared.icon(forFile: path) }
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String ?? ""
        return Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: "icns").flatMap(NSImage.init(contentsOf:)) ?? NSImage()
    }
}

/// The request to move the app, drawn as a small window of its own: the app, an arrow, the Applications folder.
struct LaunchLocationView: View {
    static let width: CGFloat = 440
    let location: LaunchLocation
    var quit: () -> Void
    var carryOn: () -> Void

    private var accent: Color { Color(nsColor: DesignTokens.accent) }
    private func icon(_ path: String, _ caption: String) -> some View {
        VStack(spacing: 6) {
            Image(nsImage: FileIcon.image(path)).resizable().frame(width: 72, height: 72).shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }.frame(width: 120)
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                icon(Bundle.main.bundlePath, Brand.name)
                Image(systemName: "arrow.right").font(.system(size: 24, weight: .bold)).foregroundStyle(accent).frame(width: 56, height: 72)
                icon("/Applications", L10n.tr("location.applications"))
            }
            .padding(.vertical, 18).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(accent.opacity(0.09)))
            .accessibilityElement(children: .ignore)
            Text(L10n.format("location.title", String(describing: Brand.name))).font(.system(size: 19, weight: .bold)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Text(L10n.format("location." + location.rawValue, String(describing: Brand.name))).font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                Button(L10n.tr("location.quit"), action: quit).buttonStyle(JadeButtonStyle(fills: true)).keyboardShortcut(.defaultAction)
                Button(L10n.tr("location.continue"), action: carryOn).buttonStyle(.plain).foregroundStyle(accent).keyboardShortcut(.cancelAction).padding(.vertical, 2)
            }.padding(.top, 4)
        }
        .padding(.horizontal, 24).padding(.top, 36).padding(.bottom, 18)
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

enum LaunchLocationPrompt {
    static let quit = NSApplication.ModalResponse.OK, carryOn = NSApplication.ModalResponse.cancel

    static func window(for location: LaunchLocation) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: LaunchLocationView.width, height: 400),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = Brand.name
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { window.standardWindowButton(button)?.isHidden = true }
        let host = NSHostingView(rootView: LaunchLocationView(location: location, quit: { NSApp.stopModal(withCode: quit) }, carryOn: { NSApp.stopModal(withCode: carryOn) }))
        host.safeAreaRegions = []
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.center()
        return window
    }

    /// Runs before the app asks macOS anything. Returns false when the person chose to quit and move the app.
    static func runIfNeeded(_ location: LaunchLocation = .current) -> Bool {
        guard !TCC.isolated, location != .fine else { return true }
        Log.write("launch-location prompt location=\(location.rawValue)")
        NSApp.activate(ignoringOtherApps: true)
        let window = window(for: location)
        let answer = NSApp.runModal(for: window)
        window.orderOut(nil)
        guard answer == quit else { Log.write("launch-location continued"); return true }
        // A translocated path cannot be shown in Finder in a useful way: the file the person has is somewhere else.
        if location == .translocated { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")) }
        else { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
        // A disk image shows its own link to Applications next to the app.
        if location != .diskImage { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications", isDirectory: true)) }
        return false
    }
}
