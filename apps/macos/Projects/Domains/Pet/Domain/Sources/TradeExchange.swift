import Foundation

/// What a nearby trainer sees of the player: the Trainer Card's name, look and ID. Nothing else of the save is sent.
public struct TradeTrainer: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let appearance: TrainerProfile.Appearance
    /// The six characters the Trainer Card prints, always derived from the ID so a peer cannot show another one.
    public var idText: String { TrainerProfile.idText(for: id) }

    public init(_ profile: TrainerProfile) {
        id = profile.id
        name = profile.name
        appearance = profile.appearance
    }

    /// Names from another Mac get the same trimming and seven-character limit as one typed here.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        appearance = try values.decode(TrainerProfile.Appearance.self, forKey: .appearance)
        guard let name = TrainerProfile.normalizedName(try values.decode(String.self, forKey: .name)) else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: values, debugDescription: "empty trainer name")
        }
        self.name = name
    }
}

/// Why a nearby trade cannot happen (spec 2026-11-22-local-network-trade).
public enum TradeRejection: Error, Equatable, Sendable {
    case noTrainerCard, busy, notInParty, lastHealthy, illegalPokemon, alreadyOwned

    public var message: String {
        switch self {
        case .noTrainerCard: L10n.t("트레이너 카드를 먼저 만들어 주세요.")
        case .busy: L10n.t("지금은 교환할 수 없어요.")
        case .notInParty: L10n.t("포켓몬을 선택해 주세요.")
        case .lastHealthy: L10n.t("싸울 수 있는 포켓몬이 없어져요!")
        case .illegalPokemon: L10n.t("이 포켓몬은 받을 수 없어요.")
        case .alreadyOwned: L10n.t("이미 가지고 있는 포켓몬이에요.")
        }
    }
}

extension TrainerGame {
    public var tradeTrainer: TradeTrainer? { trainer.map(TradeTrainer.init) }

    /// Trading waits for battles, encounters, captures, evolutions and move choices to be settled.
    public var tradeBlock: TradeRejection? {
        if serverAuthority { return .busy }
        if trainer == nil { return .noTrainerCard }
        let unsettled = battle != nil || pendingEncounter != nil || pendingCapturedPokemon != nil
            || pendingEvolutionPokemonID != nil || nicknameOfferID != nil
        return unsettled ? .busy : nil
    }

    /// The Pokémon as it leaves the save: battle-only state never travels.
    public func pokemonForTrade(_ id: UUID) -> GamePokemon? {
        guard var pet = pokemon.first(where: { $0.id == id }) else { return nil }
        pet.battleSubstitute = nil; pet.battleTypes = nil; pet.battleSpeciesName = nil; pet.battleGender = nil
        pet.temporaryBattleForm = nil
        return pet
    }

    /// Whether `id` may be given for `received` (nil while the other side has not chosen yet).
    public func tradeRejection(giving id: UUID, receiving received: GamePokemon? = nil) -> TradeRejection? {
        if let block = tradeBlock { return block }
        guard pokemon.contains(where: { $0.id == id }) else { return .notInParty }
        let healthyAfter = pokemon.contains { $0.id != id && $0.hp > 0 } || (received.map { $0.hp > 0 } ?? true)
        guard healthyAfter else { return .lastHealthy }
        return received.flatMap(tradeRejection(receiving:))
    }

    /// The other Mac is a trust boundary: its Pokémon passes the same checks as one read from a save file.
    public func tradeRejection(receiving received: GamePokemon) -> TradeRejection? {
        guard LocalGameSaveStore.isLegal(received), received.temporaryBattleForm == nil, received.battleSubstitute == nil else { return .illegalPokemon }
        let owned = pokemon + storage.allPokemon
        return owned.contains { $0.id == received.id } ? .alreadyOwned : nil
    }

    /// Gives one party Pokémon and puts the received one in its slot. Kadabra, Machoke, Graveler and Haunter
    /// arrive waiting to evolve; the evolution scene plays when the menu is next shown.
    @discardableResult
    public mutating func trade(giving id: UUID, receiving received: GamePokemon) -> TradeRejection? {
        if let rejection = tradeRejection(giving: id, receiving: received) { return rejection }
        guard let index = pokemon.firstIndex(where: { $0.id == id }) else { return .notInParty }
        var arrived = received
        arrived.progression.arriveByTrade()
        pokemon[index] = arrived
        if let dex = KantoSpecies.species(named: received.name)?.dexNumber, !caughtSpecies.contains(dex) { caughtSpecies.append(dex) }
        return nil
    }
}

