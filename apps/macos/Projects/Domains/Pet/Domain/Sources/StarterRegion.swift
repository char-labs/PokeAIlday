import Foundation

/// The two starter cases of a new adventure (spec 2026-12-17-johto-generation section 2) and the Red reward.
public enum StarterRegion: String, Codable, Sendable, CaseIterable {
    case kanto, johto

    /// Left to right, as the case shows its three balls.
    public var species: [String] {
        switch self {
        case .kanto: ["Bulbasaur", "Charmander", "Squirtle"]
        case .johto: ["Chikorita", "Cyndaquil", "Totodile"]
        }
    }

    /// Kanto first, as the case screen opens on it (briefcase spec, user answer 3).
    public static func choosable(johto: Bool = JohtoRelease.isEnabled) -> [StarterRegion] { johto ? [.kanto, .johto] : [.kanto] }

    var other: StarterRegion { self == .kanto ? .johto : .kanto }
}

/// What `claimRedReward` did: where the reward went, or why it is still waiting.
public enum RedRewardClaim: Equatable, Sendable {
    case party(Int)
    /// The party had six; the reward went to this box, which the PC now opens on.
    case box(Int)
    /// The party and every box are full; nothing changed and the reward still waits.
    case noRoom
    /// No reward is offered now (see `pendingRedReward`) or the species is not one of its three; nothing changed.
    case refused
}

extension TrainerGame {
    /// The region of the Red reward while it can be taken: after beating Red, outside a battle, until one is claimed.
    /// Deferring ("나중에 받기") needs no call, so the reward is offered again the next time. A save without a recorded
    /// region started in Kanto: before the Johto starters (and with the switch off) only the Kanto three could be chosen.
    public func pendingRedReward(johto: Bool = JohtoRelease.isEnabled) -> StarterRegion? {
        guard johto, !serverAuthority, battle == nil, !pokemon.isEmpty, hasDefeated(.red), !hasReceivedRedReward else { return nil }
        return (starterRegion ?? .kanto).other
    }

    /// Gives `species` from the pending region as a first starter is made (Lv.5, never shiny), to the party or, when it
    /// is full, the first free PC slot from Box 1 (as a capture, which also opens the PC on that box).
    /// HGSS gives the Kanto three at Lv.5 (`GiveMon VAR_SPECIAL_x8004, 5` in scr_seq_0740_T01R0301); the PC is the app's choice.
    @discardableResult
    public mutating func claimRedReward(_ species: String, seed: UInt64 = UInt64.random(in: .min ... .max), now: Date = Date(),
                                        johto: Bool = JohtoRelease.isEnabled) -> RedRewardClaim {
        guard let region = pendingRedReward(johto: johto), region.species.contains(species) else { return .refused }
        var reward = GamePokemon(species: species)
        var random = LocalBattleRandom(state: seed)
        reward.refreshLocalStats(random: &random)
        let claim: RedRewardClaim
        if pokemon.count < Self.maximumPokemonCount {
            pokemon.append(reward)
            claim = .party(pokemon.count - 1)
        } else {
            guard let stored = storeCaptured(reward, now: now) else { return .noRoom }
            claim = .box(stored.box)
        }
        hasReceivedRedReward = true
        if let dex = reward.serverStats?.dexNumber, !caughtSpecies.contains(dex) { caughtSpecies.append(dex) }
        return claim
    }
}
