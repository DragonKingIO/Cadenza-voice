import AppKit
import SwiftUI
import Observation

// Both mouse buttons open the same panel. Option-click keeps the native menu available.
// Actions and submenus share their source with the native menu.
struct StatusPanelLayout: Equatable {
    struct Row: Identifiable, Equatable {
        enum Kind: Equatable { case action, pick }
        /// The identifier of the menu item behind the row.
        let id: String
        let kind: Kind
        let title: String
        let value: String
        let symbol: String
        let enabled: Bool
    }
    var dictation: [Row] = []
    var screenshot: [Row] = []
    var device: [Row] = []
    /// Items shown outside the cards: the header switch, the hero card, the update notice and the bottom bar.
    var resolve: String?
    var record = false
    var update: Row?
    var settings: Row?
    var more: [String] = []

    /// What the arrow and Tab keys walk through, top to bottom; unavailable controls are skipped.
    func focusOrder(_ s: StatusMenuSnapshot) -> [String] {
        var out: [String] = []
        if !s.busy { out.append("pause") }
        if record && s.canRecord { out.append("record") }
        if resolve != nil { out.append("status") }
        out += (dictation + screenshot + device).filter(\.enabled).map(\.id)
        out += [update?.id, settings?.id].compactMap { $0 }
        if !more.isEmpty { out.append("more") }
        return out
    }

    static let symbols = ["engine": "waveform", "mic": "mic.fill", "translate": "character.bubble.fill",
                          "copy": "character.cursor.ibeam", "result.original": "text.alignleft",
                          "screenshot": "viewfinder", "screenshot.more": "square.stack.3d.up.fill",
                          "pins": "pin.fill", "hardware": "av.remote.fill"]

    init(menu: NSMenu) {
        var items: [String: NSMenuItem] = [:]
        for item in menu.items {
            if let id = item.identifier?.rawValue { items[id] = item }
        }
        func item(_ id: String) -> NSMenuItem? { items[id] }
        func row(_ id: String) -> Row? {
            guard let i = item(id) else { return nil }
            let pick = i.submenu != nil
            // An item with a right-aligned value carries it after a tab in its title; the row shows the two apart.
            return Row(id: id, kind: pick ? .pick : .action, title: i.title.components(separatedBy: "\t")[0], value: i.valueText ?? "", symbol: Self.symbols[id] ?? "circle", enabled: i.isEnabled)
        }
        dictation = ["engine", "mic", "translate", "copy", "result.original"].compactMap(row)
        screenshot = ["screenshot", "screenshot.more", "pins"].compactMap(row)
        device = ["hardware"].compactMap(row)
        if let s = item("status"), s.action != nil, s.isEnabled { resolve = "status" }
        record = item("record") != nil
        update = row("update")
        settings = row("settings")
        more = ["about", "quit"].filter { item($0) != nil }
    }

    /// Every menu item identifier a person can reach from the panel (submenus count with everything inside them).
    func reachable(in menu: NSMenu) -> Set<String> {
        var out = Set<String>()
        func walk(_ i: NSMenuItem) {
            if let id = i.identifier?.rawValue { out.insert(id) }
            i.submenu?.items.forEach(walk)
        }
        var ids = (dictation + screenshot + device).map(\.id) + more
        ids += [resolve, record ? "record" : nil, update?.id, settings?.id, "pause"].compactMap { $0 }
        for id in ids { if let i = menu.items.first(where: { $0.identifier?.rawValue == id }) { walk(i) } }
        return out
    }
}

