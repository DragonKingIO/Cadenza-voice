#if LOCAL_QWEN_METAL
import Foundation

/// Evidence from a single greedy decode. Confined to the duration of the call.
/// Pieces must reproduce the complete result, without split UTF-8 characters.
final class QwenShortSpeech {
    struct Choice {
        let text: String
        let gap: Float
        let earlierLead: Float
        let contextLead: Float

        init(text: String, gap: Float, earlierLead: Float = 0, contextLead: Float = 0) {
            self.text = text
            self.gap = gap
            self.earlierLead = earlierLead
            self.contextLead = contextLead
        }
    }

    struct Token {
        let offset: Int
        let winner: String
        let choices: [Choice]

        // Fraction of the top choices' mass assigned to the winner. An upper
        // bound, never a calibrated estimate of transcription correctness.
        var share: Float { 1 / choices.reduce(Float(0)) { $0 + exp(-$1.gap) } }
    }

    private static let punctuation = Set(" ，。！？；：、…—“”‘’（）,.?!")
    static let protected = Set("不没无别否非未勿莫甭休禁取消停零一二三四五六七八九十百千万亿两半第点删除发送改付买卖转账启关")
    private static let people = Set("我你您他她它们谁")
    private var tokens: [Token] = []
    private var decoded = ""
    private var valid = true

