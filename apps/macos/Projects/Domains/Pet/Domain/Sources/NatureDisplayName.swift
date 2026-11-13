import Foundation

/// Display names only; saved identifiers remain language independent.
public enum NatureDisplayName {
    // PokeAPI nature_names.csv, Korean (3), revision e5b79b2e15d7c50735a945936afd4cd1cfd94eae.
    private static let names: [String: String] = [
        "hardy": "노력",
        "bold": "대담",
        "modest": "조심",
        "calm": "차분",
        "timid": "겁쟁이",
        "lonely": "외로움",
        "docile": "온순",
        "mild": "의젓",
        "gentle": "얌전",
        "hasty": "성급",
        "adamant": "고집",
        "impish": "장난꾸러기",
        "bashful": "수줍음",
        "careful": "신중",
        "rash": "덜렁",
        "jolly": "명랑",
        "naughty": "개구쟁이",
        "lax": "촐랑",
        "quirky": "변덕",
        "naive": "천진난만",
        "brave": "용감",
        "relaxed": "무사태평",
        "quiet": "냉정",
        "sassy": "건방",
        "serious": "성실",
    ]

    public static func name(for identifier: String?) -> String {
        guard let identifier else { return L10n.t("기록 없음") }
        var key = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if names[key] == nil, let stored = names.first(where: { $0.value == key })?.key { key = stored }
        guard let korean = names[key] else { return L10n.t("기록 없음") }
        return GameText.isTranslated() ? GameText.nature(key) ?? korean : korean
    }
}