/// What a key press means while the panel is open.
enum StatusPanelKey: Equatable {
    case close, settings, quit, next, previous, activate
    static func action(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> StatusPanelKey? {
        let held = flags.intersection([.command, .option, .control, .shift])
        if held.isEmpty {
            switch keyCode { case 53: return .close; case 125, 48: return .next; case 126: return .previous; case 36, 76, 49: return .activate; default: return nil }
        }
        if held == .shift, keyCode == 48 { return .previous }
        guard held == .command else { return nil }
        switch keyCode { case 43: return .settings; case 12: return .quit; default: return nil }
    }
    /// Taken even while another app holds the keyboard, as an open menu would. The rest only when the panel holds it.
    var global: Bool { self == .close || self == .settings || self == .quit }
}

@Observable
final class StatusPanelModel {
    var snapshot = StatusMenuSnapshot()
    var layout = StatusPanelLayout(menu: NSMenu())
    var battery: Int?
    var version = ""
    /// The control the keyboard is on; nil until an arrow or Tab is pressed.
    var focus: String?
    var copied = false
    /// A fixed height when the screen is too short for the whole panel.
    var scrollHeight: CGFloat?
    @ObservationIgnored var perform: (String) -> Void = { _ in }
    @ObservationIgnored var pick: (String) -> Void = { _ in }
    @ObservationIgnored var anchors: [String: StatusPanelAnchorBox] = [:]
}

final class StatusPanelAnchorBox { weak var view: NSView? }

/// Remembers where a pill is drawn, so that its menu opens right under it.
private struct StatusPanelAnchor: NSViewRepresentable {
    let id: String
    let model: StatusPanelModel
    func makeNSView(context: Context) -> NSView { let v = NSView(); register(v); return v }
    func updateNSView(_ view: NSView, context: Context) { register(view) }
    private func register(_ view: NSView) {
        let box = model.anchors[id] ?? StatusPanelAnchorBox(); box.view = view; model.anchors[id] = box
    }
}

private enum PanelColors {
    static func pair(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
    static let ground = pair(NSColor(srgbRed: 0.952, green: 0.949, blue: 0.938, alpha: 0.97),
                             NSColor(srgbRed: 0.109, green: 0.128, blue: 0.151, alpha: 0.98))
    static let card = pair(NSColor(srgbRed: 1, green: 0.995, blue: 0.977, alpha: 1),
                           NSColor(srgbRed: 0.173, green: 0.199, blue: 0.229, alpha: 1))
    static let pill = pair(NSColor(srgbRed: 0.29, green: 0.38, blue: 0.46, alpha: 0.10),
                           NSColor(srgbRed: 0.77, green: 0.85, blue: 0.95, alpha: 0.13))
    static let secondary = pair(NSColor(srgbRed: 0.32, green: 0.37, blue: 0.42, alpha: 1),
                                NSColor(srgbRed: 0.79, green: 0.84, blue: 0.90, alpha: 1))
    static let ready = pair(NSColor(srgbRed: 0.13, green: 0.57, blue: 0.35, alpha: 1),
                            NSColor(srgbRed: 0.44, green: 0.84, blue: 0.64, alpha: 1))
}

private struct PanelSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        shape.fill(PanelColors.card)
            .overlay(shape.fill(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.06 : 0.16), .clear], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(contrast == .increased ? Color.primary.opacity(0.5) : .clear, lineWidth: 1))
            .shadow(color: .black.opacity(scheme == .dark ? 0.18 : 0.075), radius: 4, y: 2)
    }
}

