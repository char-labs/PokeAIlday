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
    func advanceLocalBattleDialogue()
    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int)
    var isLocalOnly: Bool { get }
    func exportLocalSave()
    func retryLocalSave()
    func importLocalSave()
    var notificationStatus: String { get }
    var notificationRoute: GameNotificationRoute? { get }
    func consumeNotificationRoute()
    var notificationMessage: String? { get }
    var battleInvitations: [BattleInvitation] { get }
    var invitationOwnerID: UUID? { get }
    var invitationBusy: Bool { get }
    var invitationMessage: String? { get }
    var pvpBattle: PvpBattle? { get }
    var pvpBusy: Bool { get }
    var pvpMessage: String? { get }
    func refreshPvpBattle() async
    func submitPvpAction(_ action: PvpAction) async
    func dismissPvpBattle()
    func refreshNotificationPermission(request: Bool) async
    func openNotificationSettings()
    func refreshBattleInvitations(force: Bool) async
    func sendBattleInvitation(to recipient: UUID) async
    func respondBattleInvitation(_ id: UUID, status: BattleInvitation.Status) async
    var game: TrainerGame { get }
    var isSignedIn: Bool { get }
    var hasSyncConflict: Bool { get }
    var syncStatus: String? { get }
    var connectionPhase: GameConnectionPhase { get }
    var connectionIssue: String? { get }
    var canChooseStarter: Bool { get }
    var firstPokemonGuide: String? { get }
    func dismissFirstPokemonGuide()
    func restoreAdventure() async
    func retryConnection() async
    func dismissConnectionIssue()
    var deviceSessions: [DeviceSessionSummary] { get }
    var rosterMaximumPokemonCount: Int { get }
    var isAgentActive: Bool { get }
    var accountOperationInFlight: Bool { get }
    var accountMessage: String? { get }
    func endAccountSession(deletingAccount: Bool) async
    var serverStoreOffers: [StoreOffer] { get }
    var gameCommandInFlight: Bool { get }
    var recoveryOptions: RecoveryItemOptions? { get }
    var isLoadingRecoveryOptions: Bool { get }
    var recoveryMessage: String? { get }
    var gymEntranceOpponentID: UUID? { get }
    func acknowledgeGymEntrance(_ id: UUID)
    var battlePresentation: BattlePresentation? { get }
    var battleFeedback: String? { get }
    var battleControlledElsewhere: Bool { get }
    func takeBattleControl()
    func acknowledgeBattlePresentation(_ id: UUID)
    func refreshLearnedMoves()
    func chooseLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int)
    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool
    func signInAndSync() async
    func refreshDeviceSessions() async
    func revokeDeviceSession(_ id: UUID) async
    func resolveSyncConflict(useServer: Bool)
    func resolveRosterRelease(releasing id: UUID)
    func prepareStarter(_ species: String) async
    func chooseStarter(_ species: String)
    func chooseActive(_ id: UUID)
    /// Swaps two party slots (HGSS SWITCH). Local adventures only.
    func swapPokemon(_ first: UUID, _ second: UUID)
    /// PC box edits (local adventures only). Returns the domain rejection, or `.notSaved` when the save failed.
    func changeStorage(_ change: (inout TrainerGame) -> StorageRejection?) -> StorageRejection?
    /// Sets or clears (empty text) a party or PC Pokémon's nickname. Local adventures only.
    func renamePokemon(_ id: UUID, to nickname: String) -> StorageRejection?
    /// "No" to the nickname question after a catch.
    func dismissNicknameOffer()
    func startBattle()
    func startGym(_ badge: GymBadge)
    func switchGym(to id: UUID)
    func forfeitGym()
    func runAway()
    func useMove(at slot: Int)
    func resolveVictory(capture: Bool)
    func purchase(_ item: InventoryItem, quantity: Int)
    func useItem(_ item: InventoryItem, moveSlot: Int?)
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?)
    func loadRecoveryOptions(for item: InventoryItem) async
    func throwBall(_ ball: InventoryItem)
    func usePotion()
    func useEther()
    func freeRest()
    func acceptPendingEvolution(of pokemonID: UUID)
    func cancelPendingEvolution(of pokemonID: UUID)
    func recordDisplay(_ display: AnalyticsDisplay)
}

public extension TokenUsageViewState {
    // Match the domain learning guard and finish battle receipts before opening a decision.
    var canPresentMoveLearning: Bool {
        guard localBattleSteps.isEmpty, battlePresentation == nil, pvpBattle == nil else { return false }
        if game.battle == nil { return true }
        return isLocalOnly && gymEntranceOpponentID == nil && game.canLearnPendingMovesBetweenTurns
            && game.pokemon.contains { $0.learning?.pending.isEmpty == false }
    }

    func prepareStarter(_ species: String) async { chooseStarter(species) }
    func recordDisplay(_ display: AnalyticsDisplay) {}
    var localBattleSteps: [LocalBattleStep] { [] }
    func advanceLocalBattleDialogue() {}
    func chooseBattleLearnedMove(pokemonID: UUID, moveID: Int, replacing slot: Int) {}
    func teachMachine(_ item: InventoryItem, pokemonID: UUID, replacing slot: Int) -> Bool { false }
    var isLocalOnly: Bool { false }
    func exportLocalSave() {}
    func retryLocalSave() {}
    func importLocalSave() {}
    var connectionPhase: GameConnectionPhase { hasSyncConflict ? .conflict : (isSignedIn ? .connected : .local) }
    var connectionIssue: String? { nil }
    var canChooseStarter: Bool { game.pokemon.isEmpty && !accountOperationInFlight && !hasSyncConflict }
    var firstPokemonGuide: String? { nil }
    func dismissFirstPokemonGuide() {}
    func restoreAdventure() async { await signInAndSync() }
    func retryConnection() async {}
    func dismissConnectionIssue() {}
    var gymEntranceOpponentID: UUID? { nil }
    func acknowledgeGymEntrance(_ id: UUID) {}
    func startGym(_ badge: GymBadge) {}
    func switchGym(to id: UUID) {}
    func forfeitGym() {}
    var notificationStatus: String { L10n.t("알림 설정을 확인해 주세요.") }
    var notificationRoute: GameNotificationRoute? { nil }
    func consumeNotificationRoute() {}
    var notificationMessage: String? { nil }
    var battleInvitations: [BattleInvitation] { [] }
    var invitationOwnerID: UUID? { nil }
    var invitationBusy: Bool { false }
    var invitationMessage: String? { nil }
    var pvpBattle: PvpBattle? { nil }
    var pvpBusy: Bool { false }
    var pvpMessage: String? { nil }
    func refreshPvpBattle() async {}
    func submitPvpAction(_ action: PvpAction) async {}
    func dismissPvpBattle() {}
    func refreshNotificationPermission(request: Bool) async {}
    func openNotificationSettings() {}
    func refreshBattleInvitations(force: Bool) async {}
    func sendBattleInvitation(to recipient: UUID) async {}
    func respondBattleInvitation(_ id: UUID, status: BattleInvitation.Status) async {}
}

public struct SpriteDisplayMetrics {
    public let size: CGSize
    public let opaquePixels: Int

    public init(size: CGSize, opaquePixels: Int) {
        self.size = size
        self.opaquePixels = opaquePixels
    }
}
