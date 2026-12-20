import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 截图的输出：复制、保存、贴图、识别结果
// 都由用户在工具栏上明确点击触发；软件不会在后台自动写剪贴板。

enum ScreenshotOutputs {
    static let lastFolderKey = "screenshot.lastFolder"

    static func copy(_ image: CGImage, scale: CGFloat, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        if let png = ScreenshotRenderer.pngData(image) { pasteboard.setData(png, forType: .png) }
        if let tiff = NSBitmapImageRep(cgImage: image).tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }

    static func fileName(date: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"   // 文件名里不放冒号
        return L10n.format("screenshot.fileName", Brand.name, f.string(from: date)) + ".png"
    }

    static var defaultFolder: URL {
        if let path = DataDirectory.defaults.string(forKey: lastFolderKey), FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
    }

    /// 弹出保存面板并写入；返回 nil 表示用户取消，失败会抛错
    @discardableResult
    static func saveWithPanel(_ image: CGImage) throws -> URL? {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = fileName()
        panel.directoryURL = defaultFolder
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        guard let png = ScreenshotRenderer.pngData(image) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url, options: .atomic)
        DataDirectory.defaults.set(url.deletingLastPathComponent().path, forKey: lastFolderKey)
        return url
    }

    static func alert(title: String, message: String, openSettings: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title; alert.informativeText = message
        alert.addButton(withTitle: L10n.tr(openSettings ? "screenshot.perm.open" : "action.done"))
        if openSettings { alert.addButton(withTitle: L10n.tr("screenshot.perm.later")) }
        if alert.runModal() == .alertFirstButtonReturn, openSettings { ScreenCapturePermission.openSettings() }
    }
}

// MARK: - 识别结果窗口

struct OCRResultView: View {
    let result: OCRResult
    let thumbnail: NSImage
    let translate: Bool
    let back: (() -> Void)?
    let close: () -> Void
    @State private var text: String
    @State private var copied = false
    private var skin: PlushSkin { PlushTheme.shared.skin }

    init(result: OCRResult, thumbnail: NSImage, translate: Bool = false, back: (() -> Void)? = nil, close: @escaping () -> Void) {
        self.result = result; self.thumbnail = thumbnail; self.translate = translate; self.back = back; self.close = close
        _text = State(initialValue: result.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: thumbnail).resizable().scaledToFit().frame(maxWidth: 104, maxHeight: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.format("screenshot.ocr.lines", result.isEmpty ? 0 : max(1, result.lines.count))).font(.headline)
                    Text(ScreenshotController.engineNote(result)).font(.callout).foregroundStyle(result.fallbackReason == nil ? Color.secondary : Color.orange)
                        .lineLimit(2).help(ScreenshotController.engineNote(result))
                }
                Spacer()
                if let back { Button(L10n.tr("screenshot.recog.back"), action: back) }
                Button(L10n.tr("action.done"), action: close).keyboardShortcut(.cancelAction)
            }
            if !result.codes.isEmpty {
                ScrollView {
                    ForEach(Array(result.codes.enumerated()), id: \.offset) { _, code in
                        HStack(spacing: 8) {
                            ShotGlyph(name: "qr", size: 20)
                            Text(verbatim: code.payload).font(.callout).lineLimit(2).textSelection(.enabled)
                            Spacer()
                            Button(L10n.tr("screenshot.code.copy")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code.payload, forType: .string) }.buttonStyle(.borderless)
                            if code.isURL { Button(L10n.tr("screenshot.code.open")) { if let url = URL(string: code.payload.trimmingCharacters(in: .whitespacesAndNewlines)) { NSWorkspace.shared.open(url) } }.buttonStyle(.borderless) }
                        }.padding(8).background(skin.card, in: RoundedRectangle(cornerRadius: 10))
                    }
                }.frame(height: min(94, CGFloat(result.codes.count) * 47))
            }
            if result.isEmpty {
                Text(L10n.tr("screenshot.ocr.empty")).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            ShotGlyph(name: "scan", size: 24)
                            Text(L10n.tr("screenshot.translate.source")).font(.headline)
                        }.frame(height: 26)
                        TextEditor(text: $text).font(.body).lineSpacing(4).scrollContentBackground(.hidden)
                            .padding(7).background(skin.card, in: RoundedRectangle(cornerRadius: 13))
                            .accessibilityLabel(L10n.tr("screenshot.translate.source"))
                            .onChange(of: text) { _, _ in copied = false }
                        HStack {
                            Button(L10n.tr(copied ? "screenshot.ocr.copied" : "screenshot.ocr.copy")) {
                                NSPasteboard.general.clearContents()
                                copied = NSPasteboard.general.setString(text, forType: .string)
                            }.disabled(text.isEmpty).keyboardShortcut("c", modifiers: [.command, .shift])
                            if #available(macOS 15, *) {} else if #available(macOS 14.4, *) {
                                ScreenshotSystemTranslateButton(source: text, automatic: translate)
                            }
                        }.frame(height: 30)
                    }.frame(maxWidth: .infinity)
                    if translate, #available(macOS 15, *) {
                        ScreenshotTranslationPane(source: $text, automatic: translate).frame(maxWidth: .infinity)
                    }
                }
                if !translate { EmptyView() } else if #available(macOS 14.4, *) {
                    Text(L10n.tr("screenshot.translate.local")).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(L10n.tr("screenshot.translate.requirement")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(18).background(skin.ground).tint(skin.accent)
    }
}

enum OCRResultWindow {
    private final class ResultPanel: NSPanel {
        var onFinish: (() -> Void)?
        var onReturn: (() -> Void)?
        override var canBecomeKey: Bool { true }
        func goBack() {
            onFinish = onReturn
            close()
        }
    }
    private static var open: [ResultPanel] = []
    private final class Delegate: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            guard let panel = notification.object as? ResultPanel else { return }
            OCRResultWindow.open.removeAll { $0 === panel }
            let completion = panel.onFinish
            panel.onFinish = nil; panel.onReturn = nil
            panel.contentView = nil
            completion?()
        }
    }
    private static let delegate = Delegate()

    @discardableResult static func show(_ result: OCRResult, thumbnail: NSImage, near frame: NSRect, translate: Bool = false,
                     onReturn: (() -> Void)? = nil, onFinish: (() -> Void)? = nil) -> NSPanel {
        NSApp.activate(ignoringOtherApps: true)
        let area = (NSScreen.screens.first { $0.frame.intersects(frame) } ?? NSScreen.main)?.visibleFrame ?? frame
        let size = CGSize(width: min(760, area.width - 24), height: min(454, area.height - 56))
        let panel = ResultPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = L10n.tr(translate ? "menu.screenshot.translate" : "screenshot.ocr.title")
        panel.level = .floating; panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = delegate; panel.onFinish = onFinish; panel.onReturn = onReturn
        let back: (() -> Void)? = onReturn == nil ? nil : { [weak panel] in panel?.goBack() }
        panel.contentView = NSHostingView(rootView: OCRResultView(result: result, thumbnail: thumbnail, translate: translate, back: back, close: { [weak panel] in panel?.close() }))
        panel.contentMinSize = CGSize(width: min(size.width, 660), height: min(size.height, 390))
        panel.setContentSize(size)
        let x = min(max(frame.midX - panel.frame.width / 2, area.minX + 12), area.maxX - panel.frame.width - 12)
        let y = min(max(frame.midY - panel.frame.height / 2, area.minY + 12), area.maxY - panel.frame.height - 12)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        open.append(panel)
        panel.makeKeyAndOrderFront(nil)
        return panel
    }
}