struct StatusPanelView: View {
    static let width: CGFloat = 348
    static let headerHeight: CGFloat = 62
    static let footerHeight: CGFloat = 46
    @Bindable var model: StatusPanelModel
    private var s: StatusMenuSnapshot { model.snapshot }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: Self.headerHeight)
            if let height = model.scrollHeight {
                ScrollViewReader { proxy in
                    ScrollView { content }.frame(height: height)
                        .onChange(of: model.focus) { _, id in
                            guard let id, id != "pause", id != "settings", id != "more" else { return }
                            proxy.scrollTo(id, anchor: nil)
                        }
                }
            } else { content }
            bottom.frame(height: Self.footerHeight)
        }
        .frame(width: Self.width)
        .background(PanelColors.ground)
        .focusEffectDisabled()
    }

    // MARK: Header

    private var dot: Color {
        switch s.phase {
        case .idle: return PanelColors.ready
        case .recording, .previousError: return .red
        case .recognizing: return .accentColor
        case .paused: return .gray
        case .issue: return .orange
        }
    }

    private var stateWords: String {
        switch s.phase {
        case .idle: return L10n.tr("menu.state.ready")
        case .recording: return L10n.tr("menu.state.recording")
        case .recognizing: return L10n.tr("menu.recognizing")
        case .paused: return L10n.tr("panel.state.paused")
        case .previousError: return L10n.tr("panel.state.error")
        case .issue: return L10n.tr("panel.state.attention")
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            SettingsGlyph(symbol: "waveform", size: 39)
            VStack(alignment: .leading, spacing: 2) {
                Text(Brand.name).font(.system(size: 16, weight: .bold))
                HStack(spacing: 5) {
                    Circle().fill(dot).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(stateWords)
                    if let battery = model.battery {
                        Text("·")
                        Image(systemName: battery > 60 ? "battery.75percent" : battery > 25 ? "battery.50percent" : "battery.25percent")
                        Text("\(battery)%").monospacedDigit()
                    }
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(PanelColors.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(stateWords + (model.battery.map { " · " + L10n.format("panel.battery", String($0)) } ?? ""))
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { s.phase != .paused }, set: { _ in model.perform("pause") }))
                .toggleStyle(PanelSwitchStyle()).labelsHidden().disabled(s.busy)
                .help(L10n.tr(s.phase == .paused ? "menu.resume" : "menu.pause"))
                .accessibilityLabel(L10n.tr("panel.enabled"))
                .modifier(PanelFocusRing(on: model.focus == "pause", radius: 11))
        }
        .padding(.horizontal, 17)
    }

    // MARK: Content

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            hero
            section(L10n.tr("menu.section.dictation"), rows: model.layout.dictation)
            section(L10n.tr("menu.section.screenshot"), rows: model.layout.screenshot)
            if !model.layout.device.isEmpty { card(model.layout.device).padding(.top, 2) }
            if let update = model.layout.update {
                Button { model.perform(update.id) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text(update.title).fontWeight(.semibold)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12.5)).foregroundStyle(Color.accentColor).padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }.buttonStyle(PanelPressStyle()).modifier(PanelFocusRing(on: model.focus == update.id, radius: 11)).id(update.id)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
    }

    private var engineName: String {
        if s.engine.hasPrefix("local:"), let entry = LocalModelCatalog.builtin.first(where: { "local:" + $0.id == s.engine }) {
            return entry.conciseName
        }
        return s.engines.first { $0.value == s.engine && !$0.header }?.title ?? L10n.tr("menu.unavailable")
    }
    private var microphoneName: String { s.microphones.first { $0.value == s.microphone }?.title ?? L10n.tr("menu.unavailable") }

    private var hero: some View {
        HStack(spacing: 13) {
            Button { model.perform("record") } label: {
                ZStack {
                    Circle().fill(s.recording ? Color.red : PanelColors.card)
                        .shadow(color: .black.opacity(0.17), radius: 3, y: 2)
                    if case .recognizing = s.phase { ProgressView().controlSize(.small) }
                    else if s.recording {
                        Image(systemName: "stop.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    } else {
                        SettingsGlyph(symbol: "mic.fill", size: 46)
                    }
                }
                .frame(width: 54, height: 54).contentShape(Circle())
                .opacity(s.canRecord || s.phase == .recognizing ? 1 : 0.55)
            }
            .buttonStyle(PanelPressStyle()).disabled(!s.canRecord)
            .modifier(PanelFocusRing(on: model.focus == "record", radius: 27))
            .accessibilityLabel(s.recording ? L10n.tr("panel.stop") : L10n.tr("menu.start"))
            .accessibilityHint(L10n.format("panel.using", engineName, microphoneName))
            .id("record")
            VStack(alignment: .leading, spacing: 6) { heroText }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .background(PanelSurface())
    }

    @ViewBuilder private var heroText: some View {
        switch s.phase {
        case .idle:
            let manual = s.shortcut.isEmpty && s.toggleShortcut.isEmpty
            if manual { Text(L10n.tr("panel.hero.manual")).font(.system(size: 14, weight: .bold)).fixedSize(horizontal: false, vertical: true) } else { shortcutTitle }
            Text(L10n.tr(manual ? "panel.hero.noshortcut" : "panel.hero.click")).font(.system(size: 12, weight: .medium)).foregroundStyle(PanelColors.secondary).fixedSize(horizontal: false, vertical: true)
        case .recording(let seconds):
            Text(L10n.tr("menu.state.recording") + "  " + String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
            Text(L10n.tr("panel.hero.recording")).font(.system(size: 12, weight: .medium)).foregroundStyle(PanelColors.secondary).fixedSize(horizontal: false, vertical: true)
        case .recognizing:
            Text(L10n.tr("menu.recognizing")).font(.system(size: 14, weight: .semibold))
        case .paused:
            Text(L10n.tr("menu.paused")).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Button(L10n.tr("menu.resume")) { model.perform("pause") }.buttonStyle(PanelPillStyle())
        case .issue, .previousError:
            let parts = StatusMenuHeaderView.split(s)
            Text(parts.state).font(.system(size: 14, weight: .bold)).fixedSize(horizontal: false, vertical: true)
            if model.layout.resolve != nil {
                Button(parts.detail.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? L10n.tr("ready.action")) { model.perform("status") }.buttonStyle(PanelPillStyle(tint: .orange))
                    .modifier(PanelFocusRing(on: model.focus == "status", radius: 12)).id("status")
            }
        }
    }

    /// "Hold [Left Option] to speak", the keys as caps.
    private var shortcutTitle: some View {
        let keys = [s.shortcut, s.toggleShortcut].filter { !$0.isEmpty }
        let format = !s.shortcut.isEmpty && !s.toggleShortcut.isEmpty ? "menu.hint.both" : !s.toggleShortcut.isEmpty ? "menu.hint.toggle" : !s.shortcut.isEmpty ? "menu.hint.hold" : "menu.hint.manual"
        let pieces = L10n.tr(format).components(separatedBy: "%@")
        var parts: [(String, Bool)] = []
        for (i, piece) in pieces.enumerated() {
            let text = piece.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { parts.append((text, false)) }
            if i < pieces.count - 1, i < keys.count { parts.append((keys[i], true)) }
        }
        return PanelFlow(spacing: 4) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                if part.1 { PanelKeycap(text: part.0) } else { Text(part.0).font(.system(size: 14, weight: .bold)) }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(parts.map(\.0).joined(separator: " "))
    }

    private func section(_ title: String, rows: [StatusPanelLayout.Row]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 12, weight: .bold)).foregroundStyle(PanelColors.secondary).padding(.horizontal, 8).padding(.top, 2).accessibilityAddTraits(.isHeader)
            card(rows)
        }
    }

    private func card(_ rows: [StatusPanelLayout.Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in rowView(row).id(row.id) }
        }
        .padding(4)
        .background(PanelSurface())
    }

    private func rowView(_ row: StatusPanelLayout.Row) -> some View {
        Button { if row.kind == .pick { model.pick(row.id) } else { model.perform(row.id) } } label: {
            HStack(spacing: 10) {
                SettingsGlyph(symbol: row.symbol, size: 25)
                Text(row.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 6)
                trailing(row)
            }
            .padding(.horizontal, 8).frame(height: 35).contentShape(Rectangle())
            .opacity(row.enabled ? 1 : 0.52)
            .background(model.focus == row.id ? Color.accentColor.opacity(0.19) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(PanelRowStyle()).disabled(!row.enabled)
        .accessibilityLabel(row.value.isEmpty ? row.title : row.title + ", " + row.value)
    }

    @ViewBuilder private func trailing(_ row: StatusPanelLayout.Row) -> some View {
        switch row.id {
        case "engine", "mic", "translate":
            pill(row.id == "engine" && s.engine.hasPrefix("local:") ? engineName : row.value, id: row.id, symbol: "chevron.up.chevron.down")
        case "screenshot.more", "pins":
            pill("", id: row.id, symbol: "chevron.down")
        case "copy":
            Text(L10n.tr(model.copied ? "panel.copied" : "panel.copy")).font(.system(size: 11.5, weight: .medium)).lineLimit(1).fixedSize().padding(.horizontal, 10).padding(.vertical, 3.5).background(PanelColors.pill, in: Capsule())
        case "screenshot":
            if !row.value.isEmpty { PanelKeycap(text: row.value) }
            chevron
        case "hardware":
            Text(row.value).font(.system(size: 12, weight: .medium)).foregroundStyle(PanelColors.secondary).lineLimit(1)
            chevron
        default:
            chevron
        }
    }

    private var chevron: some View { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary) }

    private func pill(_ text: String, id: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            if !text.isEmpty { Text(text).lineLimit(1).truncationMode(.middle) }
            Image(systemName: symbol).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.secondary)
        }
        .font(.system(size: 11.5, weight: .medium))
        .padding(.horizontal, 9).frame(height: 22)
        .background(PanelColors.pill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .background(StatusPanelAnchor(id: id, model: model))
        .frame(maxWidth: 170, alignment: .trailing)
    }

    // MARK: Bottom bar

    private var bottom: some View {
        HStack(spacing: 10) {
            if let settings = model.layout.settings {
                Button { model.perform(settings.id) } label: {
                    HStack(spacing: 6) {
                        SettingsGlyph(symbol: "gearshape.fill", size: 23)
                        Text(settings.title)
                        Text("⌘,").foregroundStyle(PanelColors.secondary)
                    }.font(.system(size: 12.5, weight: .semibold)).padding(.horizontal, 5).frame(height: 30).contentShape(Rectangle())
                }.buttonStyle(PanelPressStyle()).accessibilityLabel(settings.title).modifier(PanelFocusRing(on: model.focus == "settings", radius: 7))
            }
            Spacer(minLength: 0)
            Text(model.version).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(PanelColors.secondary)
            Button { model.pick("more") } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 30, height: 24)
                    .background(PanelColors.pill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .background(StatusPanelAnchor(id: "more", model: model))
            }.buttonStyle(PanelPressStyle()).accessibilityLabel(L10n.tr("panel.more")).modifier(PanelFocusRing(on: model.focus == "more", radius: 7))
        }
        .padding(.horizontal, 14)
    }
}

