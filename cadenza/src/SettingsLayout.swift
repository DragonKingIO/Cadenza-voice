import SwiftUI

// Shared building blocks of the settings window: one row style (label on the left, control on the right, an optional
// grey caption under the label), neutral popups, and the grouped sidebar. Semantic colours only, so light and dark
// follow the system.

/// The label side of a settings row: an optional rounded-square symbol badge (as in System Settings), a title, and an
/// optional explanation under it.
struct SettingLabel: View {
    let title: String
    var caption: String?
    var symbol: String?
    var tint: Color
    init(_ title: String, caption: String? = nil, symbol: String? = nil, tint: Color = .accentColor) {
        self.title = title; self.caption = caption; self.symbol = symbol; self.tint = tint
    }
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if let symbol { RowIcon(symbol: symbol, tint: tint) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let caption, !caption.isEmpty {
                    Text(caption).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// The symbol badge that leads a key row: a white glyph on a softly graded rounded square.
struct RowIcon: View {
    let symbol: String
    var tint: Color = .accentColor
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(0.82), tint], startPoint: .top, endPoint: .bottom))
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// Spacing and widths shared by every page.
enum SettingsMetrics {
    /// The widest the page content grows; wider windows centre it.
    static let maxContentWidth: CGFloat = 720
    static let pageMargin: CGFloat = 28
    static let corner: CGFloat = 12
    static func horizontalMargin(for width: CGFloat) -> CGFloat { max(pageMargin, (width - maxContentWidth) / 2) }
}

/// The page the detail column is showing; `SettingsPage` reads it to draw the page header.
private struct SettingsPageTabKey: EnvironmentKey { static let defaultValue: MainTab? = nil }
extension EnvironmentValues {
    var settingsPageTab: MainTab? {
        get { self[SettingsPageTabKey.self] }
        set { self[SettingsPageTabKey.self] = newValue }
    }
}

/// Every page starts the same way: the page symbol, a large title and one line on what the page is for.
struct PageHeader<Trailing: View>: View {
    let tab: MainTab
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            RowIcon(symbol: tab.icon, tint: tab.tint, size: 42)
                .shadow(color: tab.tint.opacity(0.28), radius: 6, y: 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(tab.title).font(.system(size: 22, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(tab.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}
extension PageHeader where Trailing == EmptyView {
    init(tab: MainTab) { self.tab = tab; self.trailing = EmptyView() }
}

/// An inline banner for a warning, an error or a note, with a clear way out.
struct Callout: View {
    enum Kind { case info, warning, error, success }
    let kind: Kind
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?
    init(_ kind: Kind, _ text: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.kind = kind; self.text = text; self.actionTitle = actionTitle; self.action = action
    }
    private var tint: Color {
        switch kind { case .info: .accentColor; case .warning: .orange; case .error: .red; case .success: .green }
    }
    private var symbol: String {
        switch kind { case .info: "info.circle.fill"; case .warning: "exclamationmark.triangle.fill"; case .error: "xmark.octagon.fill"; case .success: "checkmark.circle.fill" }
    }
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint).accessibilityHidden(true)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action).controlSize(.small)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(tint.opacity(0.22), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}

/// A section footer: short text as is; a long explanation folds into "Learn more" so pages do not turn into walls of text.
struct FooterNote: View {
    let text: String
    @State private var expanded = false
    init(_ text: String) { self.text = text }
    private var long: Bool {
        let cjk = text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        return text.count > (cjk ? 90 : 200)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(text).font(.footnote).foregroundStyle(.secondary)
                .lineLimit(long && !expanded ? 2 : nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if long {
                Button(L10n.tr(expanded ? "settings.showLess" : "settings.learnMore")) {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                }
                .buttonStyle(.link).font(.footnote.weight(.medium))
            }
        }
    }
}

/// A key or shortcut as a raised key cap.
struct KeyCap: View {
    let text: String
    var size: CGFloat = 12
    init(_ text: String, size: CGFloat = 12) { self.text = text; self.size = size }
    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .medium, design: .rounded))
            .padding(.horizontal, size * 0.6).padding(.vertical, size * 0.22)
            .background(
                RoundedRectangle(cornerRadius: size * 0.42, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.12), radius: 0, y: 1)
            )
            .overlay(RoundedRectangle(cornerRadius: size * 0.42, style: .continuous).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            .fixedSize()
    }
}

/// A sentence whose %@ placeholders are shown as key caps: "Hold [Left ⌥ Option] to speak".
struct KeyHint: View {
    let format: String
    let keys: [String]
    var size: CGFloat = 12
    var body: some View {
        let pieces = format.components(separatedBy: "%@")
        HStack(spacing: 5) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { index, piece in
                let text = piece.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { Text(text).foregroundStyle(.secondary) }
                if index < pieces.count - 1, index < keys.count { KeyCap(keys[index], size: size) }
            }
        }
        .font(.system(size: size + 1))
    }
}

