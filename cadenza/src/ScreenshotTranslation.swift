import SwiftUI
import NaturalLanguage
import Translation

/// The source and response stay in this result window. A new edit, language or retry
/// invalidates the previous task even when the underlying translator finishes late.
struct ScreenshotTranslation {
    struct Request: Identifiable {
        let id = UUID()
        let source: String
        let target: String
    }
    private(set) var request: Request?
    private(set) var output = ""
    private(set) var failed = false

    mutating func reset() {
        request = nil; output = ""; failed = false
    }
    mutating func start(_ source: String, target: String) {
        reset()
        guard !target.isEmpty, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        request = Request(source: source, target: target)
    }
    mutating func complete(_ id: UUID, text: String?) {
        guard request?.id == id else { return }
        request = nil
        output = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        failed = output.isEmpty
    }

    static func confidentLanguage(of text: String) -> Locale.Language? {
        let detector = NLLanguageRecognizer()
        detector.processString(text)
        guard let source = detector.dominantLanguage,
              (detector.languageHypotheses(withMaximum: 1)[source] ?? 0) > 0.8 else { return nil }
        return Locale.Language(identifier: source.rawValue)
    }

    static func preferredTarget(for text: String, ui: String, supported: [String],
                                preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        func match(_ code: String) -> String? {
            let language = Locale.Language(identifier: code)
            return supported.first { $0 == language.minimalIdentifier }
                ?? supported.first { Locale.Language(identifier: $0).languageCode == language.languageCode }
        }
        guard let preferred = match(ui) ?? match("en") ?? supported.first else { return "" }
        // Avoid starting an unsupported same-language session for a clearly monolingual crop.
        guard let detected = confidentLanguage(of: text)?.languageCode,
              detected == Locale.Language(identifier: preferred).languageCode else { return preferred }
        // Apple cannot translate between variants of one language, e.g. en and en-GB.
        let choices = (["en"] + preferredLanguages + ["zh-Hans"]).compactMap(match) + supported
        return choices.first { Locale.Language(identifier: $0).languageCode != detected } ?? preferred
    }
}

@available(macOS 15.0, *)
private struct DeviceTranslationTask: View {
    let request: ScreenshotTranslation.Request
    let finish: @MainActor (UUID, String?) -> Void
    var body: some View {
        Color.clear.allowsHitTesting(false)
            .translationTask(source: nil, target: Locale.Language(identifier: request.target)) { session in
                do {
                    let response = try await ShotDevice.translate([request.source], using: session)
                    guard !Task.isCancelled else { return }
                    finish(request.id, response.first)
                } catch {
                    guard !Task.isCancelled else { return }
                    finish(request.id, nil)
                }
            }
    }
}

@available(macOS 15.0, *)
struct ScreenshotTranslationPane: View {
    @Binding var source: String
    let automatic: Bool
    @State private var languages: [String] = []
    @State private var loaded = false
    @State private var target = ""
    @State private var state = ScreenshotTranslation()
    @State private var copied = false
    private var skin: PlushSkin { PlushTheme.shared.skin }
    private func name(_ code: String) -> String {
        let language = Locale.Language(identifier: code)
        if language.languageCode?.identifier == "zh" {
            return L10n.tr(language.maximalIdentifier.contains("Hant") ? "language.name.zh-Hant" : "language.name.zh-Hans")
        }
        return Locale(identifier: L10n.language).localizedString(forIdentifier: code) ?? code
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                ShotGlyph(name: "translate", size: 24)
                Text(L10n.tr("screenshot.translate.output")).font(.headline)
                Spacer()
                if !languages.isEmpty {
                    Picker(L10n.tr("screenshot.translate.target"), selection: Binding(get: { target }, set: { value in
                        target = value; copied = false
                        state.start(source, target: value)
                    })) {
                        ForEach(languages, id: \.self) { code in Text(name(code)).tag(code) }
                    }.labelsHidden().frame(maxWidth: 160)
                }
            }.frame(height: 26)
            Group {
                if !loaded || state.request != nil {
                    ProgressView(L10n.tr("screenshot.translate.working")).controlSize(.small)
                } else if state.failed || languages.isEmpty {
                    Text(L10n.tr("screenshot.translate.failed")).foregroundStyle(.secondary)
                } else if state.output.isEmpty {
                    Text(L10n.tr("screenshot.translate.hint")).foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        Text(verbatim: state.output).textSelection(.enabled).lineSpacing(4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(skin.card, in: RoundedRectangle(cornerRadius: 13))
            HStack {
                Button(L10n.tr(copied ? "screenshot.ocr.copied" : "screenshot.translate.copy")) {
                    copied = CaptureClipboard.copy(state.output)
                }.disabled(state.output.isEmpty)
                Spacer()
                Button {
                    copied = false
                    if state.request != nil { state.reset() } else { state.start(source, target: target) }
                } label: {
                    Text(L10n.tr(state.request == nil ? "screenshot.translate" : "screenshot.cancel"))
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(height: 30)
                        .background(skin.selection.gradient, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(target.isEmpty || source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .background {
            if let request = state.request {
                DeviceTranslationTask(request: request) { id, value in state.complete(id, text: value) }.id(request.id)
            }
        }
        .onChange(of: source) { _, _ in state.reset(); copied = false }
        .onDisappear { state.reset() }
        .task {
            guard !loaded else { return }
            let available = await LanguageAvailability().supportedLanguages
            guard !Task.isCancelled else { return }
            languages = Array(Set(available.map(\.minimalIdentifier))).sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
            target = ScreenshotTranslation.preferredTarget(for: source, ui: L10n.language, supported: languages)
            loaded = true
            if automatic { state.start(source, target: target) }
        }
    }
}

@available(macOS 14.4, *)
struct ScreenshotSystemTranslateButton: View {
    let source: String
    let automatic: Bool
    @State private var presenting = false
    var body: some View {
        Button(L10n.tr("screenshot.translate")) { presenting = true }
            .disabled(source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .translationPresentation(isPresented: $presenting, text: source)
            .onAppear { if automatic { presenting = true } }
    }
}
