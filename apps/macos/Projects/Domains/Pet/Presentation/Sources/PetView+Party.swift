import AppKit
import PetDomain
import SwiftUI

extension PetView {
    private var partyMenuOnLeft: Bool {
        (store.game.pokemon.firstIndex { $0.id == partyMenuID } ?? 0) % 2 == 1
    }

    private var partyMenuOptions: [HGSSPartyContextMenu.Option] {
        if partyMenuShowsItems { return HGSSPartyContextMenu.itemOptions }
        let target = store.game.pokemon.first { $0.id == partyMenuID }
        return HGSSPartyContextMenu.options(
            inBattle: store.game.battle != nil, isLocalOnly: store.online == nil,
            canLead: target.map { $0.hp > 0 && $0.id != store.game.activeID } ?? false)
    }

    var isPartyFlowOpen: Bool { partyNotice != nil || partyMenuID != nil || partySwapSourceID != nil }

    func closePartyFlow() {
        guard !partySwapping else { return }
        partyMenuID = nil; partySwapSourceID = nil; partyMenuCursor = 0; partyMenuShowsItems = false; partyNotice = nil
    }

    /// A click or Enter on a slot: opens the context menu, or completes SWITCH when a source is chosen.
    func selectPartySlot(_ id: UUID) {
        guard !presentsStatusModal, namingPokemonID == nil, !partySwapping else { return }
        partyBackSelected = false
        partyNotice = nil; partyMenuShowsItems = false
        selectedPartyID = id
        // An egg opens its memo; it cannot be switched (Johto stage 6, kept out of `pokemon`).
        if id == store.game.egg?.id { partySwapSourceID = nil; openPartySummary(id); return }
        if let source = partySwapSourceID {
            partySwapSourceID = nil
            // Choosing the source again cancels without a swap, as in HGSS.
            if source != id {
                partySwapping = true
                Task { await animatePartySwap(source, id) }
            }
        } else {
            partyMenuID = id; partyMenuCursor = 0
        }
    }

    private func choosePartyMenu(_ option: HGSSPartyContextMenu.Option) {
        guard !presentsStatusModal, namingPokemonID == nil, let id = partyMenuID else { return }
        partyMenuID = nil; partyMenuCursor = 0; partyMenuShowsItems = false
        switch option {
        case .summary: openPartySummary(id)
        case .lead: store.chooseActive(id)
        case .item: partyMenuID = id; partyMenuShowsItems = true
        case .give: openBagToGive(id)
        case .take: takeHeldItem(id)
        case .swap: partySwapSourceID = id
        case .nickname: namingPokemonID = id
        case .quit, .enter, .noEntry: break
        }
    }

    private func openBagToGive(_ id: UUID) {
        heldItemRecipientID = id
        bagRecoveryOnly = false; bagCategory = .medicine
        screenEntry += 1
        destination = .bag
    }

    private func takeHeldItem(_ id: UUID) {
        guard let pet = store.game.pokemon.first(where: { $0.id == id }) else { return }
        let name = PokemonDisplayName.name(of: pet)
        partyNotice = store.changeHeldItem { $0.takeItem(from: id) }?.message(pokemon: name)
            ?? L10n.t("{pokemon}에게서 {item|을/를} 맡았다.", ["pokemon": name, "item": pet.heldItemDisplayName ?? ""])
    }

    /// Back to the screen GIVE started from: the bag, or the party when it already named the Pokémon.
    func closeHeldItemPanel() {
        selectedRecoveryItem = nil; givingItem = nil
        if heldItemRecipientID != nil { destination = .party }
    }

    func handlePartyFlowKey(_ key: GameKey) -> Bool {
        if partySwapping { return true }
        if partyNotice != nil {
            partyNotice = nil
            return [.confirm, .cancel, .back].contains(key)
        }
        if partyMenuID != nil {
            let options = partyMenuOptions
            switch key {
            case .up: partyMenuCursor = (partyMenuCursor + options.count - 1) % options.count
            case .down: partyMenuCursor = (partyMenuCursor + 1) % options.count
            case .confirm: choosePartyMenu(options[min(partyMenuCursor, options.count - 1)])
            case .cancel, .back: closePartyFlow()
            default: return false
            }
            return true
        }
        let members = Array(store.game.pokemon.prefix(store.rosterMaximumPokemonCount)).map(\.id) + [store.game.egg?.id].compactMap { $0 }
        let index = members.firstIndex { $0 == selectedPartyID } ?? 0
        switch key {
        case .confirm: if members.indices.contains(index) { selectPartySlot(members[index]) }
        case .cancel, .back: closePartyFlow()
        case .up, .down, .left, .right, .number:
            // Target selection skips the back button; HGSS moves only between occupied slots here.
            let next = GamePartyNavigation.move(key, index: index, count: members.count)
            if members.indices.contains(next) { selectedPartyID = members[next] }
        default: return false
        }
        return true
    }