/// A quiet capsule for the engine and similar facts.
struct InfoPill: View {
    let text: String
    var symbol: String?
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9).padding(.vertical, 3.5)
        .background(.quaternary.opacity(0.7), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
    }
}

/// The page container: a grouped form with the page header, a comfortable reading width centred on wide windows.
struct SettingsPage<Content: View>: View {
    @Environment(\.settingsPageTab) private var tab
    @ViewBuilder var content: Content
    var body: some View {
        GeometryReader { geometry in
            Form {
                if let tab {
                    Section {
                        PageHeader(tab: tab)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowSeparator(.hidden)
                    }
                }
                content
            }
            .formStyle(.grouped)
            .contentMargins(.horizontal, SettingsMetrics.horizontalMargin(for: geometry.size.width), for: .scrollContent)
            .contentMargins(.top, 6, for: .scrollContent)
            .focusEffectDisabled()
        }
    }
}

extension View {
    /// Pop-up menus in the neutral system style: no accent-coloured text.
    func neutralMenu() -> some View { pickerStyle(.menu).tint(.secondary) }
}

// MARK: - Sidebar groups

/// The sidebar sections. Every `MainTab` belongs to exactly one.
enum MainTabGroup: String, CaseIterable, Identifiable {
    case everyday, ai, devices, advanced
    var id: String { rawValue }
    var title: String { L10n.tr("sidebar.group." + rawValue) }
    var tint: Color {
        switch self {
        case .everyday: .blue
        case .ai: .purple
        case .devices: .gray
        case .advanced: .orange
        }
    }
    var tabs: [MainTab] {
        switch self {
        case .everyday: [.input, .engines, .shortcuts, .vocabulary]
        case .ai: [.aiModels, .translate, .ocr]
        case .devices: [.hardware, .general, .privacy, .about]
        case .advanced: [.developer]
        }
    }
}

struct MainTabSection: Identifiable {
    let group: MainTabGroup
    let tabs: [MainTab]
    var id: String { group.id }

    /// The sections that have something to show; "Advanced" disappears while the developer pages are hidden.
    static func visible(showDeveloper: Bool) -> [MainTabSection] {
        let shown = Set(MainTab.visible(showDeveloper: showDeveloper))
        return MainTabGroup.allCases.compactMap { group in
            let tabs = group.tabs.filter(shown.contains)
            return tabs.isEmpty ? nil : MainTabSection(group: group, tabs: tabs)
        }
    }
}

/// A symbol in a small rounded square, as in System Settings.
struct SidebarBadge: View {
    let symbol: String
    let tint: Color
    var body: some View { RowIcon(symbol: symbol, tint: tint, size: 22) }
}

extension MainTab {
    /// Each page has its own colour, as the panes of System Settings do.
    var tint: Color {
        switch self {
        case .input: .blue
        case .engines: .indigo
        case .shortcuts: Color(nsColor: .systemGray)
        case .vocabulary: .orange
        case .aiModels: .purple
        case .translate: .teal
        case .ocr: .green
        case .hardware: Color(nsColor: .systemGray)
        case .general: Color(nsColor: .systemGray)
        case .privacy: .blue
        case .about: Color(nsColor: .systemGray)
        case .developer: .brown
        }
    }
    /// One line under the page title.
    var subtitle: String { L10n.tr("page.subtitle." + rawValue) }
}
