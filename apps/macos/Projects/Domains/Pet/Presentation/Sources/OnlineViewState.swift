import Foundation
import Observation
import PetDomain

/// Account, sync, server battle and PvP state. Only an online adventure has one; the app runs offline today.
@MainActor
public protocol OnlineViewState: AnyObject, Observable {
    var isSignedIn: Bool { get }
    var hasSyncConflict: Bool { get }
    var connectionPhase: GameConnectionPhase { get }
    var deviceSessions: [DeviceSessionSummary] { get }
    var accountOperationInFlight: Bool { get }
    var battlePresentation: BattlePresentation? { get }
    var battleControlledElsewhere: Bool { get }
    var battleInvitations: [BattleInvitation] { get }
    var invitationOwnerID: UUID? { get }
    var invitationBusy: Bool { get }
    var invitationMessage: String? { get }
    var pvpBattle: PvpBattle? { get }
    var pvpBusy: Bool { get }
    var pvpMessage: String? { get }
    func signInAndSync() async
    func restoreAdventure() async
    func retryConnection() async
    func endAccountSession(deletingAccount: Bool) async
    func refreshDeviceSessions() async
    func revokeDeviceSession(_ id: UUID) async
    func resolveSyncConflict(useServer: Bool)
    func takeBattleControl()
    func acknowledgeBattlePresentation(_ id: UUID)
    func refreshPvpBattle() async
    func submitPvpAction(_ action: PvpAction) async
    func dismissPvpBattle()
    func refreshBattleInvitations(force: Bool) async
    func sendBattleInvitation(to recipient: UUID) async
    func respondBattleInvitation(_ id: UUID, status: BattleInvitation.Status) async
}