/// The link to nearby Macs. Platform/LocalTrade implements it over Bonjour; tests pair two in memory.
@MainActor
public protocol TradeLink: AnyObject {
    /// Trainers currently advertising on the same network, without this Mac.
    var onPeers: (([TradeTrainer]) -> Void)? { get set }
    var onMessage: ((TradeMessage) -> Void)? { get set }
    /// The connection to the current peer ended.
    var onDisconnect: (() -> Void)? { get set }
    /// Advertises this trainer and looks for others until `stop()`.
    func start(as trainer: TradeTrainer)
    func stop()
    /// Opens the one connection messages travel on; an incoming request opens it from the other side.
    func connect(to peer: TradeTrainer)
    func send(_ message: TradeMessage)
    func disconnect()
}

/// One line of the nearby-trade conversation between two Macs.
public enum TradeMessage: Codable, Equatable, Sendable {
    /// Sent by the trainer who picked the other from the list.
    case request(TradeTrainer)
    case accept(TradeTrainer)
    case decline
    /// The Pokémon put up for trade; sending another replaces it and clears both confirmations.
    case offer(GamePokemon)
    case confirm
    /// Ends the session from any step.
    case cancel
}

/// Both sides run the same steps; the trade is settled once each has confirmed the pair on screen.
public struct TradeSession: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// I asked and wait for the answer.
        case requesting
        /// They asked; I answer.
        case incoming
        case choosing
        /// Both confirmed: apply and play the trade.
        case settled
        case ended(Ending)
    }

    public enum Ending: Equatable, Sendable { case declined, cancelled, disconnected, failed(TradeRejection) }

    public let peer: TradeTrainer
    public private(set) var phase: Phase
    public private(set) var myOffer: GamePokemon?
    public private(set) var theirOffer: GamePokemon?
    public private(set) var iConfirmed = false
    public private(set) var theyConfirmed = false

    public init(requesting peer: TradeTrainer) { self.peer = peer; phase = .requesting }
    public init(incomingFrom peer: TradeTrainer) { self.peer = peer; phase = .incoming }

    public var canConfirm: Bool { phase == .choosing && myOffer != nil && theirOffer != nil && !iConfirmed }

    public mutating func accept(as me: TradeTrainer) -> TradeMessage? {
        guard phase == .incoming else { return nil }
        phase = .choosing
        return .accept(me)
    }

    public mutating func decline() -> TradeMessage? {
        guard phase == .incoming else { return nil }
        phase = .ended(.declined)
        return .decline
    }

    public mutating func offer(_ pokemon: GamePokemon) -> TradeMessage? {
        guard phase == .choosing else { return nil }
        myOffer = pokemon; iConfirmed = false; theyConfirmed = false
        return .offer(pokemon)
    }

    public mutating func confirm() -> TradeMessage? {
        guard canConfirm else { return nil }
        iConfirmed = true
        settleIfBothConfirmed()
        return .confirm
    }

    public mutating func cancel() -> TradeMessage? {
        guard !isOver else { return nil }
        phase = .ended(.cancelled)
        return .cancel
    }

    /// Also ends a settled session whose trade could not be saved.
    public mutating func fail(_ rejection: TradeRejection) { phase = .ended(.failed(rejection)) }
    public mutating func disconnect() { if !isOver { phase = .ended(.disconnected) } }

    public var isOver: Bool {
        if case .ended = phase { return true }
        return phase == .settled
    }

    /// Applies the other side's line. Lines that do not fit the current step are ignored.
    public mutating func receive(_ message: TradeMessage) {
        switch (message, phase) {
        case (.accept(let trainer), .requesting) where trainer.id == peer.id: phase = .choosing
        case (.decline, .requesting): phase = .ended(.declined)
        case (.offer(let pokemon), .choosing): theirOffer = pokemon; iConfirmed = false; theyConfirmed = false
        case (.confirm, .choosing) where myOffer != nil && theirOffer != nil: theyConfirmed = true; settleIfBothConfirmed()
        case (.cancel, _) where !isOver: phase = .ended(.cancelled)
        default: break
        }
    }

    private mutating func settleIfBothConfirmed() {
        if iConfirmed && theyConfirmed { phase = .settled }
    }
}
