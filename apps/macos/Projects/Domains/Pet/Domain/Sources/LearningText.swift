import Foundation

public enum LearningText {
    public static func subject(_ name: String) -> String { name + particle(name, consonant: "은", vowel: "는") }
    public static func object(_ name: String) -> String { name + particle(name, consonant: "을", vowel: "를") }
    public static func nominative(_ name: String) -> String { name + particle(name, consonant: "이", vowel: "가") }
    public static func invitation(pokemon: String, move: String) -> String { "\(subject(pokemon)) 새로 \(object(move)) 배우고 싶다!" }
    private static func particle(_ name: String, consonant: String, vowel: String) -> String {
        guard let value = name.unicodeScalars.last?.value, (0xAC00...0xD7A3).contains(value) else { return consonant }
        return (value - 0xAC00) % 28 == 0 ? vowel : consonant
    }
}
