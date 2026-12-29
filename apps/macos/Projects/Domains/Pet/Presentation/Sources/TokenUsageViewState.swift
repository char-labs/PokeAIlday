import AppKit
import PetDomain
import SwiftUI

public struct DeviceSessionSummary: Identifiable {
    public let id: UUID
    public let deviceName: String
    public let lastSeenAt: Date

    public init(id: UUID, deviceName: String, lastSeenAt: Date) {
        self.id = id
        self.deviceName = deviceName
        self.lastSeenAt = lastSeenAt
    }
}

@MainActor
public protocol TokenUsageViewState: AnyObject, Observable {
    var localBattleSteps: [LocalBattleStep] { get }
    /// nil while the app runs offline.
    var online: (any OnlineViewState)? { get }
    /// Nearby trade over the local network; nil where it is not available.
    var tradeCenter: TradeCenter? { get }
    /// Nearby battle over the local network; nil where it is not available.
    var linkBattleCenter: LinkBattleCenter? { get }
    /// The GitHub profile pet; nil in previews and tests.
    var githubPet: (any GitHubPetViewState)? { get }
    func advanceLocalBattleDialogue()
    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int)
    func saveAdventureCard()
    func exportLocalSave()
    func retryLocalSave()
    func importLocalSave()
    /// Backs up and removes the local save, then relaunches the app with its settings cleared.
    func resetLocalAdventure()
    var notificationStatus: String { get }
    var notificationRoute: GameNotificationRoute? { get }
    func consumeNotificationRoute()
    var notificationMessage: String? { get }
    func refreshNotificationPermission(request: Bool) async
    func openNotificationSettings()
    var game: TrainerGame { get }
    var encounterDisplayProgress: Double { get }
    var syncStatus: String? { get }
    var connectionIssue: String? { get }
    var canChooseStarter: Bool { get }
    /// A saved adventure exists on disk but could not be opened: say so instead of offering a first Pokémon.
    var savedAdventureUnreadable: Bool { get }
    var firstPokemonGuide: String? { get }
    func dismissFirstPokemonGuide()
    func dismissConnectionIssue()
    var rosterMaximumPokemonCount: Int { get }
    var isAgentActive: Bool { get }
    var accountMessage: String? { get }
    var serverStoreOffers: [StoreOffer] { get }
    var gameCommandInFlight: Bool { get }
    var recoveryOptions: RecoveryItemOptions? { get }
    var isLoadingRecoveryOptions: Bool { get }
    var recoveryMessage: String? { get }
    var gymEntranceOpponentID: UUID? { get }
    func acknowledgeGymEntrance(_ id: UUID)
    var battleFeedback: String? { get }
    /// A refused command's line (e.g. no running from a trainer) is shown once, then the menu's own line returns.
    func dismissBattleFeedback()
    func refreshLearnedMoves()
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int)
    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool
    func useEvolutionStone(_ item: InventoryItem, pokemonID: UUID, expecting targetID: Int) -> Bool
    func relearnMove(_ moveID: Int, pokemonID: UUID, replacing slot: Int) -> Bool
    func resolveRosterRelease(releasing id: UUID)
    func prepareStarter(_ species: String) async
    /// Takes the Red reward and saves it (local adventures). Nil when nothing could be saved; the reward still waits.
    func claimRedReward(_ species: String) -> RedRewardClaim?
    func chooseStarter(_ species: String)
    func chooseActive(_ id: UUID)
    /// Swaps two party slots (HGSS SWITCH). Local adventures only.
    func swapPokemon(_ first: UUID, _ second: UUID)
    /// PC box edits (local adventures only). Returns the domain rejection, or `.notSaved` when the save failed.
    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection?
    /// Gives or takes a held item, or tosses or moves a bag item, in one local save. Returns the domain rejection, or `.notSaved` when the save failed.
    func changeHeldItem(_ change: (inout TrainerGame) -> HeldItemRejection?) -> HeldItemRejection?
    /// Sets or clears (empty text) a party or PC Pokémon's nickname. Local adventures only.
    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection?
    /// "No" to the nickname question after a catch.
    func dismissNicknameOffer()
    func startBattle() async
    func startGym(_ badge: GymBadge)
    func startTrainerBattle(_ trainer: SpecialTrainer)
    func rematchGym(_ badge: GymBadge)
    /// A Johto Gym, rematch, Elite Four, Lance or Silver battle (local adventures only).
    func startJohtoBattle(_ command: GameCommand)
    func switchGym(to id: UUID)
    func forfeitGym()
    func runAway()
    func useMove(at slot: Int)
    func resolveVictory(capture: Bool)
    func takeEvolutionStoneShopNotice() -> String?
    func purchase(_ item: InventoryItem, quantity: Int)
    func useItem(_ item: InventoryItem, moveSlot: Int?)
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?)
    func loadRecoveryOptions(for item: InventoryItem) async
    func throwBall(_ ball: InventoryItem)
    func usePotion()
    func useEther()
    /// The Lounge nurse; a failed save keeps the party and the gauge as they were.
    func healAtCenter() -> CenterHealOutcome
    /// The Lounge egg keeper (Johto stage 6): true when the egg was saved.
    func receiveEgg() -> Bool
    /// The hatch scene's end: the baby, saved, or nil when nothing changed.
    func hatchEgg() -> GamePokemon?
    /// Battle Frontier exchange: true when the BP and the item were saved together.
    func exchangeBattlePoints(for item: InventoryItem, quantity: Int) -> Bool
    /// The Lounge Mart vending machine: the money and the cans are saved together, or nothing changes.
    func vend(_ item: InventoryItem) -> VendingOutcome
    func acceptPendingEvolution(of pokemonID: UUID)
    func cancelPendingEvolution(of pokemonID: UUID)
    func recordDisplay(_ display: AnalyticsDisplay)
    /// The player turned the Lounge on or off in settings.
    func recordLoungeChoice(enabled: Bool)
    /// The player opened the Lounge from the menu (spec 2026-12-11-lounge-usage-analytics).
    func recordLoungeVisit()
    /// The player talked to a Lounge facility; `facility` is a `LoungeService.analyticsName`.
    func recordLoungeFacility(_ facility: String)
    /// A pet menu item was pressed; `item` is a `PetMenuItem` and `from` a `PetMenuSource` raw value
    /// (spec 2026-12-17-pet-menu-discoverability).
    func recordPetMenu(item: String, from: String)
    /// The battle HUD showed `shownHP` but the hit page started at `startHP` (spec 2026-12-16-battle-hp-display-mismatch-analytics).
    func recordBattleHPDisplayMismatch(shownHP: Int, startHP: Int, maxHP: Int, shownFrom: String)
}

