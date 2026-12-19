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
    case localAdventureRequired, noTrainerCard, battleInProgress, capturePending, evolutionPending, nicknamePending
    case saveFailed, pendingTrade, notInParty, lastHealthy, illegalPokemon, alreadyOwned
    /// The other side could not save the trade, so this side took it back.
    case peerFailed
    /// This side's Pokémon breaks the game's rules (an edited save), so it is not offered (spec 2026-11-27-tampered-trade-notice).
    case tamperedPokemon
    /// The other side refused this side's offer because it breaks the game's rules.
    case offerRefused
    /// The other app predates the Volt Tackle Pikachu (spec 2026-12-07-wild-pikachu-volt-tackle) or the Johto species
    /// and their moves, and would refuse this Pokémon as edited.
    case peerNeedsUpdate

    public var message: String {
        switch self {
        case .noTrainerCard: L10n.t("트레이너 카드를 먼저 만들어 주세요.")
        case .localAdventureRequired: L10n.t("교환은 로컬 모험에서 쓸 수 있어요.")
        case .battleInProgress: L10n.t("배틀 중이에요.\n배틀을 마친 뒤 교환해 주세요.")
        case .capturePending: L10n.t("방금 포켓몬을 잡았어요.\n함께할 포켓몬을 골라 주세요.")
        case .evolutionPending: L10n.t("진화할 포켓몬이 있어요.\n진화 화면을 먼저 마쳐 주세요.")
        case .nicknamePending: L10n.t("잡은 포켓몬에게\n별명을 줄지 먼저 골라 주세요.")
        case .saveFailed: L10n.t("교환을 저장하지 못했어요.\n다시 시도해 주세요.")
        case .pendingTrade: L10n.t("새 교환 전에 지난 상대와 교환 화면에서 다시 만나 주세요.")
        case .notInParty: L10n.t("포켓몬을 선택해 주세요.")
        case .lastHealthy: L10n.t("싸울 수 있는 포켓몬이 없어져요!")
        case .illegalPokemon: L10n.t("이 포켓몬은 받을 수 없어요.")
        case .alreadyOwned: L10n.t("이미 가지고 있는 포켓몬이에요.")
        case .peerFailed: L10n.t("상대가 교환을 마치지 못해 원래대로 되돌렸어요.")
        case .tamperedPokemon: L10n.t("조작된 포켓몬은\n교환할 수 없어요.")
        case .offerRefused: L10n.t("보낸 포켓몬이 규칙에 맞지 않아요.\n조작된 포켓몬은 교환할 수 없어요.")
        case .peerNeedsUpdate: L10n.t("상대가 앱을 업데이트하면\n이 포켓몬을 받을 수 있어요.")
        }
    }
}

extension TrainerGame {
    public var tradeTrainer: TradeTrainer? { trainer.map(TradeTrainer.init) }

    /// The first outstanding task is the one shown in the trade dialogue.
    public var tradeBlock: TradeRejection? {
        if serverAuthority { return .localAdventureRequired }
        if trainer == nil { return .noTrainerCard }
        if battle != nil { return .battleInProgress }
        if pendingCapturedPokemon != nil { return .capturePending }
        if nicknameOfferID != nil { return .nicknamePending }
        if pendingEvolutionPokemonID != nil { return .evolutionPending }
        return nil
    }

    /// The Pokémon as it leaves the save: battle-only state never travels.
    public func pokemonForTrade(_ id: UUID) -> GamePokemon? {
        guard var pet = pokemon.first(where: { $0.id == id }) else { return nil }
        pet.battleSubstitute = nil; pet.battleVanished = nil; pet.battleTypes = nil; pet.battleSpeciesName = nil; pet.battleGender = nil
        pet.temporaryBattleForm = nil; pet.knockedOffItem = nil
        if pet.heldItem == InventoryItem.expShare.heldID { pet.heldItem = nil }
        return pet
    }