private struct PanelFocusRing: ViewModifier {
    let on: Bool
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Color.accentColor, lineWidth: on ? 2 : 0).padding(-2).allowsHitTesting(false))
    }
}

/// A switch drawn here: the system one greys out in a window that does not hold the keyboard, which this one usually does not.
private struct PanelSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Knob(configuration: configuration) }
    private struct Knob: View {
        let configuration: ToggleStyle.Configuration
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                Capsule().fill(configuration.isOn ? Color.accentColor : Color.primary.opacity(0.18))
                    .frame(width: 34, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(Color.white).padding(2).shadow(color: .black.opacity(0.25), radius: 1, y: 0.5) }
                    .opacity(enabled ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(L10n.tr(configuration.isOn ? "panel.on" : "panel.off"))
        }
    }
}

private struct PanelKeycap: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11.5, weight: .bold, design: .rounded)).lineLimit(1).fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(PanelColors.card, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .shadow(color: .black.opacity(0.19), radius: 1, y: 1.5)
    }
}

/// Words and key caps on as many lines as they need.
private struct PanelFlow: Layout {
    var spacing: CGFloat = 4
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [[(Int, CGSize)]] {
        var out: [[(Int, CGSize)]] = [[]]; var x: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { out.append([]); x = 0 }
            out[out.count - 1].append((i, size)); x += size.width + spacing
        }
        return out
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = rows(proposal.width ?? .infinity, subviews)
        let height = lines.reduce(0) { $0 + ($1.map(\.1.height).max() ?? 0) } + CGFloat(max(0, lines.count - 1)) * spacing
        let width = lines.map { $0.reduce(0) { $0 + $1.1.width + spacing } - spacing }.max() ?? 0
        return CGSize(width: proposal.width.map { min($0, max(0, width)) } ?? width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in rows(bounds.width, subviews) {
            let height = line.map(\.1.height).max() ?? 0; var x = bounds.minX
            for (i, size) in line { subviews[i].place(at: CGPoint(x: x, y: y + (height - size.height) / 2), proposal: ProposedViewSize(size)); x += size.width + spacing }
            y += height + spacing
        }
    }
}