public extension TokenUsageViewState {
    var linkBattleCenter: LinkBattleCenter? { nil }

    func recordLoungeChoice(enabled: Bool) {}

    func recordLoungeVisit() {}

    func recordLoungeFacility(_ facility: String) {}

    func saveAdventureCard() {}

    func recordPetMenu(item: String, from: String) {}

    func recordBattleHPDisplayMismatch(shownHP: Int, startHP: Int, maxHP: Int, shownFrom: String) {}

    var encounterDisplayProgress: Double { game.encounterProgress(observedDesktopSeconds: 0) }

    // Match the domain learning guard and finish battle receipts before opening a decision.
    var canPresentMoveLearning: Bool {
        guard localBattleSteps.isEmpty, linkBattleCenter?.engine == nil, online?.battlePresentation == nil, online?.pvpBattle == nil else { return false }
        if game.battle == nil { return true }
        return online == nil && gymEntranceOpponentID == nil && game.canLearnPendingMovesBetweenTurns
            && game.pokemon.contains { $0.learning?.pending.isEmpty == false }
    }
}

public struct SpriteDisplayMetrics {
    public let size: CGSize
    public let opaquePixels: Int

    public init(size: CGSize, opaquePixels: Int) {
        self.size = size
        self.opaquePixels = opaquePixels
    }
}

public extension TokenUsageViewState {
    var githubPet: (any GitHubPetViewState)? { nil }
}