    /// Whether `id` may be given for `received` (nil while the other side has not chosen yet).
    /// `peerAcceptsVoltTackle` and `peerAcceptsJohto` are false for an app that never said it reads a Volt Tackle Pikachu
    /// or the Johto species and moves.
    public func tradeRejection(giving id: UUID, receiving received: GamePokemon? = nil, peerAcceptsVoltTackle: Bool = true,
                               peerAcceptsJohto: Bool = true,
                               johto: Bool = JohtoRelease.isEnabled) -> TradeRejection? {
        if let block = tradeBlock { return block }
        guard unsettledTrade == nil else { return .pendingTrade }
        guard let mine = pokemon.first(where: { $0.id == id }) else { return .notInParty }
        // The same check the other side runs: an edited Pokémon is stopped here, with the reason, before it is offered.
        guard mine.followsGameRules else { return .tamperedPokemon }
        // An older app would refuse it as edited and block this trainer, so it is not offered there.
        guard peerAcceptsVoltTackle || !mine.knowsVoltTackle, peerAcceptsJohto || mine.isReadableByKantoApps else { return .peerNeedsUpdate }
        let healthyAfter = pokemon.contains { $0.id != id && $0.hp > 0 } || (received.map { $0.hp > 0 } ?? true)
        guard healthyAfter else { return .lastHealthy }
        return received.flatMap { tradeRejection(receiving: $0, giving: id, johto: johto) }
    }

    /// The other Mac is a trust boundary: its Pokémon passes the same checks as one read from a save file.
    public func tradeRejection(receiving received: GamePokemon, giving outgoingID: UUID? = nil,
                               johto: Bool = JohtoRelease.isEnabled) -> TradeRejection? {
        // Offers can cross before the player chooses. A same-species swap may still be legal.
        guard PokemonLegality.verified(received) != nil else { return .illegalPokemon }
        let possibleOutgoing = outgoingID ?? pokemon.first { $0.name == received.name }?.id
        if holdsUniqueSpecies(named: received.name, excluding: possibleOutgoing, johto: johto) { return .alreadyOwned }
        let owned = pokemon + storage.allPokemon
        return owned.contains { $0.id == received.id } ? .alreadyOwned : nil
    }

    /// Gives one party Pokémon and puts the received one in its slot. Kadabra, Machoke, Graveler and Haunter
    /// arrive waiting to evolve; the evolution scene plays when the menu is next shown.
    /// With `record`, the same save remembers the trade until the other side is known to have saved it too.
    @discardableResult
    public mutating func trade(giving id: UUID, receiving received: GamePokemon, record: (id: UUID, peer: UUID)? = nil) -> TradeRejection? {
        if let rejection = tradeRejection(giving: id, receiving: received) { return rejection }
        guard let index = pokemon.firstIndex(where: { $0.id == id }) else { return .notInParty }
        // What is kept is the Pokémon as this app rebuilt it, not the other Mac's copy.
        guard var arrived = PokemonLegality.verified(received) else { return .illegalPokemon }
        // The Exp. Share stays in the bag, also if the trade is undone.
        var given = pokemon[index]
        keepExpShare(of: given)
        if given.heldItem == InventoryItem.expShare.heldID { given.heldItem = nil }
        arrived.progression.arriveByTrade(holding: arrived.heldItem)
        pokemon[index] = arrived
        recordUnownForm(of: arrived)
        if let dex = KantoSpecies.species(named: received.name)?.dexNumber, !caughtSpecies.contains(dex) { caughtSpecies.append(dex) }
        if let record {
            unsettledTrade = TradeRecord(id: record.id, peer: record.peer, given: given, receivedID: received.id)
            recentTradeIDs = Array((recentTradeIDs + [record.id]).suffix(Self.tradeHistoryLimit))
        }
        return nil
    }

    public static let tradeHistoryLimit = 16
    public static let blockedTraderLimit = 64

    public func isBlocked(_ trainer: UUID) -> Bool { blockedTraders.contains(trainer) }

