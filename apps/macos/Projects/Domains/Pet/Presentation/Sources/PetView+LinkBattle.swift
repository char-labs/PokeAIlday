import PetDomain
import SwiftUI

/// A nearby battle played on the battle screen (spec 2026-11-28-local-network-battle, screen 5).
extension PetView {
    /// The battle surface, also following the nearby battle's steps and phase.
    var linkBattleObservedSurface: some View {
        battleObservedSurface
            .onChange(of: linkBattle != nil) { _, started in linkBattleStarted(started) }
            .onChange(of: store.linkBattleCenter?.pendingSteps.map(\.id)) { _, _ in syncLinkPlayback() }
            .onChange(of: store.linkBattleCenter?.session?.phase) { _, _ in syncLinkPlayback() }
    }

    /// The nearby battle on the battle screen, from its first turn until its last line is read.
    var linkBattle: LinkBattleCenter? {
        guard let center = store.linkBattleCenter, center.engine != nil else { return nil }
        return center
    }

    /// What the battle screen draws. A nearby battle shows its own side (`viewerGame`: `engine.game` holds the other
    /// trainer's hidden party); otherwise this is `store.game`, so wild and Gym battles read what they always did.
    var battleGame: TrainerGame { linkBattle?.engine?.viewerGame ?? store.game }

    /// The steps the battle screen plays: a nearby battle's from its center, otherwise the store's.
    /// A nearby battle's queue includes the center's steps not synced yet, so they never trail `battleGame`.
    var battleSteps: [LocalBattleStep] {
        guard let center = linkBattle else { return store.localBattleSteps }
        return linkPlayback.queue(pending: center.pendingSteps, phase: center.session?.phase)
    }

    /// The key `enteredOpponents` remembers an opponent by. A nearby opponent keeps its save ID from one battle to the
    /// next while the set lives as long as the panel, so a nearby battle mixes in its own ID: a rematch against the
    /// same trainer plays the intro again. Wild and Gym battles key by the Pokémon's ID, as before.
    func enteredOpponentKey(_ opponent: GamePokemon) -> UUID {
        guard let battle = linkBattle?.session?.id else { return opponent.id }
        let bytes = zip(withUnsafeBytes(of: opponent.id.uuid, Array.init), withUnsafeBytes(of: battle.uuid, Array.init)).map { $0 ^ $1 }
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }

    /// Moves are still being chosen; leaving now forfeits.
    var linkBattleRunning: Bool { linkBattle?.session?.phase == .battling }

    /// This side has chosen and nothing is left to play: the commands wait on the other trainer, but Run stays on
    /// and asks to forfeit (spec screen 5, controls guide "통신").
    var linkBattleWaitsForPeer: Bool {
        guard let session = linkBattle?.session, session.phase == .battling else { return false }
        return LinkBattlePresentation.isWaiting(session) && battleSteps.isEmpty && !frames.live.remote && !frames.live.entrance
    }

    /// Commands wait: this side has chosen, or the battle is over and only its lines are left.
    var linkBattleHoldsCommands: Bool {
        guard let session = linkBattle?.session else { return false }
        return session.phase != .battling || LinkBattlePresentation.isWaiting(session)
    }

    var linkEndingPages: [String] {
        guard let session = linkBattle?.session else { return [] }
        return LinkBattlePresentation.endingPages(session, me: store.game.trainer?.name ?? "",
                                                  firstRecord: linkBattle?.savedFirstRecord == true,
                                                  battlePoints: linkBattle?.savedBattlePoints ?? 0)
    }

    var linkBattleMessage: String? {
        guard let session = linkBattle?.session else { return nil }
        return LinkBattlePresentation.message(session, playback: linkPlayback, me: store.game.trainer?.name ?? "",
                                              firstRecord: linkBattle?.savedFirstRecord == true,
                                              battlePoints: linkBattle?.savedBattlePoints ?? 0)
    }

    /// A step or an ending line waits for Enter or a click.
    var awaitsBattleDialogue: Bool { !battleSteps.isEmpty || !linkEndingPages.isEmpty }

    var canAdvanceBattleDialogueFromInput: Bool {
        canAdvanceBattleDialogueFromInput(displayedStepID: battleSteps.first?.id)
    }

    private func canAdvanceBattleDialogueFromInput(displayedStepID: UUID?) -> Bool {
        guard awaitsBattleDialogue, !localPlayback.isBusy, !presentsStatusModal else { return false }
        guard let step = battleSteps.first else { return displayedStepID == nil }
        return LocalBattleDialoguePresentation.acceptsInput(for: step, displayedStepID: displayedStepID,
                                                             completedStepID: localPlayback.completedStepID)
    }

    func advanceBattleDialogueFromInput(displayedStepID: UUID?) {
        guard canAdvanceBattleDialogueFromInput(displayedStepID: displayedStepID) else { return }
        advanceBattleDialogue()
    }

    func advanceBattleDialogue() {
        guard let center = linkBattle else { store.advanceLocalBattleDialogue(); return }
        // Take the steps `battleSteps` already shows, so Enter skips the line on screen.
        syncLinkPlayback()
        guard linkPlayback.advance(endingPages: linkEndingPages.count) else { return }
        // After the result the battle closes and the battle list returns (spec screen 6).
        center.dismissEnding()
        linkPlayback = LinkBattlePlayback()
        destination = .trade; communicationMode = .battle; showsMainMenu = false
    }

    func sendLinkCommand(_ command: LinkBattlePresentation.Command) {
        guard let center = linkBattle, linkBattleRunning else { return }
        switch LinkBattlePresentation.reply(to: command, in: battleGame) {
        case .send(let action):
            linkPlayback.notice = nil
            battleMenu = "main"; battleCursor = 0; battleSelectedPokemonID = nil
            center.choose(action)
        case .say(let line):
            battleMenu = "main"; battleSelectedPokemonID = nil
            linkPlayback.notice = line
        case .askToForfeit:
            askToForfeitLinkBattle()
        }
    }

    /// Run, the menu and its shortcuts during the battle ask first (spec "흐름"): other menus wait until it is over.
    func askToForfeitLinkBattle() {
        guard linkBattleRunning, battleSteps.isEmpty else { return }
        showsLinkForfeitConfirmation = true
    }

    func forfeitLinkBattle() {
        showsLinkForfeitConfirmation = false
        battleMenu = "main"; battleCursor = 0; battleSelectedPokemonID = nil
        linkBattle?.forfeit()
    }

    /// The center's newest steps, and a stop when the battle ends without a result.
    func syncLinkPlayback() {
        guard let center = store.linkBattleCenter else { return }
        linkPlayback.sync(pending: center.pendingSteps, phase: center.session?.phase)
    }

    /// The forfeit question, kept by the playback so the other trainer's turn closes it before playing.
    var showsLinkForfeitConfirmation: Bool {
        get { linkPlayback.asksToForfeit }
        nonmutating set { linkPlayback.asksToForfeit = newValue }
    }

    /// The battle screen takes over when the battle starts, and gives the battle list back when it is gone.
    func linkBattleStarted(_ started: Bool) {
        linkPlayback = LinkBattlePlayback()
        battleMenu = "main"; battleCursor = 0; battleSelectedPokemonID = nil
        if started {
            syncLinkPlayback()
            selectedRecoveryItem = nil
            destination = .battle; showsMainMenu = false
        } else if destination == .battle {
            destination = .trade; communicationMode = .battle
        }
    }

    /// Where the panel opens while a nearby battle screen is open: the battle, or the battle list.
    var linkBattleDestination: PopoverDestination { linkBattle != nil ? .battle : .trade }
}
