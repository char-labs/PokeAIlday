import Foundation

extension TrainerGame {
    /// The save's one Exp. Share: Lt. Surge's first win, or the first load of a save past it.
    @discardableResult
    mutating func receiveExpShare() -> Bool {
        guard !serverAuthority, !hasReceivedExpShare else { return false }
        hasReceivedExpShare = true
        inventory.add(.expShare)
        return true
    }

    /// Trading away an Exp. Share holder puts the item back in the bag (spec 2026-12-02-exp-share).
    mutating func keepExpShare(of pokemon: GamePokemon) {
        if pokemon.holdsExpShare { inventory.add(.expShare) }
    }

    public mutating func takeEvolutionStoneNotice() -> String? {
        guard !serverAuthority, !hasAnnouncedEvolutionStones,
              StoreCatalog.offer(for: .fireStone)?.isUnlocked(in: self) == true else { return nil }
        hasAnnouncedEvolutionStones = true
        return L10n.t("이제 프렌들리숍에서 진화의 돌을 살 수 있어요.")
    }

    /// The shop sells only outside a battle, including a wild encounter waiting on the field.
    public var canShop: Bool { battle == nil }

    /// HGSS shop quantity ceiling: what the money buys, what the bag can still hold (0 when locked or in a battle).
    public func purchasableQuantity(of item: InventoryItem) -> Int {
        guard canShop, active != nil, let offer = StoreCatalog.offer(for: item), offer.price > 0,
              offer.isUnlocked(in: self) else { return 0 }
        return max(0, min(money / offer.price, Inventory.maximumQuantity - inventory.quantity(of: item)))
    }

    /// All or nothing: buys `quantity` only if every one fits the money and the bag.
    @discardableResult
    public mutating func purchase(_ item: InventoryItem, quantity: Int = 1) -> Bool {
        guard quantity >= 1, quantity <= purchasableQuantity(of: item), let offer = StoreCatalog.offer(for: item) else { return false }
        money -= offer.price * quantity
        inventory.add(item, count: quantity)
        message = quantity == 1
            ? L10n.t("{item|을/를} 구입했습니다.", ["item": item.displayName])
            : L10n.t("{item|을/를} {quantity}개 구입했습니다.", ["item": item.displayName, "quantity": "\(quantity)"])
        return true
    }

    func clampingLegacyInventory() -> TrainerGame {
        var game = self
        game.inventory = inventory.clampedToLimit()
        return game
    }

    public mutating func buyBall() { _ = purchase(.pokeBall) }
    public mutating func buyPotion() { _ = purchase(.potion) }
    public mutating func buyEther() { _ = purchase(.ether) }

    @discardableResult
    public mutating func useItem(_ item: InventoryItem, moveSlot: Int? = nil, now: Date = Date()) -> Bool {
        if battle != nil { return useBattleItem(item, moveSlot: moveSlot, now: now) }
        guard let index = pokemon.firstIndex(where: { $0.id == activeID }) else { return false }
        if applyRecoveryItem(item, to: index, moveSlot: moveSlot) {
            message = L10n.t("{item|을/를} 사용했다.", ["item": item.displayName])
            return true
        }
        guard item == .ppUp,
              let slot = moveSlot,
              pokemon[index].moves.indices.contains(slot),
              inventory.quantity(of: item) > 0,
              pokemon[index].moves[slot].applyPPUp() else { return false }
        _ = inventory.consume(item)
        message = L10n.t("{move}의 최대 PP가 늘어났다.", ["move": MoveDisplayName.name(for: pokemon[index].moves[slot])])
        return true
    }

    @discardableResult
    public mutating func useBattleItem(_ item: InventoryItem, moveSlot: Int? = nil, now: Date = Date()) -> Bool {
        guard var battle, battle.wild.hp > 0,
              let index = pokemon.firstIndex(where: { $0.id == activeID }),
              applyRecoveryItem(item, to: index, moveSlot: moveSlot) else { return false }
        battle.log = L10n.t("{item|을/를} 사용했다!", ["item": item.displayName])
        if resolveOpponentTurn(&battle, activeIndex: index, now: now) { return true }
        self.battle = battle
        return true
    }