    /// Stops trading with a trainer. The list keeps the most recent `blockedTraderLimit`.
    public mutating func blockTrader(_ trainer: UUID, name: String? = nil) {
        guard !isBlocked(trainer), trainer != self.trainer?.id else { return }
        blockedTraders = Array((blockedTraders + [trainer]).suffix(Self.blockedTraderLimit))
        let retained = Set(blockedTraders)
        blockedTrainerNames = blockedTrainerNames.filter { retained.contains($0.key) }
        blockedTrainerNames[trainer] = name.flatMap(TrainerProfile.normalizedName)
    }

    public mutating func unblockTrader(_ trainer: UUID) {
        blockedTraders.removeAll { $0 == trainer }
        blockedTrainerNames[trainer] = nil
    }

    /// The other side saved the trade too: nothing is left to check.
    public mutating func settleTrade(_ id: UUID) {
        if unsettledTrade?.id == id { unsettledTrade = nil }
    }

    /// The other side never saved the trade: what was received goes, wherever it is now, and what was given comes
    /// back as it left (its old party slot, else the party's end, else the first free box slot).
    /// Returns false, changing nothing, when there is no such trade or no room for the Pokémon.
    @discardableResult
    public mutating func undoTrade(_ id: UUID, now: Date = Date()) -> Bool {
        guard let record = unsettledTrade, record.id == id, battle == nil, !serverAuthority else { return false }
        var next = self
        let slot = next.pokemon.firstIndex { $0.id == record.receivedID }
        next.storage.remove(record.receivedID)
        let owned = (next.pokemon + next.storage.allPokemon).contains { $0.id == record.given.id }
        if let slot { next.pokemon[slot] = record.given }
        else if owned {}
        else if next.pokemon.count < next.partyRoom { next.pokemon.append(record.given) }
        else if let free = next.storage.firstEmptySlot(from: next.storage.currentBox) {
            next.storage.place(record.given, box: free.box, slot: free.slot, now: now)
        }
        else { return false }
        next.unsettledTrade = nil
        next.recentTradeIDs.removeAll { $0 == id }
        self = next
        return true
    }
}

/// A nearby trade as the save remembers it while the other side's result is unknown.
public struct TradeRecord: Codable, Equatable, Sendable {
    /// The session's ID, the same on both Macs.
    public let id: UUID
    /// The other trainer's ID.
    public let peer: UUID
    /// The Pokémon given, exactly as it left.
    public let given: GamePokemon
    public let receivedID: UUID
}

/// Whether nearby trainers can be looked for at all.
public enum TradeLinkStatus: Equatable, Sendable {
    case searching
    /// macOS refused local network access for this app.
    case permissionDenied
    /// No usable network, or the service could not start.
    case unavailable
}

/// The link to nearby Macs. Platform/LocalTrade implements it over Bonjour; tests pair two in memory.
@MainActor
public protocol NearbyDiscovery: AnyObject {
    func setAdvertising(_ enabled: Bool)
    func setBrowsing(_ enabled: Bool)
    func setDiscoverable(_ enabled: Bool)
}

public extension NearbyDiscovery {
    func setAdvertising(_ enabled: Bool) {}
    func setBrowsing(_ enabled: Bool) {}
    func setDiscoverable(_ enabled: Bool) {}
}

@MainActor
public protocol TradeLink: NearbyDiscovery {
    var onBusyMessage: ((TradeMessage) -> TradeMessage?)? { get set }
    /// Trainers currently advertising on the same network, without this Mac.
    var onPeers: (([TradeTrainer]) -> Void)? { get set }
    var onMessage: ((TradeMessage) -> Void)? { get set }
    /// The connection to the current peer ended.
    var onDisconnect: (() -> Void)? { get set }
    var onStatus: ((TradeLinkStatus) -> Void)? { get set }
    /// Advertises this trainer and looks for others until `stop()`.
    func start(as trainer: TradeTrainer)
    func stop()
    /// Opens the one connection messages travel on; an incoming request opens it from the other side.
    func connect(to peer: TradeTrainer)
    func sendFinal(_ message: TradeMessage)
    func send(_ message: TradeMessage)
    func disconnect()
}

