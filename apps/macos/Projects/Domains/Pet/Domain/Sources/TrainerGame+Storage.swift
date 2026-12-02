import Foundation

// MARK: - PC storage (spec 2026-11-15-pc-storage)

extension TrainerGame {
    /// Highest level among the party and the PC boxes; 0 with no Pokémon.
    var highestOwnedLevel: Int { (pokemon + storage.allPokemon).lazy.map { $0.progression.profile.level }.max() ?? 0 }

    public func pokemon(at location: StorageLocation) -> GamePokemon? {
        pokemon(at: location, now: Date())
    }

    func pokemon(at location: StorageLocation, now: Date) -> GamePokemon? {
        guard let pet = storedPokemon(at: location) else { return nil }
        if case .box = location { return storage.rested(pet, now: now) }
        return pet
    }

    private func storedPokemon(at location: StorageLocation) -> GamePokemon? {
        switch location {
        case .party(let index): pokemon.indices.contains(index) ? pokemon[index] : nil
        case .box(let box, let slot):
            storage.boxes.indices.contains(box) && (0..<PokemonStorage.slotsPerBox).contains(slot) ? storage.boxes[box].slots[slot] : nil
        }
    }

    /// Local saves send a full-party capture to the boxes; with every box full no ball can be thrown.
    var canStoreCapture: Bool { serverAuthority || pokemon.count < Self.maximumPokemonCount || !storage.isFull }

    /// Fill from Box 1 and open the receiving box on the next PC visit.
    mutating func storeCaptured(_ caught: GamePokemon, now: Date = Date()) -> (box: Int, previous: Int)? {
        guard !serverAuthority, let spot = storage.firstEmptySlot(from: 0) else { return nil }
        let previous = storage.currentBox
        storage.place(caught, box: spot.box, slot: spot.slot, now: now)
        storage.currentBox = spot.box
        return (spot.box, previous)
    }

    static func transferMessage(_ pet: GamePokemon, box: Int, previous: Int, storage: PokemonStorage) -> String {
        let name = PokemonDisplayName.name(of: pet)
        // A destination after the previous box proves that the scan found that previous box full.
        return box <= previous
            ? L10n.t("{pokemon|은/는}\n{box|으로/로} 전송되었다!", ["pokemon": name, "box": storage.name(of: box)])
            : L10n.t("{previous|이/가} 가득 차서\n{pokemon|은/는} {box|으로/로} 전송되었다!", ["previous": storage.name(of: previous), "pokemon": name, "box": storage.name(of: box)])
    }

    /// HGSS `BoxAppMan_OnLastAliveMon`: the party may lose this Pokémon only if it is fainted or another one can fight.
    private func partyCanLose(_ index: Int) -> Bool {
        pokemon.count > 1 && (pokemon[index].hp == 0 || pokemon.indices.contains { $0 != index && pokemon[$0].hp > 0 })
    }

    private mutating func reassignActiveIfNeeded() {
        guard !pokemon.contains(where: { $0.id == activeID }) else { return }
        activeID = (pokemon.first { $0.hp > 0 } ?? pokemon.first)?.id
    }

    private func isValid(_ location: StorageLocation) -> Bool {
        switch location {
        case .party(let index): (0..<Self.maximumPokemonCount).contains(index)
        case .box(let box, let slot): (0..<PokemonStorage.boxCount).contains(box) && (0..<PokemonStorage.slotsPerBox).contains(slot)
        }
    }

    public mutating func selectBox(_ index: Int) {
        guard (0..<PokemonStorage.boxCount).contains(index) else { return }
        storage.currentBox = index
    }