private struct PanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Hovering(configuration: configuration) }
    private struct Hovering: View {
        let configuration: ButtonStyle.Configuration
        @State private var inside = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label.background(Color.primary.opacity(enabled ? (configuration.isPressed ? 0.11 : inside ? 0.06 : 0) : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous)).onHover { inside = $0 }
        }
    }
}

private struct PanelPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.6 : 1) }
}

private struct PanelPillStyle: ButtonStyle {
    var tint: Color = .accentColor
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11.5, weight: .semibold)).foregroundStyle(tint)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(tint.opacity(configuration.isPressed ? 0.24 : 0.14), in: Capsule())
    }
}

/// The window of the panel. It never activates the app, and takes the keyboard only when asked to (see `wantsKeyboard`).
final class StatusPanelWindow: NSPanel {
    var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    var onCancel: (() -> Void)?
}

private final class StatusPanelHost: NSHostingView<StatusPanelView> {
    /// The panel is usually not the key window; its controls must act on the first click all the same.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Esc, ⌘, and ⌘Q while the panel does not hold the keyboard, as an open menu would take them.
private final class StatusPanelKeyTap {
    private var tap: CFMachPort?, source: CFRunLoopSource?
    private let handle: (StatusPanelKey) -> Void
    init(handle: @escaping (StatusPanelKey) -> Void) { self.handle = handle }
    func start() {
        guard tap == nil, !TCC.isolated, TCC.axTrusted() else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue), callback: { _, type, event, info in
            guard let info, type == .keyDown, let key = NSEvent(cgEvent: event), let action = StatusPanelKey.action(keyCode: key.keyCode, flags: key.modifierFlags), action.global else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<StatusPanelKeyTap>.fromOpaque(info).takeUnretainedValue()
            DispatchQueue.main.async { [weak owner] in owner?.handle(action) }
            return nil
        }, userInfo: context) else { return }
        tap = made
        let s = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, made, 0)!; source = s
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes); CGEvent.tapEnable(tap: made, enable: true)
    }
    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil
    }
    deinit { stop() }
}