    /// HGSS `sub_0207FD6C`: both panels slide out in 16 steps of 8 DS pixels (left column left, right column right),
    /// trade contents, then slide back. Reduced motion swaps at once.
    private func animatePartySwap(_ source: UUID, _ target: UUID) async {
        defer { partySwapping = false; partySwapOffsets = [:] }
        guard let a = store.game.pokemon.firstIndex(where: { $0.id == source }),
              let b = store.game.pokemon.firstIndex(where: { $0.id == target }) else { return }
        guard !reduceMotion else { store.swapPokemon(source, target); return }
        func place(_ step: Int) {
            partySwapOffsets = [a: CGFloat(a % 2 == 0 ? -step : step) * HGSS.ds(8),
                                b: CGFloat(b % 2 == 0 ? -step : step) * HGSS.ds(8)]
        }
        for step in 1...16 { place(step); try? await Task.sleep(nanoseconds: 16_666_667) }
        store.swapPokemon(source, target)
        for step in stride(from: 15, through: 0, by: -1) { place(step); try? await Task.sleep(nanoseconds: 16_666_667) }
    }

    private func openPartySummary(_ id: UUID) {
        partyBackSelected = false
        selectedPartyID = id; showsPartySummary = true
        store.recordDisplay(.panel(.summary, byUser: true))
    }

    var partyContent: some View {
      Group {
        if showsPartySummary, let egg = store.game.egg, egg.id == selectedPartyID {
            HGSSEggSummaryView(egg: egg, onBack: { showsPartySummary = false })
        } else if showsPartySummary, let selected = store.game.pokemon.first(where: { $0.id == selectedPartyID }) {
            PartyPokemonSummaryView(pokemon: selected, sprite: HGSSBattleSpriteStore.image(name: selected.appearanceName, back: false, shiny: selected.isShiny) ?? sprite(selected.appearanceName),
                isActive: selected.id == store.game.activeID,
                onBack: { showsPartySummary = false },
                onHeal: { bagRecoveryOnly = true; destination = .bag },
                onChooseActive: { store.chooseActive(selected.id) },
                canChooseActive: selected.hp > 0 && store.game.battle == nil,
                onLearn: store.canPresentMoveLearning ? { moveID, slot in store.chooseLearnedMove(pokemonID: selected.id, moveID: moveID, replacing: slot) } : nil,
                learningFeedback: store.online == nil ? nil : store.battleFeedback, learningBusy: store.gameCommandInFlight,
                onLearningShown: { move in recordLearningShown(pokemonID: selected.id, move: move, surface: .summary) },
                party: store.game.pokemon, menuIcon: menuIcon, onSelectPokemon: { selectedPartyID = $0 },
                unownForms: store.game.collectedUnownForms)
        } else {
        VStack(alignment: .leading, spacing: 6) {
            if store.game.pokemon.isEmpty {
                starterSelection
            } else {
                // 328: the rows end at 304; the background runs on to the prompt bar instead of leaving a flat strip.
                HGSSPartyGrid(maximum: store.rosterMaximumPokemonCount, height: 328) { partySlot(at: $0) }
                    // The menu opens over the other column so it never hides the Pokémon it is about.
                    .overlay(alignment: partyMenuOnLeft ? .bottomLeading : .bottomTrailing) {
                        if partyMenuID != nil {
                            HGSSPartyContextMenu(options: partyMenuOptions, selectedIndex: partyMenuCursor,
                                                 onSelect: choosePartyMenu)
                                .padding(HGSS.Metrics.gap)
                        }
                    }
            }
            rosterResolutionContent
        }
        }
      }
    }

    @ViewBuilder
    private func partySlot(at index: Int) -> some View {
        if store.game.pokemon.indices.contains(index) {
            let pokemon = store.game.pokemon[index]
            Button { selectPartySlot(pokemon.id) } label: {
                partyCard(pokemon, isSelected: !partyBackSelected && selectedPartyID == pokemon.id, isLead: index == 0,
                          isSwapSource: partySwapSourceID == pokemon.id)
            }
            .buttonStyle(.plain)
            .disabled(partySwapping)
            .offset(x: partySwapOffsets[index] ?? 0)
        } else if index == store.game.pokemon.count, let egg = store.game.egg {
            Button { selectPartySlot(egg.id) } label: {
                HGSSPartyEggCard(isSelected: !partyBackSelected && selectedPartyID == egg.id)
            }
            .buttonStyle(.plain)
            .disabled(partySwapping)
        } else {
            HGSSPartyArtwork(name: "party-empty")
                .frame(width: HGSS.ds(128), height: HGSS.ds(48))
                .accessibilityLabel(L10n.t("빈 포켓몬 슬롯"))
        }
    }

    private func partyCard(_ pokemon: GamePokemon, isSelected: Bool, isLead: Bool, isSwapSource: Bool = false) -> some View {
        HGSSPartyCard(pokemon: pokemon, isSelected: isSelected, isActive: pokemon.id == store.game.activeID, isLead: isLead,
                      isSwapSource: isSwapSource) {
            menuIconView(pokemon.appearanceName, size: 64)
        }
    }
}
