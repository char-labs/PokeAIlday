import Foundation

/// Korean particles for the displayed name, including numeric names and gender suffixes.
public enum LearningText {
    public static func subject(_ name: String) -> String { joined(name, consonant: "은", vowel: "는") }
    public static func object(_ name: String) -> String { joined(name, consonant: "을", vowel: "를") }
    public static func nominative(_ name: String) -> String { joined(name, consonant: "이", vowel: "가") }
    public static func comitative(_ name: String) -> String { joined(name, consonant: "과", vowel: "와") }
    public static func direction(_ name: String) -> String { joined(name, consonant: "으로", vowel: "로", rieulUsesVowel: true) }
    public static func invitation(pokemon: String, move: String) -> String { "\(subject(pokemon)) 새로 \(object(move)) 배우고 싶다!" }

    private static func joined(_ name: String, consonant: String, vowel: String, rieulUsesVowel: Bool = false) -> String {
        guard !name.isEmpty else { return name }
        let final = finalConsonant(name)
        return name + (final == 0 || rieulUsesVowel && final == 8 ? vowel : consonant)
    }

    private static func finalConsonant(_ name: String) -> UInt32 {
        // Gender marks and closing punctuation do not change the name's pronunciation.
        guard let last = name.precomposedStringWithCanonicalMapping.unicodeScalars.last(where: {
            CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0)
        }) else { return 0 }
        let value = last.value
        if (0xAC00...0xD7A3).contains(value) { return (value - 0xAC00) % 28 }
        if (48...57).contains(value) {
            return [21, 8, 0, 16, 0, 0, 1, 8, 8, 0][Int(value - 48)]
        }
        // Latin UI labels are read as letter names (HP, PP, URL); Pokémon names
        // are localized to Hangul before this helper is called.
        switch String(last).lowercased() {
        case "l", "r": return 8
        case "m": return 16
        case "n": return 4
        default: return 0
        }
    }
}