    static func isHan(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) }
    }

    static func sensitive(_ text: String) -> Bool {
        !protected.isDisjoint(with: text) || !people.isDisjoint(with: text) || text.contains { $0.isNumber }
    }

    static func permitsChoice(_ word: String) -> Bool {
        isHan(word) && !sensitive(word)
    }

    func append(_ choices: [Choice]) {
        guard valid else { return }
        guard let best = choices.first, best.gap == 0, !best.text.isEmpty,
              choices.count <= 8, tokens.count < 32, decoded.utf8.count <= 128,
              choices.allSatisfy({ $0.gap.isFinite && $0.gap >= 0 }) else {
            valid = false
            return
        }
        tokens.append(Token(offset: decoded.count, winner: best.text, choices: choices))
        decoded += best.text
    }

    func clearPredecessor(_ previous: String, before offset: Int32) -> Bool {
        valid && tokens.count == Int(offset) && tokens.last?.choices.count == 1 &&
            tokens.last?.winner == previous
    }

    func aligned(with text: String) -> [Token]? {
        guard valid, (3...30).contains(text.count), decoded.utf8.elementsEqual(text.utf8),
              text.allSatisfy({ Self.punctuation.contains($0) || Self.isHan(String($0)) }) else { return nil }
        return tokens
    }

    struct Edit: Hashable {
        let range: Range<Int>
        let word: String
    }

    /// A single character can win against both a longer phrase and a separate
    /// token for its ending. Require both alternatives at this very position.
    /// No search over the sentence, learned vocabulary or second decode.
    static func omission(_ tokens: [Token], in text: String) -> Edit? {
        let chars = Array(text)
        var found: Edit?
        for token in tokens {
            let j = token.offset
            guard token.choices.count >= 3, token.winner.count == 1, j + 1 < chars.count,
                  isHan(token.winner), token.share <= 0.90 else { continue }
            for choice in token.choices.dropFirst().prefix(3) {
                let word = choice.text
                guard choice.gap <= 5, word.count == 3, isHan(word), Set(word).count == 3,
                      word.prefix(2).contains(chars[j]), protected.isDisjoint(with: word),
                      word.allSatisfy({ $0 == chars[j] || !people.contains($0) }),
                      !text.contains(word), !word.contains(chars[j + 1]),
                      j == 0 || !word.contains(chars[j - 1]),
                      token.choices.dropFirst().contains(where: {
                          $0.gap <= 7 && $0.text == word.dropFirst()
                      }) else { continue }
                // Overlapping explanations or several possible insertions are
                // too ambiguous to repair automatically.
                guard found == nil else { return nil }
                found = Edit(range: j..<(j + 1), word: word)
            }
        }
        return found
    }

    /// Only use an alternative already present at this exact position.
    /// A reading is a local dictionary lookup and does not consult user history.
    private static func soundEdit(_ tokens: [Token]) -> Edit? {
        guard tokens.count >= 3 else { return nil }
        var found: Edit?
        for index in 1..<(tokens.count - 1) {
            let token = tokens[index], next = tokens[index + 1]
            let choices = token.choices, a = token.winner
            guard a.count == 1, permitsChoice(a), choices.count >= 2,
                  choices[1].gap > 0, choices[1].gap <= log(Float(2)),
                  zip(choices, choices.dropFirst()).allSatisfy({ $0.gap <= $1.gap }) else { continue }
            let b = choices[1].text
            guard permitsChoice(b), a.first != b.first else { continue }
            let pos = token.offset
            let range: Range<Int>
            if b.count == 2 {
                // Two separately emitted characters must both sound like the
                // model's competing two-character word. Require a clear pair.
                guard next.winner.count == 1, permitsChoice(next.winner),
                      b.last != next.winner.first,
                      choices.count == 2 || choices[2].gap - choices[1].gap >= log(Float(4)),
                      index + 2 < tokens.count,
                      tokens[(index + 2)...].contains(where: { token in
                          token.winner.contains { isHan(String($0)) }
                      }),
                      let reading = VocabularyMatcher.pinyinKey(b),
                      reading == VocabularyMatcher.pinyinKey(a + next.winner) else { continue }
                range = pos..<(pos + 2)
            } else {
                // A final syllable may be split across several spellings.
                // Require three distinct spellings and a clear margin, with a
                // sentence terminator already following it. Do not add text.
                guard b.count == 1, index + 2 == tokens.count,
                      ["。", "？", "！", ".", "?", "!"].contains(next.winner),
                      choices.count >= 4,
                      let heard = VocabularyMatcher.pinyinKey(a),
                      let other = VocabularyMatcher.pinyinKey(b), heard != other else { continue }
                var alternatives = Set<String>()
                var current: Float = 0, alternate: Float = 0
                for item in choices where item.text.count == 1 && isHan(item.text) {
                    guard let sound = VocabularyMatcher.pinyinKey(item.text) else { continue }
                    if sound == heard { current += exp(-item.gap) }
                    if sound == other, permitsChoice(item.text), alternatives.insert(item.text).inserted {
                        alternate += exp(-item.gap)
                    }
                }
                guard alternatives.count >= 3, alternate >= 1.25 * current else { continue }
                range = pos..<(pos + 1)
            }
            guard found == nil else { return nil }
            found = Edit(range: range, word: b)
        }
        return found
    }

    // Rescore only completed, aligned short utterances. No alternate token
    // enters the decoder cache, so the prefix and suffix stay byte-for-byte intact.
    private static func contextualEdit(_ tokens: [Token]) -> Edit? {
        guard tokens.count >= 4 else { return nil }
        var edit: Edit?
        for i in 1..<(tokens.count - 1) {
            let token = tokens[i], row = token.choices
            guard row.count >= 4, row[0].gap == 0, row[1].gap > 0, row[1].gap <= log(Float(2)),
                  row.allSatisfy({ $0.gap.isFinite && !$0.text.isEmpty && !$0.text.contains("\u{fffd}") }),
                  zip(row, row.dropFirst()).allSatisfy({ $0.gap < $1.gap }) else { continue }
            let prior = tokens[i - 1], next = tokens[i + 1]
            let candidate: String?
            if token.winner.count == 2 {
                candidate = supportedWord(row, prior: prior, next: next)
            } else if token.winner.count == 1, i + 2 == tokens.count {
                candidate = supportedEnding(row, prior: prior, next: next)
            } else { continue }
            guard let replacement = candidate else { continue }
            guard edit == nil else { return nil }
            edit = Edit(range: token.offset..<(token.offset + token.winner.count), word: replacement)
        }
        return edit
    }

    private static func supportedWord(_ row: [Choice], prior: Token, next: Token) -> String? {
        // The top three words agree on the final syllable but disagree
        // on the initial. Require a second spelling of the same reading,
        // with the identical first character, before promoting a word.
        guard prior.choices.count == 1, isHan(prior.winner), permitsChoice(next.winner),
              row[2].gap <= log(Float(16)), row[3].gap <= log(Float(64)),
              row.prefix(4).allSatisfy({ $0.text.count == 2 && permitsChoice($0.text) }),
              row.dropFirst(4).allSatisfy({ !sensitive($0.text) }) else { return nil }
        let first = row[0].text, second = row[1].text
        let third = row[2].text, fourth = row[3].text
        guard let a = first.first, let b = second.first, let c = third.first,
              let head = fourth.first, head == b || head == c, prior.winner.last != head,
              let end = first.last, let endB = second.last, let endC = third.last,
              let shared = VocabularyMatcher.pinyin(end), shared == VocabularyMatcher.pinyin(endB),
              shared == VocabularyMatcher.pinyin(endC),
              let x = VocabularyMatcher.pinyin(a), let y = VocabularyMatcher.pinyin(b),
              let z = VocabularyMatcher.pinyin(c), x != y, x != z, y != z else { return nil }
        let candidate = head == b ? row[1] : row[2]
        let rival = head == b ? third : second
        guard candidate.gap <= log(Float(3)), candidate.text != fourth,
              fourth.last == first.last || fourth.last == rival.last,
              next.winner.first != candidate.text.last,
              row[3].gap - candidate.gap <= log(Float(32)),
              row.dropFirst(4).allSatisfy({ $0.gap > log(Float(64)) || $0.text.count != 2 ||
                  ($0.text.first != a && $0.text.first != rival.first) }) else { return nil }
        return candidate.text
    }

    private static func supportedEnding(_ row: [Choice], prior: Token, next: Token) -> String? {
        // A final character with an observed lead before the last
        // feed-forward update. Only a confirmed sentence boundary
        // permits this choice. Leave other words and punctuation alone.
        let other = row[1]
        guard ["。", "？", "！"].contains(next.winner),
              other.earlierLead.isFinite, other.earlierLead >= log(Float(32)),
              row[2].gap - other.gap >= log(Float(1.5)),
              row.prefix(3).allSatisfy({ $0.text.count == 1 && permitsChoice($0.text) }),
              row.dropFirst(3).allSatisfy({ $0.gap >= log(Float(100)) || !sensitive($0.text) }),
              permitsChoice(prior.winner), prior.winner.last != other.text.first,
              Set(row.prefix(3).map(\.text)).count == 3,
              let first = VocabularyMatcher.pinyinKey(row[0].text),
              let alternate = VocabularyMatcher.pinyinKey(other.text),
              first != alternate, row.dropFirst(2).contains(where: {
                  $0.gap <= log(Float(64)) && $0.text.count == 1 && $0.text != row[0].text &&
                      permitsChoice($0.text) && VocabularyMatcher.pinyinKey($0.text) == first
              }) else { return nil }
        return other.text
    }

    static func directEdit(_ tokens: [Token], in text: String) -> Edit? {
        omission(tokens, in: text) ?? soundEdit(tokens) ?? contextualEdit(tokens)
    }

    func correctedText(_ text: String) -> String {
        guard let steps = aligned(with: text), let edit = Self.directEdit(steps, in: text) else { return text }
        var chars = Array(text)
        chars.replaceSubrange(edit.range, with: edit.word)
        return String(chars)
    }
}
#endif