    /// Battle resolution adapter for a future local or server-authoritative gym battle.
    @discardableResult
    public mutating func applyGymBattleResult(_ result: GymBattleResult) -> Bool {
        guard !serverAuthority, result.outcome == .victory,
              let expected = GymBadge.next(after: earnedGymBadges.count), expected == result.badge else { return false }
        earnedGymBadges.append(EarnedGymBadge(badge: result.badge, earnedAt: result.resolvedAt))
        if result.badge == .thunder { receiveExpShare() }
        message = L10n.t("{badge|을/를} 받았다!", ["badge": result.badge.displayName])
        return true
    }

    /// Domain entry point for a future move-effect resolver. It deliberately does not award XP or badges.
    @discardableResult
    public mutating func applyStatus(_ status: BattleStatus, to pokemonID: UUID) -> Bool {
        if let activeIndex = pokemon.firstIndex(where: { $0.id == pokemonID }) {
            pokemon[activeIndex].status = status
            return true
        }
        guard var battle, battle.wild.id == pokemonID else { return false }
        battle.wild.status = status
        self.battle = battle
        return true
    }

    public mutating func usePotion() { _ = useItem(.potion) }
    public mutating func useEther() { _ = useItem(.ether) }

    mutating func applyRecoveryItem(_ item: InventoryItem, to index: Int, moveSlot: Int?) -> Bool {
        if let restoredHP = item.revivalHP(maximumHP: pokemon[index].maxHP) {
            guard pokemon[index].hp == 0, inventory.consume(item) else { return false }
            pokemon[index].hp = restoredHP
            pokemon[index].status = nil
            return true
        }
        if let restoreAmount = item.ppRestoreAmount {
            guard let slot = resolvedMoveSlot(moveSlot, for: index), inventory.consume(item) else { return false }
            let amount = restoreAmount == .max ? pokemon[index].moves[slot].maxPP : restoreAmount
            pokemon[index].moves[slot].pp = min(pokemon[index].moves[slot].maxPP, pokemon[index].moves[slot].pp + amount)
            return true
        }
        if let stat = item.effortStat {
            guard battle == nil, let evs = GamePokemon.vitaminEffort(pokemon[index].effortValues, stat: stat), inventory.consume(item) else { return false }
            pokemon[index].effortValues = evs
            pokemon[index].progression.changeFriendship(low: 5, middle: 3, high: 2) // sFriendshipModTable VITAMIN
            var random = LocalBattleRandom(state: 1)
            pokemon[index].refreshLocalStats(random: &random)
            return true
        }
        guard pokemon[index].hp > 0 else { return false }
        if let healingAmount = item.healingAmount {
            // Full Restore also cures a status at full HP.
            guard pokemon[index].hp < pokemon[index].maxHP || item == .fullRestore && pokemon[index].status != nil,
                  inventory.consume(item) else { return false }
            if item == .fullRestore { pokemon[index].status = nil }
            let amount = healingAmount == .max ? pokemon[index].maxHP : healingAmount
            pokemon[index].hp = min(pokemon[index].maxHP, pokemon[index].hp + amount)
            return true
        }
        if let status = pokemon[index].status, item.cures(status), inventory.consume(item) {
            pokemon[index].status = nil
            return true
        }
        return false
    }

