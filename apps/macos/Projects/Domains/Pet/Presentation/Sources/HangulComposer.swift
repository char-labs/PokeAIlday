import Foundation

/// Builds Hangul syllables from jamo typed one at a time (두벌식 automaton), with a character limit.
/// The syllable being composed is kept as the jamo that formed it, so Backspace removes one jamo at a time.
struct HangulComposer: Equatable {
    static let initials = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
    static let medials = Array("ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ")
    /// Index 0 is "no final".
    static let finals: [Character?] = [nil] + Array("ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ").map { $0 }
    static let compoundMedials: [String: Character] = [
        "ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ",
    ]
    static let compoundFinals: [String: Character] = [
        "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ",
        "ㄹㅅ": "ㄽ", "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ",
    ]

    private struct Syllable: Equatable {
        var initial: Character?
        var medial: Character?
        var final: Character?
        var isEmpty: Bool { initial == nil && medial == nil }
    }

    let limit: Int
    private(set) var committed: [Character]
    /// Jamo of the syllable being composed, in typing order.
    private(set) var composing: [Character] = []

    init(text: String = "", limit: Int) {
        self.limit = limit
        committed = Array(text.prefix(limit))
    }

    var text: String { String(committed) + (Self.render(Self.replay(composing)).map(String.init) ?? "") }
    var count: Int { committed.count + (composing.isEmpty ? 0 : 1) }

    static func isJamo(_ character: Character) -> Bool {
        initials.contains(character) || medials.contains(character)
    }

    /// Adds a jamo (composed into the current syllable) or any other character. Returns false when rejected by the limit.
    @discardableResult
    mutating func input(_ character: Character) -> Bool {
        guard Self.isJamo(character) else {
            guard count < limit else { return false }
            commit()
            committed.append(character)
            return true
        }
        let current = Self.replay(composing)
        // Still one syllable: the jamo joined the current one.
        if Self.joins(current, composing + [character]) {
            composing.append(character)
            return true
        }
        // A new syllable starts. A vowel after a final takes that final as its initial (닭 + ㅏ → 달가).
        guard count < limit else { return false }
        if Self.medials.contains(character), current.final != nil, let moved = composing.last {
            composing.removeLast()
            commit()
            composing = [moved, character]
        } else {
            commit()
            composing = [character]
        }
        return true
    }

    mutating func deleteBackward() {
        if !composing.isEmpty { composing.removeLast() } else if !committed.isEmpty { committed.removeLast() }
    }

    mutating func commit() {
        if let syllable = Self.render(Self.replay(composing)) { committed.append(syllable) }
        composing = []
    }

    /// True when `jamo` stays a single syllable (no split or new syllable).
    private static func joins(_ current: Syllable, _ jamo: [Character]) -> Bool {
        guard let last = jamo.last, !current.isEmpty else { return false }
        if medials.contains(last) {
            if current.final != nil { return false }
            guard let medial = current.medial else { return current.initial != nil }
            return compoundMedials["\(medial)\(last)"] != nil
        }
        guard current.initial != nil, current.medial != nil else { return false }
        guard let final = current.final else { return finals.contains(last) }
        return compoundFinals["\(final)\(last)"] != nil
    }

    private static func replay(_ jamo: [Character]) -> Syllable {
        var syllable = Syllable()
        for character in jamo {
            if medials.contains(character) {
                if let medial = syllable.medial, let compound = compoundMedials["\(medial)\(character)"] {
                    syllable.medial = compound
                } else {
                    syllable.medial = character
                }
            } else if syllable.medial == nil {
                syllable.initial = character
            } else if let final = syllable.final, let compound = compoundFinals["\(final)\(character)"] {
                syllable.final = compound
            } else {
                syllable.final = character
            }
        }
        return syllable
    }

    private static func render(_ syllable: Syllable) -> Character? {
        guard let medial = syllable.medial else { return syllable.initial }
        guard let initial = syllable.initial,
              let i = initials.firstIndex(of: initial), let m = medials.firstIndex(of: medial),
              let f = finals.firstIndex(of: syllable.final) else { return medial }
        return Character(UnicodeScalar(0xAC00 + (i * 21 + m) * 28 + f)!)
    }
}
