import AppKit
import PetDomain
import SwiftUI

extension PetView {
    var battleObservedSurface: some View {
        battleLifecycleSurface
        .onChange(of: battleSteps.isEmpty) { _, empty in
            if !empty { battleMenu = "main"; battleCursor = 0; entranceFrame = nil; gymLeaderFrame = nil; gymCutIn = nil }
        }
        .onChange(of: canContinueLockedBattleAction, initial: true) { _, ready in
            if ready { continueLockedBattleAction() }
        }
        .onChange(of: dueEvolutionID, initial: true) { _, id in
            if let id { startEvolution(id) }
        }
        // Each battle starts the move cursor on the first move.
        .onChange(of: battleGame.battle == nil) { lastBattleMove = 0 }
        .onChange(of: hasBattleActivity) { _, active in
            if active { holdsBattleCanvas = true }
            else if returnsToMenuAfterRun { returnsToMenuAfterRun = false; openMainMenu() }
        }
        .onChange(of: localBattleReadyToReturnToMenu) { _, ready in
            if ready, destination == .battle, !showsMainMenu { openMainMenu() }
        }
        .onChange(of: store.gameCommandInFlight) { _, _ in resolveRunResult() }
        .onChange(of: store.game.earnedGymBadges.count) { previous, count in
            if count > previous { awardedBadge = store.game.earnedGymBadges.last.map { .kanto($0.badge) } }
        }
        .onChange(of: store.game.earnedJohtoBadges.count) { previous, count in
            if count > previous { awardedBadge = store.game.earnedJohtoBadges.last.map { .johto($0.badge) } }
        }
        .onChange(of: store.game.battle?.gym?.battlefieldPalette, initial: true) { _, palette in
            if let palette { lastBattlefieldPalette = palette }
        }
        .onChange(of: destination) { _, current in
            if current != .battle { holdsBattleCanvas = false; awardedBadge = nil }
            if current != .bag { bagReturnsToEncounter = false }
            closePartyFlow()
            if current == .party, let id = waitingPartyMenuID { waitingPartyMenuID = nil; selectPartySlot(id) }
        }
        .onChange(of: showsMainMenu) { _, shown in
            if shown { holdsBattleCanvas = false; awardedBadge = nil; bagReturnsToEncounter = false; closePartyFlow() }
        }
        .task(id: "\(battleSteps.first?.id.uuidString ?? "none")-\(evolutionHoldsBattleDialogue)") { await playLocalDamage() }
        .task(id: battlePlaybackKey) { await playBattlePresentation() }
        .task(id: battleEntranceKey) { await playBattleEntrance() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in battleSurfaceAvailable = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in battleSurfaceAvailable = true }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in battleSurfaceAvailable = false }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in battleSurfaceAvailable = true }
    }

    /// Split from `battleObservedSurface`: one long modifier chain made the CI compiler give up type-checking.
    private var battleLifecycleSurface: some View {
        petSurface
        .onAppear {
            if previewsMachineTypes && store.online == nil {
                bagCategory = .technicalMachines
                destination = .bag
                showsMainMenu = false
                showsStatus = true
                return
            }
            if store.game.active == nil { showsStatus = true }
            if store.game.pokemon.isEmpty { openStarterSelection() }
            if !battleSteps.isEmpty {
                showsStatus = true; showsMainMenu = false; destination = .battle
            }
        }
        .onChange(of: store.game.pokemon) { old, current in
            for pokemon in current where pokemon.id != store.game.activeID {
                if let previous = old.first(where: { $0.id == pokemon.id }), previous.moves != pokemon.moves {
                    showLearnedMoveNotice(previous: previous.moves, current: pokemon.moves, pokemonName: PokemonDisplayName.name(of: pokemon))
                }
            }
        }
        .onChange(of: showsStatus) { _, shown in
            guard shown else { return }
            store.recordDisplay(.panel(.status, byUser: statusOpenedByUser))
            statusOpenedByUser = false
        }
        .task(id: analyticsDisplays) {
            for display in analyticsDisplays { store.recordDisplay(display) }
        }
        .task(id: battleStallKey) {
            // Restarts whenever the phase changes; waiting for the user never sets a key.
            guard battleStallKey != nil else { return }
            let phase = battleStallPhase
            do { try await Task.sleep(for: PetViewTiming.battleStallTimeout) } catch { return }
            store.recordDisplay(.battleStalled(phase, panel: PixelGamePanelVisibility.current))
        }
        .onChange(of: store.connectionIssue) { _, issue in
            if issue != nil { showsConnectionPanel = true; showsStatus = true }
        }
        .onChange(of: (store.online?.connectionPhase ?? .local)) { previous, phase in
            if showsStatus, phase.needsAttention, previous != phase { showsConnectionPanel = true }
        }
    }

    /// The opening lines are read but the trainer's entrance has not drawn its first frame yet.
    var awaitsTrainerEntrance: Bool {
        guard let opponent = battleGame.battle?.wild, store.gymEntranceOpponentID == opponent.id else { return false }
        return entranceFrame == nil && battleSteps.first?.startsBattle != false && !enteredOpponents.contains(enteredOpponentKey(opponent))
    }

    /// Until then the field stays empty: both Pokémon and their HP bars showed for one frame (user report 2026-12-22).
    private func beforeEntrance(_ frame: BattleAnimationFrame, hidden: Bool) -> BattleAnimationFrame {
        var frame = withRisingHP(frame)
        guard hidden else { return frame }
        frame.opponentOpacity = 0; frame.opponentHUDX = -256
        frame.playerOpacity = 0; frame.playerHUDX = 256
        return frame
    }

    /// While a battle party card's HP rises for the Pokémon on the field, its battle bar rises with it; HGSS scrolls
    /// that bar only after the next input (2026-12-20 user decision, spec 2026-12-04-battle-party-hp-restore).
    func withRisingHP(_ frame: BattleAnimationFrame) -> BattleAnimationFrame {
        guard selectedRecoveryItem != nil, let rising = battleRisingHP, frame.player.id == rising.id else { return frame }
        var frame = frame
        frame.player.hp = rising.hp
        if frame.playerHUDPokemon?.id == rising.id { frame.playerHUDPokemon?.hp = rising.hp }
        return frame
    }

    @ViewBuilder var battleContent: some View {
        if let battle = store.online?.pvpBattle, let owner = store.online?.invitationOwnerID {
            PvpBattlePanel(battle: battle, owner: owner, inventory: battle.inventory,
                busy: (store.online?.pvpBusy == true), feedback: store.online?.pvpMessage, sprite: sprite,
                onAction: { action in Task { await store.online?.submitPvpAction(action) } },
                onRefresh: { Task { await store.online?.refreshPvpBattle() } },
                onClose: { store.online?.dismissPvpBattle() })
        } else if let step = battleSteps.first, let stage = step.defeatStage, stage.isRecoveryScreen {
            Button {
                advanceBattleDialogueFromInput(displayedStepID: step.id)
            } label: {
                BattleFrameReader(feed: frames) {
                    HGSSDefeatScene(message: step.message,
                        blackOpacity: (currentLocalPlaybackFrame ?? localDialogueFrame)?.defeatBlack ?? 0)
                }
            }
            .buttonStyle(.plain)
            .disabled(!canAdvanceBattleDialogueFromInput)
            .accessibilityLabel(L10n.t("{message} 다음", ["message": "\(step.message)"]))
        }
        // The battle scene is two DS screens: only on the battle canvas, never squeezed into a menu-sized panel.
        else if usesBattleCanvas, let pet = battleSteps.first?.player ?? battleFrame?.player ?? entranceFrame?.player ?? store.online?.battlePresentation?.player ?? battleGame.active,
                let opponent = battleSteps.first?.opponent ?? battleFrame?.opponent ?? entranceFrame?.opponent ?? store.online?.battlePresentation?.opponent ?? battleGame.battle?.wild ?? battleGame.pendingEncounter?.pokemon {
            let displayedStepID = battleSteps.first?.id
            VStack(spacing: 0) {
                BattleFrameReader(feed: frames) {
                    let sceneFrame = beforeEntrance(entranceFrame ?? currentLocalPlaybackFrame ?? localDialogueFrame ?? battleFrame ?? canonicalBattleFrame(player: pet, opponent: opponent), hidden: awaitsTrainerEntrance)
                    let _ = frames.shownHP.note(sceneFrame, step: entranceFrame == nil ? displayedStepID : nil,
                        source: entranceFrame != nil ? .entrance : displayedStepID == nil ? .idle : .page)
                    HGSSBattleScene(frame: sceneFrame,
                        sprite: sprite, message: battleMessage, mode: isGymBattle ? .trainer : .wild, partyCount: displayedBattlePartyCount,
                        battlefieldResource: HGSSBattleBackdrop.resource(trainerID: battleSteps.first?.gymID ?? battleGame.battle?.gym?.gymId,
                            palette: battleGame.battle?.gym?.battlefieldPalette ?? lastBattlefieldPalette), leaderFrame: gymLeaderFrame, cutIn: gymCutIn)
                }
                    .overlay(alignment: .bottomTrailing) {
                        if awaitsBattleDialogue {
                            Button { advanceBattleDialogueFromInput(displayedStepID: displayedStepID) } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    Color.clear
                                    if canAdvanceBattleDialogueFromInput, battleSteps.first?.defeatStage == nil {
                                        Text("▼").font(HGSS.text(.secondary)).padding(.trailing, 24).padding(.bottom, 12)
                                    }
                                }
                                .frame(width: 512, height: 96)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!canAdvanceBattleDialogueFromInput)
                            .accessibilityLabel(L10n.t("다음 배틀 대화"))
                            .help(L10n.t("클릭 또는 Enter로 다음 대화"))
                        }
                    }
                .overlay(alignment: .topTrailing) {
                    if let step = battleSteps.first, let summary = step.levelUp {
                        // HGSS adds an icon nameplate only when the Pokémon that leveled up is not on the field.
                        let benched = LocalBattleExperiencePresentation.isBenched(step) ? step.experienceRecipient : nil
                        HGSSLevelUpStats(summary: summary, nameplate: benched.map { pokemon in
                            .init(name: PokemonDisplayName.name(of: pokemon), level: step.experienceDisplayLevel ?? pokemon.progression.profile.level,
                                  icon: menuIcon(pokemon.appearanceName))
                        }).padding(.top, HGSSLevelUpStats.origin.y)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .top) {
                    if let step = battleSteps.first, let move = step.learningMove,
                       let recipientID = step.experienceRecipient?.id,
                       let recipient = store.game.pokemon.first(where: { $0.id == recipientID }) {
                        // Transform/Mimic battle moves are not the permanent moves being learned.
                        let permanent = permanentLearningPokemon(recipient)
                        MoveLearningPanel(pokemon: permanent, move: move,
                            onLearn: { id, slot in store.chooseBattleLearnedMove(pokemonID: recipientID, moveID: id, replacing: slot) },
                            onLater: {}, busy: store.gameCommandInFlight, inBattle: true, levelOverride: step.experienceDisplayLevel)
                            .id("\(recipientID)-\(move.moveId ?? 0)")
                            .onAppear { recordLearningShown(pokemonID: recipientID, move: move, surface: .battle) }
                    }
                }
                .zIndex(battleSteps.first?.learningMove == nil ? 0 : 1)
                if showsLinkForfeitConfirmation {
                    HGSSLinkForfeitConfirmation(backdrop: battleControls(pet), onYes: forfeitLinkBattle,
                                                onNo: { showsLinkForfeitConfirmation = false })
                } else if let item = selectedRecoveryItem {
                    recoverySelection(item).frame(width: 512, height: 384)
                } else if (isGymBattle || store.online == nil) && (battleMenu == "party" || battleGame.battle?.awaitsPlayerSwitch == true), !isBattlePlaying, !(store.online?.battleControlledElsewhere == true) {
                    gymPartyPicker
                } else if battleMenu == "bag", !isBattlePlaying, battleGame.battle != nil, !(store.online?.battleControlledElsewhere == true) {
                    battleInventory
                } else {
                    battleControls(pet)
                        .overlay(BattleFrameReader(feed: frames) { Color.white.opacity((currentLocalPlaybackFrame ?? localDialogueFrame)?.defeatDialogueWhite ?? 0) }.allowsHitTesting(false))
                        .overlay {
                            // While dialogue is pending every command is disabled, so a click anywhere below advances it too.
                            if awaitsBattleDialogue {
                                Button { advanceBattleDialogueFromInput(displayedStepID: displayedStepID) } label: { Color.clear.contentShape(Rectangle()) }
                                    .buttonStyle(.plain)
                                    .disabled(!canAdvanceBattleDialogueFromInput)
                                    .accessibilityLabel(L10n.t("다음 배틀 대화"))
                            }
                        }
                }
            }
            .frame(width: 512, height: 768)
            .background(HGSS.paper)
            .overlay {
                if entrancePlaybackID != nil {
                    Button(action: confirmEntranceAnnouncement) { Color.clear.contentShape(Rectangle()) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.t("다음 배틀 대화"))
                        .accessibilityHidden(entranceConfirmation != .available)
                }
            }
            .overlay(BattleFrameReader(feed: frames) { Color.black.opacity((currentLocalPlaybackFrame ?? localDialogueFrame)?.battleExitOpacity ?? 0) }.allowsHitTesting(false))
        } else if usesBattleCanvas, let caught = nicknameOfferPokemon {
            nicknameQuestion(caught)
        } else if usesBattleCanvas, let badge = awardedBadge {
            HGSSBadgeAwardScreen(badge: badge, earnedCount: badge.isJohto ? store.game.johtoBadgeTier : store.game.gymBadgeTier, partyCount: store.game.pokemon.count,
                onGyms: { awardedBadge = nil; destination = .badges },
                onMenu: { awardedBadge = nil; menuCursor = PopoverDestination.menuOrder.firstIndex(of: destination) ?? 0; showsMainMenu = true })
            .background(HGSS.paper)
        } else {
            encounterField
                .onAppear { waitingPartyCursor = nil }
        }
    }

    private var encounterField: some View {
        let members = waitingPartyMembers
        return HGSSEncounterField(lead: store.game.active, encounterProgress: store.encounterDisplayProgress, isWorking: store.isAgentActive,
            question: askedEncounter.map { offer in HGSSEncounterQuestion(wild: offer.pokemon, cursor: encounterAnswerCursor,
                canBattle: (store.game.active?.hp ?? 0) > 0, trainerName: offer.trainer?.trainerClass?.name,
                onBattle: { acceptEncounter(offer.pokemon.id) }, onLater: { guard encounterTransitionFrame == nil else { return }; encounterAnswerCursor = 0; openMainMenu() }) },
            party: HGSSEncounterParty(members: members, maximum: store.rosterMaximumPokemonCount, activeID: store.game.activeID,
                cursor: waitingPartySlot, icon: menuIcon,
                onSelect: openWaitingPartyMenu, onBack: openMainMenu),
            isTrainerNext: store.game.isLocalTrainerNext, transition: encounterTransitionFrame)
    }

    /// 싸운다 on a wild encounter: the battle starts against the Pokémon already on screen.
    func startOfferedBattle() {
        guard let id = localEncounterOffer?.pokemon.id, (battleGame.active?.hp ?? 0) > 0, !store.gameCommandInFlight else { return }
        battleMenu = "main"
        battleCursor = 0
        Task { @MainActor in
            guard localEncounterOffer?.pokemon.id == id else { return }
            await store.startBattle()
        }
    }

    /// 가방 on a wild encounter: no battle yet, so the field bag, which closes back to the encounter.
    func openEncounterBag() {
        bagRecoveryOnly = false; bagCategory = .medicine
        destination = .bag
        bagReturnsToEncounter = true
    }

    var waitingPartyMembers: [GamePokemon] { Array(store.game.pokemon.prefix(store.rosterMaximumPokemonCount)) }

    /// The encounter field: its party screen takes the keys.
    var showsWaitingParty: Bool { usesEncounterField }

    /// The cursor slot; the party count is Back.
    private var waitingPartySlot: Int {
        let members = waitingPartyMembers
        return min(waitingPartyCursor ?? members.firstIndex { $0.id == store.game.activeID } ?? 0, members.count)
    }

    /// A slot on the encounter field opens the party screen with that Pokémon's original context menu.
    func openWaitingPartyMenu(_ id: UUID) {
        // The destination change closes any party flow, so the menu opens after it (`onChange(of: destination)`).
        waitingPartyMenuID = id
        navigate(to: .party)
    }

    /// 배틀하기 on the question: HGSS's wild-battle transition covers the field (spec 2026-12-02-wild-waiting-field-and-party),
    /// then the battle starts at once, as HGSS does after a wild Pokémon appears: the entrance and its ability lines
    /// play first, then the commands wait (user report 2026-12-03: 싸운다 started it, so the commands came twice).
    func acceptEncounter(_ id: UUID) {
        guard (store.game.active?.hp ?? 0) > 0, !store.gameCommandInFlight, encounterTransitionFrame == nil else { return }
        encounterAnswerCursor = 0
        // Reduce Motion skips the flashing transition.
        let night = HGSSWildEncounterTransition.isNight(hour: Calendar.current.component(.hour, from: Date()))
        // Trainers have their own Poké Ball transition (spec 2026-12-04-local-trainer-battles).
        let isTrainer = localEncounterOffer?.trainer != nil
        let last = isTrainer ? HGSSTrainerEncounterTransition.totalFrames : HGSSWildEncounterTransition.totalFrames
        let transition: ((Int) -> HGSSWildEncounterTransition.Frame)? = reduceMotion ? nil
            : isTrainer ? HGSSTrainerEncounterTransition(night: night).frame(at:) : HGSSWildEncounterTransition(night: night).frame(at:)
        // Set at once so a second 배틀하기 before the first frame is ignored.
        encounterTransitionFrame = transition?(0)
        Task { @MainActor in
            if let transition {
                let clock = ContinuousClock(), start = clock.now
                for tick in 0...last {
                    if FramePacing.passed(tick, last: last, clock: clock, start: start,
                                          nanoseconds: HGSSWildEncounterTransition.frameNanoseconds) { continue }
                    encounterTransitionFrame = transition(tick)
                    try? await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * HGSSWildEncounterTransition.frameNanoseconds)))
                }
            }
            defer { encounterTransitionFrame = nil }
            guard localEncounterOffer?.pokemon.id == id else { return }
            acceptedEncounterID = id
            battleMenu = "main"
            battleCursor = 0
            await store.startBattle()
        }
    }

    /// The party screen's order in the tray's three columns; ↓ from the last row reaches Back. While a wild Pokémon is
    /// asked about, ← → choose 배틀하기 or 나중에 and Esc is 나중에.
    func handleWaitingPartyKey(_ key: GameKey) -> Bool {
        if let offer = askedEncounter {
            // Keys wait while the transition covers the field.
            if encounterTransitionFrame != nil { return true }
            switch key {
            case .left, .right, .up, .down: encounterAnswerCursor = 1 - encounterAnswerCursor
            case .confirm:
                if encounterAnswerCursor == 0 { acceptEncounter(offer.pokemon.id) } else { encounterAnswerCursor = 0; openMainMenu() }
            case .cancel, .back: encounterAnswerCursor = 0; openMainMenu()
            default: return false
            }
            return true
        }
        let members = waitingPartyMembers
        switch key {
        case .confirm:
            if waitingPartySlot == members.count { openMainMenu() } else { openWaitingPartyMenu(members[waitingPartySlot].id) }
        case .left, .right, .up, .down, .number:
            waitingPartyCursor = GamePartyNavigation.move(key, index: waitingPartySlot, count: members.count,
                                                          columns: WildWaitPartyTray.columns)
        default: return false
        }
        return true
    }

    private var battleMessage: String {
        if let gymLeaderFrame, !gymLeaderFrame.message.isEmpty { return gymLeaderFrame.message }
        if let entranceFrame { return entranceFrame.message }
        if awaitsTrainerEntrance { return "" }
        if let step = battleSteps.first {
            if step.trainerAppearance?.slidesIn == true { return (currentLocalPlaybackFrame ?? localDialogueFrame)?.message ?? "" }
            // Confusion and residual pages show their message only at the original point in the subscript.
            if step.confusion != nil || step.residual != nil || step.weather?.healsHP == true || step.weather?.phase == .overworldStart, let frame = localPlayback.frame { return frame.message }
            // Before their first frame, the pages that animate first stay blank instead of flashing the line.
            if step.confusion?.phase == .inflicted || step.weather?.phase == .overworldStart || step.weather?.healsHP == true
                || step.residual.map({ $0.order != .messageFirst }) == true, localPlayback.completedStepID != step.id { return "" }
            if LocalBattleDialoguePresentation.holdsStatStageMessage(step), localPlayback.completedStepID != step.id { return "" }
            return step.message
        }
        if let frame = battleFrame ?? entranceFrame, !frame.message.isEmpty { return frame.message }
        if showsLinkForfeitConfirmation { return LinkBattlePresentation.forfeitQuestion }
        if let line = linkBattleMessage { return line }
        if store.gameCommandInFlight { return L10n.t("잠시 기다려 주세요.") }
        if let feedback = store.battleFeedback { return MoveDisplayName.localizeKnownNames(in: feedback) }
        if (store.online?.battleControlledElsewhere == true) { return L10n.t("다른 기기에서 배틀 중입니다.") }
        if store.online == nil, battleGame.battle != nil || localEncounterOffer != nil, let pet = battleGame.active {
            return LocalBattleIdlePresentation.message(for: pet)
        }
        if battleGame.battle != nil { return MoveDisplayName.localizeKnownNames(in: battleGame.battle?.log ?? L10n.t("다음 행동을 선택해 주세요.")) }
        return L10n.t("야생 포켓몬이 나타났다!")
    }

    private var battleControlsMessage: String? {
        // The commands wait behind the YES/NO window, which takes the keys.
        if showsLinkForfeitConfirmation { return L10n.t("방향키 · Enter 선택") }
        if entrancePlaybackID != nil {
            return entranceConfirmation == .available ? L10n.t("화면 클릭 · Enter 다음") : L10n.t("잠시 기다려 주세요")
        }
        if canAdvanceBattleDialogueFromInput { return L10n.t("화면 클릭 · Enter 다음") }
        return localPlayback.isBusy || isBattlePlaying ? L10n.t("잠시 기다려 주세요") : nil
    }

    private func battleControls(_ pet: GamePokemon) -> some View {
        let waiting = isBattlePlaying || store.gameCommandInFlight || showsLinkForfeitConfirmation
        let waitsForPeer = linkBattleWaitsForPeer && !showsLinkForfeitConfirmation
        let mode: HGSSBattleCommandScreen.Mode = waitsForPeer ? .linkWaiting : waiting ? .waiting :
            (store.online?.battleControlledElsewhere == true) ? .takeover :
            battleGame.pendingEncounter != nil && localEncounterOffer == nil ? .pendingEncounter : battleMenu == "moves" ? .moves : .main
        return HGSSBattleCommandScreen(
            mode: mode, moves: battleAvailableMoves(pet),
            struggleAvailable: (store.online == nil || isGymBattle) ? GymMoveEligibility.canUseStruggle(battleAvailableMoves(pet)) : nil, trainerBattle: isGymBattle, selectedIndex: waitsForPeer ? 2 : selectedBattleSlot(pet),
            partyCount: displayedBattlePartyCount,
            opponentPartyCount: linkBattle != nil ? LinkBattlePresentation.opponentCount(battleGame) : battleGame.battle?.gym?.remainingCount,
            canAct: !waiting || waitsForPeer, canFight: pet.hp > 0 && battleGame.battle?.awaitsPlayerSwitch != true,
            canRun: store.online == nil || isGymBattle || store.game.activitySyncVersion == 1 || battleGame.pendingEncounter != nil,
            canSwitch: linkBattle == nil || LinkBattlePresentation.canSwitch(battleGame),
            runDisabledReason: L10n.t("지금은 도망칠 수 없습니다."),
            // A nearby battle keeps the original RUN, which asks to forfeit.
            runTitle: isGymBattle && linkBattle == nil && !isGaugeTrainerBattle ? L10n.t("포기") : L10n.t("도망"),
            partyHelp: (isGymBattle || store.online == nil) ? L10n.t("포켓몬을 교대합니다. 자발 교대는 상대 턴을 소비합니다.") : L10n.t("포켓몬 정보를 확인합니다."),
            unavailableMoveReason: store.online == nil ? L10n.t("지금은 이 기술을 사용할 수 없습니다.") : isGymBattle ? L10n.t("이 기술은 현재 관장전에서 사용할 수 없습니다.") : nil,
            message: battleControlsMessage,
            onFight: { if localEncounterOffer != nil { startOfferedBattle() } else { selectBattleFight(pet) } },
            onBag: { if linkBattle != nil { sendLinkCommand(.bag) } else if localEncounterOffer != nil { openEncounterBag() } else { battleMenu = "bag" } },
            onRun: exitBattle,
            onParty: { if isGymBattle || store.online == nil { battleMenu = "party"; battleCursor = 0; battleSelectedPokemonID = nil } else { destination = .party } },
            onStart: { battleMenu = "main"; Task { await store.startBattle() } }, onTakeControl: { store.online?.takeBattleControl() },
            onMove: { useBattleMove(pet, at: $0) },
            onCancel: {
                if battleMenu == "moves" { battleMenu = "main"; battleCursor = 0 }
                else if linkBattle != nil { askToForfeitLinkBattle() }
                else { showsMainMenu = true }
            })
    }

    var isGymBattle: Bool { battleSteps.first?.gymID != nil || battleGame.battle?.gym != nil || store.online?.battlePresentation?.gymId != nil }
    /// A trainer from the encounter gauge: 도망 stays and answers that there is no running (spec 2026-12-04-local-trainer-battles).
    var isGaugeTrainerBattle: Bool { LocalTrainerClass.with(gymID: battleGame.battle?.gym?.gymId ?? battleSteps.first?.gymID ?? "") != nil }

    /// HGSS lets every Pokémon be chosen; the select-Pokémon screen refuses fainted or active ones on Shift.
    @ViewBuilder private var gymPartyPicker: some View {
        let members = battleGame.pokemon
        let forced = battleGame.battle?.awaitsPlayerSwitch == true
        if let chosen = members.first(where: { $0.id == battleSelectedPokemonID }) {
            // The server judges online switches; a local or nearby battle refuses a held-in switch here, as the original does.
            HGSSBattleSelectPokemonPanel(pokemon: chosen, activeID: battleGame.activeID,
                trappedActive: store.online == nil && localEncounterOffer == nil && battleGame.playerSwitchTrapped ? battleGame.active : nil,
                icon: menuIconView(chosen.appearanceName),
                summarySprite: HGSSBattleSpriteStore.image(name: chosen.name, back: false, shiny: chosen.isShiny),
                party: members, menuIcon: menuIcon,
                onSelectPokemon: { id in battleCursor = members.firstIndex { $0.id == id } ?? 0; battleSelectedPokemonID = id },
                onShift: {
                    battleSelectedPokemonID = nil
                    // Before the battle starts, the chosen Pokémon simply leads.
                    if localEncounterOffer != nil { store.chooseActive(chosen.id); closeBattleParty() }
                    else { switchBattlePokemon(to: chosen.id) }
                },
                onHeal: {
                    if linkBattle != nil { sendLinkCommand(.bag) }
                    else if localEncounterOffer != nil { openEncounterBag() }
                    else if !forced { battleSelectedPokemonID = nil; battleMenu = "bag" }
                },
                onBack: { battleSelectedPokemonID = nil })
        } else {
            HGSSGymPartyPicker(pokemon: members, activeID: battleGame.activeID,
                selectedIndex: battleCursor, forced: forced,
                busy: store.gameCommandInFlight, menuIcon: menuIcon, isGym: isGymBattle && linkBattle == nil && !isGaugeTrainerBattle,
                beforeBattle: localEncounterOffer != nil,
                onSwitch: { id in battleCursor = members.firstIndex { $0.id == id } ?? 0; battleSelectedPokemonID = id },
                onCancel: closeBattleParty,
                onExit: exitBattle)
        }
    }

    func closeBattleParty() { battleMenu = "main"; battleCursor = 0 }

    /// Gym battles ask before forfeiting; wild battles try to run, as does a wild Pokémon not yet fought (it leaves).
    func exitBattle() {
        if linkBattle != nil { sendLinkCommand(.run) }
        else if isGymBattle && !isGaugeTrainerBattle { confirmationCursor = 0; gameConfirmation = .forfeit } else { runFromWildBattle() }
    }

    private var battleInventory: some View {
        let categories = InventoryCategory.battleBagPockets
        let serverBlocksBalls = store.online != nil && isGymBattle
        let category = categories.contains(bagCategory) ? bagCategory : .medicine
        return HGSSItemBrowser(categories: categories, category: Binding(get: { category }, set: { bagCategory = $0 }),
            entries: store.game.inventory.bagItems(in: category).filter { $0.category != .vitamins }.map { item in
                .init(item: item, detail: "×\(store.game.inventory.quantity(of: item))",
                    explanation: serverBlocksBalls && item.category == .balls ? L10n.t("관장 포켓몬은 포획할 수 없습니다.") : item.effectDescription,
                    actionTitle: L10n.t("사용한다"), canAct: item != .ppUp && !(item.category == .balls && (serverBlocksBalls || store.game.battle?.awaitsPlayerSwitch == true)))
            }, money: nil, notice: nil, emptyMessage: "", emptyAction: nil,
            onCancel: { battleMenu = "main" }) { item in
                battleMenu = "main"
                if item.category == .balls { store.throwBall(item) }
                else { selectedRecoveryItem = item }
            }
    }

    func useRecovery(_ item: InventoryItem, pokemonID: UUID, moveSlot: Int?) {
        if store.game.battle != nil { selectedRecoveryItem = nil; destination = .battle; battleMenu = "main" }
        store.useItem(item, on: pokemonID, moveSlot: moveSlot)
    }
}