    /// What a battle bag item would do on the battle party screen, without saving: the Pokémon afterwards and the
    /// line `BattlePartyText_PrintUseItemEffect` prints (revival, then HP restored, then the cure), or nil if it
    /// has no effect. Lines shared with the field party menu reuse its text.
    public func battlePartyItemEffect(_ item: InventoryItem, on id: UUID) -> (pokemon: GamePokemon, message: String)? {
        var preview = self
        guard let index = preview.pokemon.firstIndex(where: { $0.id == id }) else { return nil }
        let before = preview.pokemon[index]
        guard preview.applyRecoveryItem(item, to: index, moveSlot: nil) else { return nil }
        let after = preview.pokemon[index]
        // BattleParty_Text_ItemRevivedPokemon; the Korean ROM line was not available.
        let message = before.hp == 0 ? L10n.t("{pokemon|은/는} 기절에서 회복했다!", ["pokemon": PokemonDisplayName.name(of: after)])
            : Self.fieldUseMessage(item, before: before, after: after)
        return (after, message)
    }

    /// HGSS party menu result lines (`PartyMenu_GetItemUseMessage` and `PartyMenu_ItemUseFunc_HPRestore`,
    /// msg_0300 65–72 and 92). English is the original text; the Korean ROM text was not available.
    static func fieldUseMessage(_ item: InventoryItem, before: GamePokemon, after: GamePokemon) -> String {
        let name = PokemonDisplayName.name(of: after)
        if item.ppRestoreAmount != nil { return L10n.t("PP가 회복되었다.") }
        if let stat = item.effortStat {
            let names = ["HP", L10n.t("공격"), L10n.t("방어"), L10n.t("특수공격"), L10n.t("특수방어"), L10n.t("스피드")]
            return L10n.t("{pokemon}의 {stat} 기초 포인트가 올랐다!", ["pokemon": name, "stat": names[stat]])
        }
        if before.hp == 0 { return L10n.t("{pokemon|은/는} 기력을 회복했다.", ["pokemon": name]) }
        if after.hp != before.hp {
            return L10n.t("{pokemon}의 HP가 {amount} 회복되었다.", ["pokemon": name, "amount": "\(after.hp - before.hp)"])
        }
        switch item == .fullHeal || item == .fullRestore ? nil : before.status {
        case .poison: return L10n.t("{pokemon}의 독은 깨끗이 사라졌다.", ["pokemon": name])
        case .paralysis: return L10n.t("{pokemon}의 마비가 풀렸다.", ["pokemon": name])
        case .burn: return L10n.t("{pokemon}의 화상이 나았다.", ["pokemon": name])
        case .freeze: return L10n.t("{pokemon}의 얼음이 녹았다.", ["pokemon": name])
        case .sleep: return L10n.t("{pokemon|은/는} 눈을 떴다.", ["pokemon": name])
        case nil: return L10n.t("{pokemon|은/는} 건강해졌다.", ["pokemon": name])
        }
    }

    private func resolvedMoveSlot(_ requestedSlot: Int?, for pokemonIndex: Int) -> Int? {
        if let requestedSlot, pokemon[pokemonIndex].moves.indices.contains(requestedSlot),
           pokemon[pokemonIndex].moves[requestedSlot].pp < pokemon[pokemonIndex].moves[requestedSlot].maxPP {
            return requestedSlot
        }
        return pokemon[pokemonIndex].moves.indices.first { pokemon[pokemonIndex].moves[$0].pp < pokemon[pokemonIndex].moves[$0].maxPP }
    }

    mutating func resolveOpponentTurn(_ battle: inout BattleState, activeIndex: Int, now: Date) -> Bool {
        let damage = max(1, battle.wild.progression.profile.level / 2 + 2)
        pokemon[activeIndex].hp = max(0, pokemon[activeIndex].hp - damage)
        if pokemon[activeIndex].hp > 0 { return false }
        let loss = money / 10
        money -= loss
        pokemon[activeIndex].hp = pokemon[activeIndex].maxHP
        self.battle = nil
        lastResolvedAt = now
        message = L10n.t("배틀에서 져서 {loss}원을 잃었다.", ["loss": "\(loss)"])
        return true
    }
}