/// Owns the panel: opening it under the menu bar icon, running its rows through the menu, and closing it.
final class StatusPanelController: NSObject {
    let model = StatusPanelModel()
    /// The menu whose items the rows run. Kept up to date by the owner.
    private let menu: NSMenu
    private(set) var window: StatusPanelWindow?
    /// Where dictated text should go: the focus when the panel was opened.
    private(set) var target: FocusIdentity?
    var captureTarget: () -> FocusIdentity? = { FocusProbe.snapshot() }
    var onClose: () -> Void = {}
    /// Ends a running dictation. With the panel closed the shortcut listener sees Escape and does this; the open panel takes
    /// the key itself, so that it never reaches the listener, and has to do it instead (see `escapeCancels`).
    var cancelDictation: () -> Void = {}
    /// After a row that leaves the panel open: the owner rebuilds the menu so that the panel shows the new state.
    var refresh: () -> Void = {}
    /// Seconds of the running dictation, for the clock in the panel.
    var recordingSeconds: () -> Int? = { nil }
    /// Runs a menu item; tests substitute their own.
    var send: (NSMenuItem) -> Void = { item in if let action = item.action { NSApp.sendAction(action, to: item.target, from: item) } }
    /// Shows a menu under a pill; tests substitute their own.
    var present: (NSMenu, NSView?) -> Void = { menu, view in
        if let view, view.window != nil { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 4 : -4), in: view) }
        else { menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
    }
    private weak var anchor: NSView?
    private var monitors: [Any] = []
    private var activation: NSObjectProtocol?
    private var spaces: NSObjectProtocol?
    private var keys: StatusPanelKeyTap?
    private var picking = false
    /// What the height depends on; the window is measured again only when this changes.
    private var shape = ""
    private var naturalHeight: CGFloat = 0
    private var language = ""
    private var pending: (snapshot: StatusMenuSnapshot, battery: Int?)?
    private(set) var measured = 0
    private(set) var published = 0
    var clockRunning: Bool { clock?.isValid == true }
    /// What each item of the popped-up menu did before it was routed through the panel.
    private var routes: [ObjectIdentifier: (target: AnyObject?, action: Selector)] = [:]
    /// Gives the window server a moment to take the panel off the screen before a capture starts; tests run it at once.
    var afterLeaving: (@escaping () -> Void) -> Void = { work in DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work) }
    private var clock: Timer?
    private var anchorFrame = NSRect.zero
    private var top = NSPoint.zero
    private var maxHeight: CGFloat = 900

    init(menu: NSMenu) {
        self.menu = menu
        super.init()
        model.perform = { [weak self] in self?.perform($0) }
        model.pick = { [weak self] in self?.pick($0) }
    }

    var isShown: Bool { window?.isVisible == true }

    /// "v1.3.7 (15)": the build number tells two installs of one version apart.
    static func versionLabel(_ info: [String: Any]) -> String {
        guard let short = info["CFBundleShortVersionString"] as? String, !short.isEmpty else { return "" }
        let build = info["CFBundleVersion"] as? String ?? ""
        return "v" + short + (build.isEmpty ? "" : " (\(build))")
    }

    /// Only an Option click on the menu bar icon asks for the classic menu. A right click and a Control click open the same panel as a
    /// plain click: two different contents behind one icon looked like a mistake.
    static func wantsClassicMenu(type: NSEvent.EventType, flags: NSEvent.ModifierFlags) -> Bool {
        switch type {
        case .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp: return flags.contains(.option)
        default: return false
        }
    }

    /// The keyboard goes to the panel only when it was opened without the mouse, with VoiceOver on, or when nothing could be
    /// typed anywhere anyway (no Accessibility grant). Never while a dictation is running: taking the keyboard then would
    /// look like a change of focus and keep the text from being inserted.
    static func wantsKeyboard(sessionActive: Bool, byKeyboard: Bool, voiceOver: Bool, accessibility: Bool) -> Bool {
        !sessionActive && (byKeyboard || voiceOver || !accessibility)
    }

    /// While closed, coalesce menu changes without walking its items or touching SwiftUI.
    func update(_ snapshot: StatusMenuSnapshot, battery: Int?) {
        pending = (snapshot, battery)
        guard isShown else { return }
        prepareForDisplay()
        syncClock()
    }

    /// Also used by the offscreen renderer, which does not order a panel on screen.
    func prepareForDisplay() {
        guard let pending else { return }
        self.pending = nil
        let s = pending.snapshot, old = model.snapshot
        let layout = StatusPanelLayout(menu: menu)
        let rowsChanged = layout != model.layout
        let changedLanguage = language != L10n.language
        // The row layout already includes the names of the selected devices and engine.
        // The native menu owns all other choices and is copied at the time a submenu opens.
        let changed = rowsChanged || changedLanguage || s.phase != old.phase || s.busy != old.busy
            || s.shortcut != old.shortcut || s.toggleShortcut != old.toggleShortcut
            || s.engine != old.engine || s.microphone != old.microphone
        guard changed || model.battery != pending.battery else { return }
        published += 1
        if rowsChanged { model.layout = layout }
        if changed { model.snapshot = s }
        if model.battery != pending.battery { model.battery = pending.battery }
        language = L10n.language
        if isShown, shape != Self.shape(model) { fit() }
    }

    private static func shape(_ model: StatusPanelModel) -> String {
        let s = model.snapshot, l = model.layout
        let state: String
        switch s.phase { case .recording: state = "recording"; default: state = s.header }
        let rows = (l.dictation + l.screenshot + l.device).map(\.id) + [l.resolve ?? "", l.update?.title ?? ""]
        return ([state, s.shortcut, s.toggleShortcut, L10n.language] + rows).joined(separator: "|")
    }

    func show(under button: NSView?, screenFrame: NSRect, buttonFrame: NSRect, keyboard: Bool) {
        prepareForDisplay()
        let window = self.window ?? makeWindow()
        self.window = window
        anchor = button
        anchorFrame = buttonFrame
        if model.focus != nil { model.focus = nil }
        if model.copied { model.copied = false }
        top = NSPoint(x: min(max(buttonFrame.midX - StatusPanelView.width / 2, screenFrame.minX + 8), screenFrame.maxX - StatusPanelView.width - 8), y: min(buttonFrame.minY - 5, screenFrame.maxY - 5))
        maxHeight = max(240, top.y - screenFrame.minY - 8)
        fit()
        window.acceptsKeyboard = false
        window.orderFrontRegardless()
        // The target is read before the panel can take the keyboard.
        target = captureTarget()
        if keyboard { window.acceptsKeyboard = true; window.makeKeyAndOrderFront(nil) }
        watch(keyboard: keyboard)
        syncClock()
    }

    /// No wakeups while idle, recognizing or hidden. Reopening never adds another timer.
    private func syncClock() {
        guard isShown, model.snapshot.recording else {
            clock?.invalidate()
            clock = nil
            return
        }
        guard clock == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self, self.isShown else { timer.invalidate(); return }
            self.tick()
        }
        timer.tolerance = 0.08
        clock = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func tick() {
        guard isShown, case .recording(let previous) = model.snapshot.phase,
              let seconds = recordingSeconds(), seconds != previous else { return }
        model.snapshot.phase = .recording(seconds)
    }

    func close() {
        clock?.invalidate(); clock = nil
        guard let window, window.isVisible else { return }
        unwatch()
        window.orderOut(nil)
        window.acceptsKeyboard = false
        onClose()
    }

    /// A dictation is starting from a shortcut. If the panel holds the keyboard it gets out of the way and hands over the
    /// target it saw; otherwise it stays and nothing changes.
    func yieldToDictation() -> FocusIdentity? {
        guard isShown, window?.isKeyWindow == true || window?.acceptsKeyboard == true else { return nil }
        let seen = target
        close()
        return seen
    }

    func perform(_ id: String) {
        guard let item = menu.items.first(where: { $0.identifier?.rawValue == id }), item.isEnabled, item.action != nil else { return }
        // The pause switch stays open to show its new state; everything else gets the panel out of the way first.
        let stays = id == "pause" || id == "copy"
        run(item, staying: stays, capture: id == "screenshot")
        if id == "copy" { model.copied = true }
    }

    private func run(_ item: NSMenuItem, staying: Bool, capture: Bool) {
        if staying { send(item); refresh(); return }
        close()
        if capture { afterLeaving { [send] in send(item) } } else { send(item) }
    }

    /// Choosing an engine, a microphone or a language keeps the panel open; anything else leaves it before it runs.
    static let choosing: Set<String> = ["selectEngine:", "selectMicrophone:", "selectTranslate:"]

    private func route(_ menu: NSMenu) {
        for item in menu.items {
            if let sub = item.submenu { route(sub); continue }
            guard let action = item.action else { continue }
            routes[ObjectIdentifier(item)] = (item.target, action)
            item.target = self; item.action = #selector(chosen(_:))
        }
    }

    @objc func chosen(_ item: NSMenuItem) {
        guard let route = routes[ObjectIdentifier(item)] else { return }
        item.target = route.target; item.action = route.action
        let name = NSStringFromSelector(route.action)
        run(item, staying: Self.choosing.contains(name), capture: name.localizedCaseInsensitiveContains("screenshot") || name == "startDirectOCR")
    }

    /// A copy of a submenu (or of the About and Quit items), so that titles, ticks, availability and actions are the menu's own.
    func choices(_ id: String) -> NSMenu? {
        if id == "more" {
            let out = NSMenu(); out.autoenablesItems = false
            for part in ["about", "quit"] { if let item = menu.items.first(where: { $0.identifier?.rawValue == part }), let copy = item.copy() as? NSMenuItem { copy.view = nil; out.addItem(copy) } }
            return out.items.isEmpty ? nil : out
        }
        guard let sub = menu.items.first(where: { $0.identifier?.rawValue == id })?.submenu, let copy = sub.copy() as? NSMenu else { return nil }
        copy.autoenablesItems = false
        return copy
    }

    func pick(_ id: String) {
        guard let choices = choices(id) else { return }
        routes = [:]; route(choices)
        picking = true
        keys?.stop() // Esc belongs to the open menu
        present(choices, model.anchors[id]?.view)
        picking = false
        if isShown { keys?.start() }
    }

    /// Makes Escape in the open panel end the dictation of `pipeline`, recording or recognizing.
    func escapeCancels(_ pipeline: VoicePipeline) {
        cancelDictation = { [weak pipeline] in pipeline?.forceEnd(reason: L10n.tr("ui.4460c389c8a2")) }
    }

    @discardableResult func handle(_ key: StatusPanelKey) -> Bool {
        switch key {
        case .close: cancelDictation(); close()
        case .settings: perform("settings")
        case .quit: perform("quit")
        case .next, .previous:
            let order = model.layout.focusOrder(model.snapshot)
            guard !order.isEmpty else { return false }
            let step = key == .next ? 1 : -1
            let at = model.focus.flatMap { order.firstIndex(of: $0) } ?? (key == .next ? -1 : 0)
            model.focus = order[(at + step + order.count) % order.count]
        case .activate:
            guard let id = model.focus, model.layout.focusOrder(model.snapshot).contains(id) else { return false }
            if id == "more" || (model.layout.dictation + model.layout.screenshot).contains(where: { $0.id == id && $0.kind == .pick }) { pick(id) } else { perform(id) }
        }
        return true
    }

    /// A key press that reached this app. Closing, settings and quit are the panel's wherever the press was headed, as with
    /// an open menu; moving and pressing are its own only in its own window, so that Tab, Space and Return stay in Settings.
    func monitored(_ key: StatusPanelKey, in eventWindow: NSWindow?) -> Bool {
        guard key.global || (eventWindow != nil && eventWindow === window) else { return false }
        return handle(key)
    }

    /// A click somewhere. Clicks in the panel, in a menu it popped up, or on its own icon do not close it.
    func clicked(in clickedWindow: NSWindow?, at point: NSPoint = NSEvent.mouseLocation) {
        guard isShown, !picking, clickedWindow !== window, clickedWindow == nil || clickedWindow !== anchor?.window else { return }
        // The menu bar may deliver a click on our own icon as somebody else's; the icon's own action closes the panel.
        guard anchorFrame.isEmpty || !anchorFrame.contains(point) else { return }
        close()
    }

    private func makeWindow() -> StatusPanelWindow {
        let w = StatusPanelWindow(contentRect: NSRect(x: 0, y: 0, width: StatusPanelView.width, height: 400), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.level = .popUpMenu; w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = true
        w.hidesOnDeactivate = false; w.becomesKeyOnlyIfNeeded = false; w.animationBehavior = .none
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        w.title = Brand.name
        w.setAccessibilityLabel(Brand.name)
        w.onCancel = { [weak self] in self?.handle(.close) }
        let effect = NSVisualEffectView(); effect.material = .popover; effect.blendingMode = .behindWindow; effect.state = .active
        // The rounded shape comes from the material's own mask, not from a clipped layer: a clipped layer leaves a light ring of unmasked
        // blur along the rounded bottom corners, and the shadow then follows the rectangle instead of the panel.
        let radius: CGFloat = 14
        let mask = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
            NSColor.black.setFill(); NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill(); return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius); mask.resizingMode = .stretch
        effect.maskImage = mask
        let host = StatusPanelHost(rootView: StatusPanelView(model: model))
        host.sizingOptions = [] // sized by `fit`, which keeps the top edge under the icon
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([host.leadingAnchor.constraint(equalTo: effect.leadingAnchor), host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                                     host.topAnchor.constraint(equalTo: effect.topAnchor), host.bottomAnchor.constraint(equalTo: effect.bottomAnchor)])
        w.contentView = effect
        return w
    }

    /// Sizes the window to its content, keeping the top edge under the icon; scrolls on a short screen.
    private func fit() {
        guard let window else { return }
        let signature = Self.shape(model)
        if shape != signature || naturalHeight <= 0 {
            let measure = NSHostingView(rootView: StatusPanelView(model: Self.measuringCopy(of: model)))
            naturalHeight = ceil(measure.fittingSize.height)
            shape = signature
            measured += 1
        }
        let height = min(naturalHeight, maxHeight)
        let chrome = StatusPanelView.headerHeight + StatusPanelView.footerHeight
        let viewport: CGFloat? = naturalHeight > maxHeight ? max(1, height - chrome) : nil
        if model.scrollHeight != viewport { model.scrollHeight = viewport }
        let frame = NSRect(x: top.x, y: top.y - height, width: StatusPanelView.width, height: height)
        if window.frame != frame {
            window.setFrame(frame, display: true)
            window.invalidateShadow()
        }
    }

    private static func measuringCopy(of model: StatusPanelModel) -> StatusPanelModel {
        let copy = StatusPanelModel()
        copy.snapshot = model.snapshot; copy.layout = model.layout; copy.battery = model.battery; copy.version = model.version
        return copy
    }

    private func watch(keyboard: Bool) {
        unwatch()
        guard !QuietWindows.wanted else { return }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in self?.clicked(in: nil) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in self?.clicked(in: event.window); return event }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, !self.picking, let key = StatusPanelKey.action(keyCode: event.keyCode, flags: event.modifierFlags) else { return event }
            return self.monitored(key, in: event.window) ? nil : event
        }) { monitors.append(m) }
        spaces = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.close() }
        activation = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let other = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if other?.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.close() }
        }
        if !keyboard { keys = StatusPanelKeyTap { [weak self] in self?.handle($0) }; keys?.start() }
    }

    private func unwatch() {
        monitors.forEach { NSEvent.removeMonitor($0) }; monitors = []
        for observer in [activation, spaces].compactMap({ $0 }) { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        activation = nil; spaces = nil
        keys?.stop(); keys = nil
    }
}
