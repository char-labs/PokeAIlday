import Foundation

/// Server-owned descriptor. The pinned battle rules decide whether effects are active in a battle.
public struct GameAbility: Codable, Equatable, Sendable {
    public let catalogVersion: String
    public let dexNumber: Int
    public let slot: Int
    public let abilityId: Int
    public let identifier: String
    public let displayName: String
    public let supported: Bool
    public init(catalogVersion: String, dexNumber: Int, slot: Int, abilityId: Int, identifier: String, displayName: String, supported: Bool) {
        self.catalogVersion = catalogVersion; self.dexNumber = dexNumber; self.slot = slot; self.abilityId = abilityId
        self.identifier = identifier; self.displayName = displayName; self.supported = supported
    }
    /// The stored Korean name, or the HGSS name in a translated language.
    public var localizedName: String {
        GameText.isTranslated() ? GameText.ability(id: abilityId)?.name ?? displayName : displayName
    }
    /// The two-line ability text: Korean from local-ability-descriptions-ko.json, HGSS text when translated.
    public var localizedDescription: String? {
        GameText.isTranslated() ? GameText.ability(id: abilityId)?.description : KoreanAbilityText.descriptions[String(abilityId)]
    }
    public var summary: String {
        supported ? localizedName : L10n.t("{ability}（효과 미지원）", ["ability": localizedName])
    }
}

private enum KoreanAbilityText {
    private final class Anchor {}
    private struct File: Decodable { let descriptions: [String: String] }
    static let descriptions: [String: String] = {
        guard let url = Bundle(for: Anchor.self).url(forResource: "local-ability-descriptions-ko", withExtension: "json"),
              let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return file.descriptions
    }()
}
