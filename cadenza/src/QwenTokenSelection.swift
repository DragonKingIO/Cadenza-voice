#if LOCAL_QWEN_METAL
import Foundation

/// Resolve a word boundary during a single Mandarin decode. Offsets refer
/// only to existing choices at this step. Zero keeps the original winner.
enum QwenTokenSelection {
    typealias Choice = QwenShortSpeech.Choice
    // In a near tie, the runner-up has at least 45% of the leading pair's weight.
    private static let nearTie = log(Float(11) / 9)
    private static let logTwo = log(Float(2))
    private static let logThree = log(Float(3))
    private static let logFour = log(Float(4))

    // Owned by one decode, never shared by the model cache. The callback is
    // sparse, so two consecutive callbacks need not be adjacent model steps.
    struct Context {
        private var comma: (offset: Int32, choices: [Choice])?

        mutating func choose(_ choices: [Choice], previous: String, offset: Int32,
                             short: Bool, clearPrefix: Bool = false, pausePrefix: String? = nil,
                             terms: () -> [String] = { [] }) -> Int32 {
            if offset == 0, short, previous.isEmpty {
                return QwenTokenSelection.opening(choices)
            }
            let prior = comma
            comma = nil
            guard (1..<64).contains(offset), (2...8).contains(choices.count) else { return 0 }

            if previous == "，" {
                if QwenTokenSelection.afterPause(choices, prefix: pausePrefix) { return 1 }
                guard let prior, prior.offset == offset - 1,
                      QwenTokenSelection.afterComma(choices, prior.choices) else { return 0 }
                return 1
            }
            if choices[0].text == "，" {
                if QwenTokenSelection.ambiguousComma(choices, previous: previous) {
                    comma = (offset, choices)
                }
                return 0
            }
            if short, QwenTokenSelection.mixedName(choices, previous: previous) { return 1 }
            if choices[1].earlierLead > 0 || (choices.count >= 3 && choices[2].earlierLead > 0) {
                let result = QwenTokenSelection.supportedChoice(choices, previous: previous,
                                                               short: short, clearPrefix: clearPrefix)
                if result != 0 { return result }
            }
            if choices.contains(where: { $0.contextLead > 0 }) {
                let choice = QwenTokenSelection.competingWords(choices, previous: previous)
                if choice != 0 { return choice }
            }
            return QwenTokenSelection.select(choices, previous: previous, terms: terms)
        }
    }

    // Compare only candidates already emitted by this step. A positive
    // earlierLead means this candidate led the one immediately above it
    // before the last feed-forward update, using the same output scale.
    private static func supportedChoice(_ row: [Choice], previous: String,
                                        short: Bool, clearPrefix: Bool) -> Int32 {
        let first = row[0].text, second = row[1].text
        let lead = row[1].earlierLead
        guard first.count == 1, QwenShortSpeech.permitsChoice(first),
              QwenShortSpeech.permitsChoice(previous), safeRow(row),
              !previous.hasSuffix(first), lead.isFinite else { return 0 }

        // Suggest a pause only. The bridge must independently confirm a
        // strong comma at the next unmodified step before applying it.
        if second == "，" {
            guard !short, previous.count >= 2, !previous.contains(first),
                  ["啊", "呀", "嗯", "哦", "呃"].contains(first),
                  row[1].gap <= 3 * logTwo, lead >= 3 * logTwo,
                  row.count == 2 || row[2].gap - row[1].gap >= 3 * logTwo else { return 0 }
            return 1
        }
        // The short-clip observer must have recorded an unambiguous
        // preceding token. A skipped or malformed observation abstains.
        guard short, clearPrefix, !previous.hasSuffix(String(second.prefix(1))) else { return 0 }
        if row[1].gap <= logTwo, lead >= logFour, row.count >= 5,
           second.count == 1, first != second,
           row.prefix(4).allSatisfy({ $0.text.count == 1 && QwenShortSpeech.isHan($0.text) }),
           let sound = VocabularyMatcher.pinyinKey(first),
           VocabularyMatcher.pinyinKey(second) == sound {
            var matches: Set<String> = [first, second]
            for item in row.dropFirst(2) {
                if item.text.count == 1, QwenShortSpeech.isHan(item.text),
                   VocabularyMatcher.pinyinKey(item.text) == sound {
                    matches.insert(item.text)
                } else if item.gap < logFour {
                    return 0
                }
            }
            return matches.count >= 5 ? 1 : 0
        }

        // A competing two-character token and an independent character
        // can share the next syllable. Prefer the shorter continuation only
        // when it also beat that compound before the last update.
        guard row.count >= 4, second.count == 2, QwenShortSpeech.isHan(second),
              row[1].gap > logThree, row[2].gap <= 2 * logFour,
              row[2].gap - row[1].gap <= logTwo, row[3].gap - row[2].gap >= logTwo,
              row[2].earlierLead.isFinite, row[2].earlierLead >= logFour else { return 0 }
        let single = row[2].text
        guard single.count == 1, QwenShortSpeech.isHan(single),
              single != first, single.first != second.first, !previous.hasSuffix(single),
              let sound = VocabularyMatcher.pinyinKey(single),
              let current = VocabularyMatcher.pinyinKey(first), current != sound,
              VocabularyMatcher.pinyinKey(String(second.prefix(1))) == sound else { return 0 }
        return 2
    }