public extension TradeLink {
    var onBusyMessage: ((TradeMessage) -> TradeMessage?)? { get { nil } set {} }
    func sendFinal(_ message: TradeMessage) { send(message); disconnect() }
}

public enum TradeRequestFailure: String, Codable, Sendable {
    case busy, unavailable, retryLater
}

/// One line of the nearby-trade conversation between two Macs.
public enum TradeMessage: Codable, Equatable, Sendable {
    /// Sent by the trainer who picked the other from the list, with the ID both sides file the trade under.
    /// `acceptsVoltTackle`: this app reads a Volt Tackle Pikachu as legal; `acceptsJohto`: it reads #152-251 and their
    /// moves (and baby moves a Heart Scale recalls). Older apps neither send nor read them.
    case request(TradeTrainer, session: UUID, previewsFocus: Bool? = nil, acceptsVoltTackle: Bool? = nil, acceptsJohto: Bool? = nil, detailedReplies: Bool? = nil)
    case accept(TradeTrainer, previewsFocus: Bool? = nil, acceptsVoltTackle: Bool? = nil, acceptsJohto: Bool? = nil)
    case decline
    case unavailable(TradeRequestFailure)
    /// A cursor preview shows a species during selection. Nil clears it.
    case focus(dexNumber: Int?)
    /// The Pokémon put up for trade; sending another replaces it and clears both confirmations.
    case offer(GamePokemon, revision: UUID)
    /// Confirmation applies only to these two selections, even if either Pokémon is selected again later.
    case confirmOffers(mine: UUID, theirs: UUID)
    /// This side saved the swap. A `cancel` in its place means it could not, and the other side takes theirs back.
    case committed
    /// "Did this trade get saved on your side?" Asked when a trainer with an unsettled trade is met again.
    case unsettled(UUID)
    case outcome(UUID, saved: Bool)
    /// Ends the session from any step.
    case cancel
    /// Ends the session because the other side's offer breaks the rules. Older apps cannot read it and drop the
    /// connection, which also ends the trade.
    case offerRefused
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

    public enum Ending: Equatable, Sendable { case unavailable(TradeRequestFailure), declined, cancelled, peerCancelled, disconnected, timedOut, failed(TradeRejection) }

    public let id: UUID
    public let peer: TradeTrainer
    public private(set) var phase: Phase
    public private(set) var myOffer: GamePokemon?
    public private(set) var theirOffer: GamePokemon?
    private var myOfferRevision: UUID?
    private var theirOfferRevision: UUID?
    private var myFocus: Int?
    private var theirFocus: KantoSpecies?
    public private(set) var supportsFocusPreview = false
    public private(set) var peerAcceptsVoltTackle = false
    public private(set) var peerAcceptsJohto = false
    public private(set) var iConfirmed = false
    public private(set) var theyConfirmed = false
    /// The other side saved the swap (or went silent after both confirmed, which counts as saved).
    public private(set) var theyCommitted = false
    /// `theyCommitted` was assumed after silence, not heard.
    public private(set) var commitUnheard = false

    public init(requesting peer: TradeTrainer, id: UUID = UUID()) { self.id = id; self.peer = peer; phase = .requesting }
    public init(incomingFrom peer: TradeTrainer, id: UUID, previewsFocus: Bool = false, acceptsVoltTackle: Bool = false, acceptsJohto: Bool = false) {
        self.id = id; self.peer = peer; phase = .incoming
        supportsFocusPreview = previewsFocus
        peerAcceptsVoltTackle = acceptsVoltTackle
        peerAcceptsJohto = acceptsJohto
    }

    /// After confirming, wait for the other trainer to change their offer or cancel the session to change ours.
    public var canOffer: Bool { phase == .choosing && !iConfirmed }
    public var canConfirm: Bool { canOffer && myOffer != nil && theirOffer != nil }
    public var theirFocusPreview: KantoSpecies? { phase == .choosing ? theirFocus : nil }

    public mutating func accept(as me: TradeTrainer) -> TradeMessage? {
        guard phase == .incoming else { return nil }
        phase = .choosing
        return .accept(me, previewsFocus: true, acceptsVoltTackle: true, acceptsJohto: true)
    }

