import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Reading terms from a file the person picked: a pack or a list in JSON, or plain lines ("term | alias, alias").
enum VocabularyImport {
    static func parse(_ data: Data) -> [VocabEntry]? {
        guard data.count <= 2_000_000 else { return nil }
        var found: [VocabEntry] = []
        if let pack = try? JSONDecoder().decode(VocabPack.self, from: data) { found = pack.entries }
        else if let list = try? JSONDecoder().decode([VocabEntry].self, from: data) { found = list }
        else if let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let raw = object["entries"],
                let entries = try? JSONSerialization.data(withJSONObject: raw), let list = try? JSONDecoder().decode([VocabEntry].self, from: entries) { found = list }
        else if let text = String(data: data, encoding: .utf8) {
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
                let parts = trimmed.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                let aliases = parts.count > 1 ? parts[1].split(whereSeparator: { ",，、;；".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } : []
                found.append(VocabEntry(term: parts[0], aliases: aliases))
            }
        }
        let valid = found.map(clean).filter { VocabularyRules.problem($0) == nil }
        return valid.isEmpty ? nil : valid
    }

    /// Drops an alias that equals the term or repeats another, so a hand-written list is not rejected for it.
    static func clean(_ e: VocabEntry) -> VocabEntry {
        var seen = Set([e.term.lowercased()]), aliases: [String] = []
        for a in e.aliases where seen.insert(a.lowercased()).inserted { aliases.append(a) }
        return VocabEntry(term: e.term.trimmingCharacters(in: .whitespacesAndNewlines), aliases: Array(aliases.prefix(12)))
    }

    /// Adds `new` to `existing`; a term that is already there takes the new aliases as well.
    static func merge(_ existing: [VocabEntry], _ new: [VocabEntry]) -> [VocabEntry] {
        var out = existing
        for e in new {
            if let i = out.firstIndex(where: { $0.term.lowercased() == e.term.lowercased() }) { out[i] = clean(VocabEntry(term: out[i].term, aliases: out[i].aliases + e.aliases)) }
            else { out.append(e) }
        }
        return Array(out.prefix(VocabularyRules.maxUserEntries))
    }

    /// The person's terms as a pack file, ready to share or to send to the project as a pull request.
    static func exportData(_ entries: [VocabEntry]) -> Data? {
        let pack = VocabPack(id: "my-terms", name: ["en": "My terms"], license: "CC0-1.0", entries: entries)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(pack)
    }
}

/// Search an immutable vocabulary snapshot off the main actor. Both the search text
/// and the vocabulary revision must still match when a result is displayed.
struct LibraryQuery: Equatable {
    let text: String
    let revision: Int

    struct Results {
        let query: LibraryQuery
        let entries: [VocabEntry]
    }

    nonisolated func search(_ entries: [VocabEntry]) async -> Results? {
        guard !text.isEmpty else { return nil }
        var hits: [VocabEntry] = []
        for entry in entries {
            if Task.isCancelled { return nil }
            if entry.term.lowercased().contains(text) || entry.aliases.contains(where: { $0.lowercased().contains(text) }) {
                hits.append(entry)
            }
        }
        return Results(query: self, entries: hits)
    }

    /// nil means the new query is pending. An empty list means it completed with no hits.
    func visible(_ results: Results?, all: [VocabEntry]) -> [VocabEntry]? {
        if text.isEmpty { return all }
        guard let results, results.query == self else { return nil }
        return results.entries
    }
}

/// A search field that stays next to its own collection instead of taking over the window toolbar.
struct LibrarySearchField: View {
    let title: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(title))
                .labelsHidden().textFieldStyle(.plain).focused($focused)
                .accessibilityLabel(title)
            if !text.isEmpty {
                Button { text = ""; focused = true } label: {
                    Label(L10n.tr("ui37.library.clearSearch"), systemImage: "xmark.circle.fill")
                }
                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                .help(L10n.tr("ui37.library.clearSearch"))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(
            focused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: focused ? 1.5 : 0.5
        ).allowsHitTesting(false))
    }
}

struct VocabularyView: View {
    @Bindable var model: SettingsModel
    @State private var user: [VocabEntry] = VocabularyStore.shared.user
    @State private var term = ""
    @State private var aliases = ""
    @State private var message: String?
    @State private var search = ""
    @State private var revision = 0
    @State private var matches: LibraryQuery.Results?
    @State private var showPacks = false
    @FocusState private var termFocused: Bool