    // A word at the very start has no left context. Require a complete
    // short Mandarin take and several distinct single-character readings.
    // Never use a protected spelling to support an alternate beginning.
    private static func opening(_ row: [Choice]) -> Int32 {
        guard (5...16).contains(row.count), ordered(row),
              row[2].gap <= 3 * logFour, row[2].gap > row[1].gap,
              row[2].gap - row[1].gap <= logFour else { return 0 }
        let first = row[0].text, other = row[1].text, word = row[2].text
        guard first.count == 1, other.count == 1, word.count == 2,
              [first, other, word].allSatisfy(QwenShortSpeech.permitsChoice),
              let head = word.first, head != first.first, head != other.first,
              let sound = VocabularyMatcher.pinyin(head),
              let initial = VocabularyMatcher.pinyinKey(first), sound != initial,
              VocabularyMatcher.pinyinKey(other) == sound else { return 0 }
        var initials: Set<String> = [other]
        var extensions = Set<String>()
        for item in row.dropFirst(3) {
            let s = item.text
            guard QwenShortSpeech.permitsChoice(s) else { continue }
            if s.count == 1, VocabularyMatcher.pinyinKey(s) == sound {
                initials.insert(s)
            } else if s.count >= 3, s.hasPrefix(first) {
                extensions.insert(s)
            }
        }
        return initials.count >= 2 && extensions.count >= 2 ? 2 : 0
    }

    // A prefix can be fragmented into a single syllable, a word and an
    // extended word. At a pause, only break a near-tie in the model's
    // original top pair. Require all three forms and an earlier lead.
    private static func afterPause(_ row: [Choice], prefix: String?) -> Bool {
        guard row.count >= 4, ordered(row),
              row[1].gap <= log(Float(11) / 10),
              row[2].gap - row[1].gap >= 3 * logTwo,
              row[1].earlierLead.isFinite, row[1].earlierLead >= logFour,
              row[0].text.count == 1, QwenShortSpeech.permitsChoice(row[0].text) else { return false }
        let word = row[1].text, stem = row[2].text, extended = row[3].text
        guard word.count == 2, stem.count == 1, extended.count == 3,
              word.hasPrefix(stem), extended.hasPrefix(word), stem != row[0].text,
              QwenShortSpeech.isHan(extended) else { return false }
        // Chinese place values may start a phrase. A value already selected
        // by the model, a digit, a rival amount, a person or a command vetoes
        // this path. Never generate a new value or convert its notation.
        guard let prefix, !prefix.isEmpty, prefix.last == "，",
              !prefix.contains(where: { $0.isNumber }),
              !prefix.contains("\u{fffd}"),
              Set("钱款买卖转账金额收付密码删元角块年月日时分秒号￥¥$%不没无别否非未勿莫甭休禁").isDisjoint(with: prefix)
        else { return false }
        let numerals = "一二三四五六七八九"
        guard let unit = word.last, let end = extended.last,
              let lead = stem.first, numerals.contains(lead), unit == "十",
              numerals.contains(end) else { return false }
        return row.dropFirst(4).allSatisfy {
            !QwenShortSpeech.sensitive($0.text) ||
            ($0.text.hasPrefix(stem) && $0.text.count == 2 &&
                QwenShortSpeech.permitsChoice(String($0.text.dropFirst())))
        }
    }