    public mutating func decline() -> TradeMessage? {
        guard phase == .incoming else { return nil }
        phase = .ended(.declined)
        return .decline
    }

    public mutating func offer(_ pokemon: GamePokemon) -> TradeMessage? {
        guard canOffer else { return nil }
        let revision = UUID()
        myOffer = pokemon; myOfferRevision = revision; theyConfirmed = false
        return .offer(pokemon, revision: revision)
    }

    public mutating func previewFocus(_ species: KantoSpecies?) -> TradeMessage? {
        let dexNumber = species?.dexNumber
        guard supportsFocusPreview, canOffer, myFocus != dexNumber else { return nil }
        myFocus = dexNumber
        return .focus(dexNumber: dexNumber)
    }

    public mutating func confirm() -> TradeMessage? {
        guard canConfirm, let myOfferRevision, let theirOfferRevision else { return nil }
        iConfirmed = true
        myFocus = nil
        settleIfBothConfirmed()
        return .confirmOffers(mine: myOfferRevision, theirs: theirOfferRevision)
    }

    public mutating func cancel() -> TradeMessage? {
        guard !isOver else { return nil }
        phase = .ended(.cancelled)
        return .cancel
    }

    /// Also ends a settled session whose trade could not be saved.
    public mutating func fail(_ rejection: TradeRejection) { phase = .ended(.failed(rejection)) }
    public mutating func disconnect() { if !isOver { phase = .ended(.disconnected) } else if phase == .settled, !theyCommitted { theyCommitted = true; commitUnheard = true } }
    /// No answer to the request in time.
    public mutating func timeOut() { if phase == .requesting { phase = .ended(.timedOut) } }
    /// Both confirmed but the other side's result never came: the trade stands.
    public mutating func assumeCommitted() { if phase == .settled, !theyCommitted { theyCommitted = true; commitUnheard = true } }
    /// A `cancel` after both confirmed: the other side did not save, so a swap already saved here must be undone.
    public var peerBackedOut: Bool { phase == .ended(.failed(.peerFailed)) }

    public var isOver: Bool {
        if case .ended = phase { return true }
        return phase == .settled
    }

    /// Applies the other side's line. Lines that do not fit the current step are ignored.
    public mutating func receive(_ message: TradeMessage) {
        switch (message, phase) {
        case (.accept(let trainer, let previewsFocus, let acceptsVoltTackle, let acceptsJohto), .requesting) where trainer.id == peer.id:
            supportsFocusPreview = previewsFocus == true
            peerAcceptsVoltTackle = acceptsVoltTackle == true
            peerAcceptsJohto = acceptsJohto == true
            phase = .choosing
        case (.unavailable(let reason), .requesting): phase = .ended(.unavailable(reason))
        case (.decline, .requesting): phase = .ended(.declined)
        case (.focus(let dexNumber), .choosing) where supportsFocusPreview && !theyConfirmed:
            if let dexNumber {
                guard let species = KantoSpecies.species(dexNumber: dexNumber) else { return }
                theirFocus = species
            } else {
                theirFocus = nil
            }
        case (.offer(let pokemon, let revision), .choosing):
            theirOffer = pokemon; theirOfferRevision = revision; iConfirmed = false; theyConfirmed = false
        case (.confirmOffers(let theirs, let mine), .choosing) where mine == myOfferRevision && theirs == theirOfferRevision:
            theyConfirmed = true
            theirFocus = nil
            settleIfBothConfirmed()
        case (.committed, .settled): theyCommitted = true
        case (.cancel, .settled) where !theyCommitted: phase = .ended(.failed(.peerFailed))
        case (.cancel, _) where !isOver: phase = .ended(.peerCancelled)
        case (.offerRefused, .choosing): phase = .ended(.failed(.offerRefused))
        default: break
        }
    }

    private mutating func settleIfBothConfirmed() {
        if iConfirmed && theyConfirmed { phase = .settled }
    }
}