    /// Sets or clears (empty text) the nickname of a party or PC Pokémon. Answers a pending nickname question.
    @discardableResult
    public mutating func renamePokemon(_ id: UUID, to text: String) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        if let index = pokemon.firstIndex(where: { $0.id == id }) {
            pokemon[index].nickname = PokemonNickname.normalized(text, species: pokemon[index].name)
        } else if let box = storage.boxes.firstIndex(where: { $0.slots.contains { $0?.id == id } }),
                  let slot = storage.boxes[box].slots.firstIndex(where: { $0?.id == id }),
                  var stored = storage.boxes[box].slots[slot] {
            stored.nickname = PokemonNickname.normalized(text, species: stored.name)
            storage.boxes[box].slots[slot] = stored
        } else {
            return .invalid
        }
        if nicknameOfferID == id { nicknameOfferID = nil }
        return nil
    }

    /// "No" to the nickname question after a catch.
    public mutating func dismissNicknameOffer() {
        nicknameOfferID = nil
    }

    /// HGSS NAME: trimmed, cut to 8 characters; an empty name restores the default.
    @discardableResult
    public mutating func renameBox(_ index: Int, to name: String) -> StorageRejection? {
        guard (0..<PokemonStorage.boxCount).contains(index) else { return .invalid }
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(PokemonStorage.nameLimit))
        storage.boxes[index].name = trimmed.isEmpty || trimmed == PokemonStorage.defaultName(index) ? nil : trimmed
        return nil
    }

    @discardableResult
    public mutating func setWallpaper(_ index: Int, to wallpaper: Int) -> StorageRejection? {
        guard (0..<PokemonStorage.boxCount).contains(index), (0..<PokemonStorage.wallpaperCount).contains(wallpaper) else { return .invalid }
        storage.boxes[index].wallpaper = wallpaper == index % PokemonStorage.wallpaperCount ? nil : wallpaper
        return nil
    }

    /// Party → first empty slot of `box`.
    @discardableResult
    public mutating func deposit(partyIndex: Int, toBox box: Int, now: Date = Date()) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        guard pokemon.indices.contains(partyIndex), (0..<PokemonStorage.boxCount).contains(box) else { return .invalid }
        guard partyCanLose(partyIndex) else { return .lastHealthy }
        guard let slot = storage.boxes[box].slots.firstIndex(where: { $0 == nil }) else { return .boxFull }
        let pet = pokemon.remove(at: partyIndex)
        storage.place(pet, box: box, slot: slot, now: now)
        reassignActiveIfNeeded()
        return nil
    }

    /// Box → end of the party.
    @discardableResult
    public mutating func withdraw(box: Int, slot: Int, now: Date = Date()) -> StorageRejection? {
        guard pokemon.count < Self.maximumPokemonCount || battle != nil else { return .partyFull }
        return move(from: .box(box, slot), to: .party(pokemon.count), now: now)
    }

    /// Moves into an empty slot or swaps with the occupant. `.party(pokemon.count)` appends to the party.
    @discardableResult
    public mutating func move(from source: StorageLocation, to target: StorageLocation, now: Date = Date()) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        guard isValid(source), isValid(target) else { return .invalid }
        guard source != target else { return nil }
        guard let moving = storedPokemon(at: source) else { return .empty }
        let occupant = storedPokemon(at: target)
        switch (source, target) {
        case (.party, .party):
            guard let occupant else { return .invalid }
            swapPokemon(moving.id, occupant.id)
        case let (.party(from), .box(box, slot)):
            if let occupant {
                let arriving = storage.rested(occupant, now: now)
                guard arriving.hp > 0 || partyCanLose(from) else { return .lastHealthy }
                pokemon[from] = arriving
                storage.clearRest(for: occupant.id)
            } else {
                guard partyCanLose(from) else { return .lastHealthy }
                pokemon.remove(at: from)
            }
            storage.place(moving, box: box, slot: slot, now: now)
        case let (.box(box, slot), .party(to)):
            let arriving = storage.rested(moving, now: now)
            if let occupant {
                guard arriving.hp > 0 || partyCanLose(to) else { return .lastHealthy }
                pokemon[to] = arriving
                storage.place(occupant, box: box, slot: slot, now: now)
            } else {
                guard pokemon.count < Self.maximumPokemonCount else { return .partyFull }
                pokemon.append(arriving)
                storage.boxes[box].slots[slot] = nil
            }
            storage.clearRest(for: moving.id)
        case let (.box(fromBox, fromSlot), .box(toBox, toSlot)):
            storage.boxes[fromBox].slots[fromSlot] = occupant
            storage.boxes[toBox].slots[toSlot] = moving
        }
        reassignActiveIfNeeded()
        return nil
    }

    @discardableResult
    public mutating func release(at location: StorageLocation) -> StorageRejection? {
        guard battle == nil else { return .inBattle }
        guard isValid(location) else { return .invalid }
        guard let pet = storedPokemon(at: location) else { return .empty }
        switch location {
        case .party(let index):
            guard partyCanLose(index) else { return .lastHealthy }
            keepExpShare(of: pet)
            pokemon.remove(at: index)
            reassignActiveIfNeeded()
        case .box(let box, let slot):
            keepExpShare(of: pet)
            storage.boxes[box].slots[slot] = nil
            storage.clearRest(for: pet.id)
        }
        return nil
    }

    /// Save schema 1 → 2 (spec D4): the pending capture and any party overflow move into the boxes.
    public mutating func migrateIntoStorage() {
        guard !serverAuthority else { return }
        var moving: [GamePokemon] = []
        if pokemon.count > Self.maximumPokemonCount {
            moving = Array(pokemon[Self.maximumPokemonCount...])
            pokemon.removeSubrange(Self.maximumPokemonCount...)
        }
        if let pending = pendingCapturedPokemon { moving.append(pending) }
        guard !moving.isEmpty else { return }
        for pet in moving {
            guard let spot = storage.firstEmptySlot(from: 0) else { break }
            storage.boxes[spot.box].slots[spot.slot] = pet
        }
        if let pending = pendingCapturedPokemon {
            pendingCapturedPokemon = nil
            message = Self.transferMessage(pending, box: 0, previous: 0, storage: storage)
        }
        reassignActiveIfNeeded()
    }
}