    // A split word with two competing continuations. Both must have led
    // the current winner at the earlier decoder layer. This never applies
    // to a value, pronoun, command, or other protected choice.
    private static func competingWords(_ row: [Choice], previous: String) -> Int32 {
        guard (5...8).contains(row.count), previous.count == 1,
              QwenShortSpeech.permitsChoice(previous), row[0].text.count == 2,
              row[1].text.count == 1, row[1].gap <= logTwo,
              QwenShortSpeech.isHan(row[0].text), QwenShortSpeech.isHan(row[1].text),
              let start = row[0].text.first, safeRow(row),
              row.dropFirst(2).contains(where: { $0.text == String(start) }) else { return 0 }
        var picked: Int32 = 0
        for i in 2..<row.count {
            let a = row[i]
            guard a.text.count == 2, a.contextLead.isFinite, a.contextLead >= 3 * logTwo,
                  a.gap <= 4 * logFour, QwenShortSpeech.isHan(a.text),
                  !a.text.contains(previous), let head = a.text.first, head != start,
                  head != row[1].text.first else { continue }
            let peers = row.indices.filter { j in
                j != i && j >= 2 && row[j].text.first == head && row[j].text.count == 2
            }
            guard peers.count == 1, let j = peers.first else { continue }
            let b = row[j]
            guard a.text != b.text, QwenShortSpeech.isHan(b.text),
                  abs(a.gap - b.gap) <= logTwo, b.contextLead.isFinite,
                  b.contextLead >= logTwo, a.contextLead - b.contextLead >= logThree,
                  let sound = VocabularyMatcher.pinyinKey(a.text),
                  let other = VocabularyMatcher.pinyinKey(b.text), sound != other else { continue }
            guard picked == 0 else { return 0 }
            picked = Int32(i)
        }
        return picked
    }

    private static func ordered(_ row: [Choice]) -> Bool {
        row.count >= 2 && row[0].gap == 0 && row[1].gap > 0 &&
            row.allSatisfy { $0.gap.isFinite && (0...7).contains($0.gap) &&
                !$0.text.isEmpty && !$0.text.contains("\u{fffd}") } &&
            zip(row, row.dropFirst()).allSatisfy { $0.gap <= $1.gap }
    }


    private static func safeRow(_ row: [Choice]) -> Bool {
        ordered(row) && row.allSatisfy { !QwenShortSpeech.sensitive($0.text) }
    }