    private var language: String { L10n.language }
    private var packs: [VocabPack] { VocabularyStore.shared.packs }
    private var canAdd: Bool { !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var query: LibraryQuery {
        LibraryQuery(text: search.trimmingCharacters(in: .whitespaces).lowercased(), revision: revision)
    }

    var body: some View {
        let request = query
        SettingsPage {
            Section {
                Toggle(isOn: Binding(get: { model.vocabulary.enabled }, set: { v in model.persist { $0.vocabulary.enabled = v } })) {
                    SettingLabel(L10n.tr("vocab.enable"), symbol: "character.book.closed")
                }
                Toggle(isOn: Binding(get: { model.vocabulary.sendToCloud }, set: { v in model.persist { $0.vocabulary.sendToCloud = v } })) {
                    SettingLabel(L10n.tr("vocab.cloud"), symbol: "icloud")
                }
                .disabled(!model.vocabulary.enabled)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    FooterNote(L10n.tr("vocab.hint"))
                    FooterNote(L10n.tr("vocab.cloud.hint"))
                }
            }

            Section {
                // Keep both collections reachable even when there are hundreds of personal entries.
                Picker(L10n.tr("vocab.title"), selection: $showPacks) {
                    Text(L10n.format("vocab.mine", String(user.count))).tag(false)
                    Text(L10n.tr("vocab.packs")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                .frame(maxWidth: .infinity).padding(.vertical, 3)
                if showPacks { sharedPacks } else { personalTerms }
            } footer: {
                if showPacks { FooterNote(L10n.tr("vocab.packs.hint")) }
                else { FooterNote(L10n.tr("vocab.mine.hint")) }
            }
        }
        .onAppear { user = VocabularyStore.shared.user; revision &+= 1 }
        .task(id: request) {
            let hits = await request.search(user)
            guard !Task.isCancelled, request == query else { return }
            matches = hits
        }
    }

    private var addTermBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.tr("vocab.term")).font(.callout.weight(.medium))
                TextField(L10n.tr("vocab.term"), text: $term)
                    .focused($termFocused)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(L10n.tr("vocab.aliases")).font(.callout.weight(.medium))
                TextField(L10n.tr("vocab.aliases"), text: $aliases, prompt: Text(L10n.tr("vocab.aliases.prompt")))
            }
            Button(action: add) { Label(L10n.tr("vocab.add"), systemImage: "plus") }
                .buttonStyle(.borderedProminent).disabled(!canAdd).fixedSize()
        }
        .labelsHidden().textFieldStyle(.roundedBorder)
        .onSubmit { if canAdd { add() } }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var personalTerms: some View {
        addTermBar
        if let message { Callout(.info, message) }
        HStack(spacing: 10) {
            LibrarySearchField(title: L10n.tr("vocab.search"), text: $search)
            Button(action: importFile) { Label(L10n.tr("vocab.import"), systemImage: "square.and.arrow.down") }
                .help(L10n.tr("vocab.import"))
            Button(action: exportFile) { Label(L10n.tr("vocab.export"), systemImage: "square.and.arrow.up") }
                .help(L10n.tr("vocab.export")).disabled(user.isEmpty)
        }
        .labelStyle(.iconOnly).buttonStyle(.borderless)
        let entries = query.visible(matches, all: user)
        if entries == nil {
            ProgressView().controlSize(.small).accessibilityLabel(L10n.tr("vocab.search"))
                .frame(maxWidth: .infinity).padding(.vertical, 14)
        } else if entries?.isEmpty == true {
            VStack(spacing: 8) {
                Image(systemName: user.isEmpty ? "character.book.closed" : "magnifyingglass")
                    .font(.system(size: 23, weight: .regular)).foregroundStyle(.secondary)
                Text(L10n.tr(user.isEmpty ? "vocab.empty" : "ui37.library.noMatches"))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }.frame(maxWidth: .infinity).padding(.vertical, 14)
        }
        ForEach(entries ?? [], id: \.term) { entry in
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.term).font(.body.weight(.medium)).textSelection(.enabled)
                    if !entry.aliases.isEmpty {
                        Text(entry.aliases.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 4)
                Button(role: .destructive) { remove(entry) } label: {
                    Label(L10n.tr("vocab.remove"), systemImage: "trash")
                }
                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                .help(L10n.tr("vocab.remove")).accessibilityValue(entry.term)
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder private var sharedPacks: some View {
        if packs.isEmpty { Text(L10n.tr("vocab.packs.none")).foregroundStyle(.secondary) }
        ForEach(packs, id: \.id) { pack in
            Toggle(isOn: Binding(get: { model.vocabulary.isOn(pack) }, set: { v in model.persist { $0.vocabulary.packOverrides[pack.id] = v } })) {
                SettingLabel(pack.localizedName(language) + " · " + L10n.format("vocab.count", String(pack.entries.count)),
                             caption: pack.localizedDescription(language), symbol: "shippingbox")
            }.disabled(!model.vocabulary.enabled)
        }
    }

    private func save(_ entries: [VocabEntry]) -> Bool {
        guard VocabularyStore.shared.setUser(entries) else { message = L10n.tr("vocab.err.save"); return false }
        user = entries; revision &+= 1; model.persist { _ in }   // refresh anything that shows counts
        return true
    }

    private func add() {
        let list = aliases.split(whereSeparator: { ",，、;；".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let entry = VocabularyImport.clean(VocabEntry(term: term, aliases: list))
        guard VocabularyRules.problem(entry) == nil else { message = L10n.tr("vocab.err.invalid"); return }
        if let unsafe = VocabularyRules.unsafeAlias(entry) { message = L10n.format("vocab.err.unsafeAlias", unsafe); return }
        if save(VocabularyImport.merge(user, [entry])) { term = ""; aliases = ""; search = ""; message = nil; termFocused = true }
    }

    private func remove(_ entry: VocabEntry) { _ = save(user.filter { $0.term != entry.term }) }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .plainText, .text]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let entries = VocabularyImport.parse(data) else { message = L10n.tr("vocab.err.import"); return }
        let before = user.count
        if save(VocabularyImport.merge(user, entries)) { message = L10n.format("vocab.imported", String(entries.count), String(user.count - before)) }
    }

    private func exportFile() {
        guard let data = VocabularyImport.exportData(user) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "my-terms.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        message = (try? data.write(to: url, options: .atomic)) != nil ? L10n.tr("vocab.exported") : L10n.tr("vocab.err.save")
    }
}
