import SwiftUI
import AppKit

/// While the General page shows the language picker, this runs the picker's own selection handler; the preview driver uses it to choose a language the way a menu item does.
enum LanguagePickerHook { static var select: ((AppLanguage) -> Void)? }

/// General page: language, appearance, the Dock icon, and the developer pages.
struct GeneralView: View {
    @Bindable var model: SettingsModel
    @State private var language = AppLanguage.current

    var body: some View {
        SettingsPage {
            Section {
                Picker(selection: Binding(get: { language }, set: { value in
                    language = value
                    AppLanguage.current = value
                })) {
                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                } label: { SettingLabel(L10n.tr("general.language"), caption: L10n.tr("general.language.hint"), symbol: "globe", tint: .blue) }
                .neutralMenu()
                .onAppear { LanguagePickerHook.select = { value in language = value; AppLanguage.current = value } }
                .onDisappear { LanguagePickerHook.select = nil }
                Picker(selection: Binding(get: { model.appearanceMode }, set: { value in
                    model.persist { $0.appearanceMode = value }
                    AppearanceController.apply(value)
                })) {
                    Text(L10n.tr("appearance.system")).tag("system")
                    Text(L10n.tr("appearance.light")).tag("light")
                    Text(L10n.tr("appearance.dark")).tag("dark")
                } label: { SettingLabel(L10n.tr("general.appearance"), symbol: "circle.lefthalf.filled", tint: .indigo) }
                .neutralMenu()
                Toggle(isOn: Binding(get: { model.showDockIcon }, set: { model.setShowDockIcon($0) })) {
                    SettingLabel(L10n.tr("general.showDockIcon"), caption: L10n.tr("general.showDockIcon.hint"), symbol: "dock.rectangle", tint: .teal)
                }
            } header: {
                Text(L10n.tr("general.appearance.header"))
            }
            if CharacterAssets.present { IndicatorStyleSection() }
            Section {
                Toggle(isOn: Binding(get: { model.showDeveloper }, set: { model.setShowDeveloper($0) })) {
                    SettingLabel(L10n.tr("general.showDeveloper"), caption: L10n.tr("general.showDeveloper.hint"), symbol: "hammer.fill", tint: .brown)
                }
            } header: { Text(L10n.tr("general.advanced")) }
        }
    }
}