    // Spaces and case can split support for a single Latin name across
    // several tokens. Select the actual spelling offered by the decoder.
    private static func mixedName(_ row: [Choice], previous: String) -> Bool {
        guard row.count >= 5, row[1].gap <= 2 * logFour,
              (4...24).contains(row[1].text.utf8.count),
              row[0].text.count == 1, QwenShortSpeech.isHan(row[0].text),
              QwenShortSpeech.permitsChoice(previous), safeRow(row) else { return false }
        let name = row[1].text
        guard name.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }),
              name.utf8.dropFirst().contains(where: { (65...90).contains($0) }),
              name.utf8.contains(where: { (97...122).contains($0) }) else { return false }
        let lower = name.lowercased()
        let spaced = " " + name, spacedLower = " " + lower
        var variants = Set<String>()
        var support: Float = 0
        for choice in row.dropFirst() {
            let word = choice.text
            if word == name || word == lower || word == spaced || word == spacedLower {
                guard variants.insert(word).inserted else { return false }
                support += exp(-choice.gap)
            } else if word != "，" && word != "。" && word != "," && word != "." {
                // A competing word makes the switch unsafe. Allow only
                // partial spellings or an isolated low-weight initial.
                let part = word.hasPrefix(" ") ? String(word.dropFirst()) : word
                if part.utf8.count == 1, let byte = part.utf8.first, (65...90).contains(byte),
                   choice.gap >= 3 * logFour { continue }
                guard !part.isEmpty, part.utf8.count < name.utf8.count,
                      part.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) }),
                      lower.hasPrefix(part.lowercased()) else { return false }
            }
        }
        return variants.count == 4 && support >= 0.125
    }

    private static func ambiguousComma(_ row: [Choice], previous: String) -> Bool {
        guard row.count >= 4, row[2].gap <= logThree,
              row[2].gap - row[1].gap <= nearTie,
              QwenShortSpeech.permitsChoice(previous), safeRow(row) else { return false }
        let a = row[1].text, b = row[2].text
        guard a.count == 1, b.count == 1, a != b, QwenShortSpeech.isHan(a),
              QwenShortSpeech.isHan(b), previous.last != a.first, previous.last != b.first else { return false }
        return row.dropFirst(3).contains { $0.text.count == 2 && $0.text.hasPrefix(a) && QwenShortSpeech.isHan($0.text) }
    }

    // A comma can reinforce the same tentative word beginning twice.
    // Keep the alternate only for the same close pair and the same
    // competing compound on both sides of that specific comma.
    private static func afterComma(_ row: [Choice], _ before: [Choice]) -> Bool {
        guard row.count >= 4, row[1].gap <= logTwo, row[1].gap > before[2].gap - before[1].gap,
              row[0].text == before[1].text, row[1].text == before[2].text,
              safeRow(row) else { return false }
        let a = row[0].text, b = row[1].text
        guard !before.contains(where: { $0.text.count > 1 && $0.text.hasPrefix(b) }),
              !row.contains(where: { $0.text.count > 1 && $0.text.hasPrefix(b) }),
              row.dropFirst(2).contains(where: { item in
                  let word = item.text
                  return word.count == 2 && word.hasPrefix(a) && QwenShortSpeech.isHan(word) &&
                      before.dropFirst(3).contains { $0.text == word }
              }), let reading = VocabularyMatcher.pinyinKey(a) else { return false }
        return reading == VocabularyMatcher.pinyinKey(b)
    }


    static func select(_ choices: [Choice], previous: String, terms: () -> [String] = { [] }) -> Int32 {
        guard (2...8).contains(choices.count), choices[0].gap == 0,
              choices[1].gap > 0, choices[1].gap <= logThree,
              QwenShortSpeech.permitsChoice(previous),
              choices.allSatisfy({ $0.gap.isFinite && (0...7).contains($0.gap) && !QwenShortSpeech.sensitive($0.text) }),
              zip(choices, choices.dropFirst()).allSatisfy({ $0.gap <= $1.gap }) else { return 0 }

        let word = choices[0].text, other = choices[1].text
        if other.count == 1, choices.count >= 4, choices[1].gap <= logTwo,
           QwenShortSpeech.isHan(other), QwenShortSpeech.isHan(word),
           let head = word.first, let alternate = other.first, head != alternate,
           previous.last != head, previous.last != alternate {
            let chosen = supportedReading(choices, head: head, alternate: alternate, previous: previous.last)
            if chosen != 0 { return chosen }
        }
        guard (2...3).contains(word.count), (1...3).contains(other.count),
              word != other, QwenShortSpeech.isHan(word), QwenShortSpeech.isHan(other) else { return 0 }
        let first = String(word.prefix(1))
        let gap = choices[1].gap
        let separation = choices.count == 2 ? Float.infinity : choices[2].gap - gap
        let rest = choices.dropFirst(2)

        // Defer an uncertain ending when two competing words share their
        // beginning and the next choice is that character on its own.
        if previous.count == 1, previous != first, other.count >= 2,
           other.hasPrefix(first), gap <= nearTie,
           let third = rest.first, third.gap <= logTwo, third.text == first {
            return 2
        }
        guard word.count == 2, word.first != word.last else { return 0 }

        // An omitted beginning needs three forms of evidence at the same
        // position: the full word, the initial character, and another word
        // with that beginning. Never duplicate the preceding character.
        if other.count == 3, other.hasSuffix(word), gap <= logTwo, separation >= log(Float(8)),
           Set(other).count == 3, previous.last != other.first {
            let head = String(other.prefix(1))
            return rest.contains(where: { $0.text == head }) && supports(head, in: rest) ? 1 : 0
        }
        guard other.count == 1 else { return 0 }

        // For a common prefix the leading pair must carry at least 90% of
        // the retained mass. Leave a crowded choice to the original model.
        if other == first {
            guard separation >= logFour, previous.count == 1, previous != other else { return 0 }
            // A third competing word makes the boundary ambiguous.
            // For single-character alternatives, require a near tie.
            if let next = rest.first {
                guard next.text.count == 1, gap <= nearTie else { return 0 }
            }
            let tail = rest.reduce(Float(0)) { $0 + exp(-$1.gap) }
            return 9 * tail <= 1 + exp(-gap) ? 1 : 0
        }
        guard previous.count >= 2 else { return 0 }
        if word.hasSuffix(other) {
            return separation >= logThree ? 1 : 0
        }

        // A personal term can break a tie only when the model supplies
        // both beginnings as standalone characters and as words.
        guard gap <= logTwo, separation >= logFour,
              rest.contains(where: { $0.text == first }), supports(other, in: rest) else { return 0 }
        return supportsTerm(terms(), first: other, competing: word) ? 1 : 0
    }

    // Compare only choices already scored at this position. Check token shapes
    // before looking up any readings. No lookahead or second model pass.
    private static func supportedReading(_ choices: [Choice], head: Character, alternate: Character,
                                         previous: Character?) -> Int32 {
        let word = choices[0].text, third = choices[2]
        guard (1...2).contains(word.count), third.gap <= (word.count == 1 ? 2 * logFour : logThree),
              QwenShortSpeech.isHan(third.text), third.text.count == word.count,
              choices.allSatisfy({ !$0.text.isEmpty && !$0.text.contains("\u{fffd}") }) else { return 0 }

        if word.count == 1 {
            // A near tie can be an extra syllable. Require both the joined
            // spelling and another joined form with the same final sound.
            let joined = word + choices[1].text
            guard choices.count >= 5, choices[1].gap <= nearTie,
                  third.text != choices[1].text, third.text != word,
                  choices.dropFirst(3).contains(where: { $0.text == joined }),
                  let sound = VocabularyMatcher.pinyin(alternate),
                  let initial = VocabularyMatcher.pinyin(head), initial != sound,
                  let next = third.text.first, VocabularyMatcher.pinyin(next) == sound else { return 0 }
            var corroborated = false
            var withEnding = Float(0), withoutEnding = Float(0)
            for candidate in choices {
                let text = candidate.text
                guard let end = text.last else { continue }
                if text.count == 1 {
                    let reading = VocabularyMatcher.pinyin(end)
                    if reading == sound { withEnding += exp(-candidate.gap) }
                    if reading == initial { withoutEnding += exp(-candidate.gap) }
                } else if text.count == 2, text.first == head, VocabularyMatcher.pinyin(end) == sound {
                    withEnding += exp(-candidate.gap)
                    if text != joined { corroborated = true }
                }
            }
            return corroborated && withEnding > withoutEnding ? 1 : 0
        }

        // A whole word and several spellings of its first syllable can
        // split the model's support. Preserve the sound of the ending.
        guard word.first != word.last, word.last != alternate,
              let start = third.text.first, start != third.text.last, start != previous,
              let last = word.last, let end = third.text.last,
              let initial = VocabularyMatcher.pinyin(head), let sound = VocabularyMatcher.pinyin(alternate),
              initial != sound, VocabularyMatcher.pinyin(start) == sound,
              let suffix = VocabularyMatcher.pinyin(last), VocabularyMatcher.pinyin(end) == suffix else { return 0 }
        var spellings = Set<Character>()
        var leading = Float(0), competing = Float(0)
        for candidate in choices where QwenShortSpeech.isHan(candidate.text) {
            guard let first = candidate.text.first, let reading = VocabularyMatcher.pinyin(first) else { continue }
            if reading == initial { leading += exp(-candidate.gap) }
            if reading == sound {
                spellings.insert(first)
                competing += exp(-candidate.gap)
            }
        }
        return spellings.count >= 3 && competing >= 1.5 * leading ? 2 : 0
    }

    private static func supports(_ head: String, in rest: ArraySlice<Choice>) -> Bool {
        rest.contains { $0.text.count >= 2 && $0.text.hasPrefix(head) && QwenShortSpeech.isHan($0.text) }
    }

    private static func supportsTerm(_ terms: [String], first: String, competing: String) -> Bool {
        var found = false
        for term in terms.prefix(80) where (3...8).contains(term.count) && QwenShortSpeech.permitsChoice(term) {
            guard !term.hasPrefix(competing) else { return false }
            guard term.hasPrefix(first), let next = term.dropFirst().first,
                  let sound = VocabularyMatcher.pinyin(next),
                  let other = competing.last, VocabularyMatcher.pinyin(other) == sound else { continue }
            guard !found else { return false }
            found = true
        }
        return found
    }
}
#endif
