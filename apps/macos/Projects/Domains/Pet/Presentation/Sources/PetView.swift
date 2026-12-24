import AppKit
import PetDomain
import SwiftUI

enum PopoverDestination: String, CaseIterable, Identifiable {
    case party, battle, bag, lounge, badges, account, storage, trainerCard, trade, store, exchange, pet

    /// The Lounge is on unless turned off in settings (spec 2026-12-03-lounge-setting). Off, the menu keeps the shop,
    /// PC and communication entries, and their screens close back to the menu.
    static var showsLounge: Bool { LoungeSetting.isOn() }

    // Command-number shortcuts follow this menu order. The settings/account button is always the last menu item.
    // With the Lounge, the shop, PC and communication screens open from its counters (spec 2026-11-30-lounge-v1).
    static var menuOrder: [PopoverDestination] { showsLounge
        ? [.party, .battle, .bag, .lounge, .badges, .trainerCard, .pet, .account]
        : [.party, .battle, .bag, .store, .badges, .storage, .trainerCard, .trade, .pet, .account] }

    /// Screens the Lounge staff and PCs open; closing one returns to the Lounge.
    var isLoungeService: Bool { Self.showsLounge && (self == .store || self == .exchange || self == .storage || self == .trade) }

    var id: Self { self }
    var title: String {
        switch self {
        case .party: L10n.t("포켓몬")
        case .battle: L10n.t("배틀")
        case .bag: L10n.t("가방")
        case .lounge: L10n.t("라운지")
        case .store: L10n.t("프렌들리숍")
        case .exchange: L10n.t("BP 교환")
        case .badges: Self.badgesTitle(bossesRevealed: false)
        case .account: L10n.t("계정")
        case .storage: L10n.t("PC")
        case .trainerCard: L10n.t("트레이너 카드")
        case .trade: L10n.t("통신")
        case .pet: L10n.t("펫")
        }
    }
    var icon: String {
        switch self {
        case .party: "hgss-menu-pokemon"
        case .battle: "hgss-menu-battle"
        case .bag: "hgss-menu-bag"
        case .store, .exchange: "hgss-menu-store"
        case .lounge: "hgss-menu-lounge"
        case .trainerCard: "hgss-menu-account"
        case .account: "hgss-menu-options"
        case .storage: "hgss-menu-storage"
        case .trade: "hgss-menu-trade"
        case .badges: "hgss-menu-badge-boulder"
        // The pet entry draws the pet's own party icon (`PetView.petMenuImage`); this shows only without one.
        case .pet: "hgss-menu-pokemon"
        }
    }

    /// The badge entry's icon (spec 2026-12-01-menu-badge-icon-and-wild-title): the latest Kanto badge, Boulder before
    /// any, and a crown once Green and Red are both beaten. 2026-12-20 request: a Johto badge, once earned, is the latest
    /// one; the crown waits for all eight Johto badges then. 2026-12-22 request: the Champion Ribbon once Lance is beaten.
    /// 2026-12-14 request: the badge case is named for its gyms, and for the bosses too once Green is revealed.
    static func badgesTitle(bossesRevealed: Bool) -> String {
        bossesRevealed ? L10n.t("체육관·보스") : L10n.t("체육관")
    }

    static func badgeIcon(badges: Int, johtoBadges: Int = 0, beatGreenAndRed: Bool, beatLance: Bool = false) -> String {
        if beatLance { return "hgss-menu-badge-champion" }
        let allJohto = JohtoGymBadge.allCases.count
        if beatGreenAndRed, johtoBadges == 0 || johtoBadges >= allJohto { return "hgss-menu-badge-crown" }
        if johtoBadges > 0 { return "hgss-menu-badge-\(JohtoGymBadge.allCases[min(johtoBadges, allJohto) - 1].rawValue)" }
        return "hgss-menu-badge-\(GymBadge.allCases[min(max(badges, 1), GymBadge.allCases.count) - 1].rawValue)"
    }
}

extension View {
    func pixelPanel(fill: Color, lineWidth: CGFloat = 2) -> some View {
        padding(6)
            .background(HGSSFrame().fill(fill))
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: lineWidth) }
            .overlay { HGSSFrame().stroke(.white.opacity(0.7), lineWidth: 1).padding(3) }
    }
}

/// Not generic over the store: a generic view re-resolves every `some View` type at runtime on each body pass
/// (about a third of the main thread during battles, 2026-12-15 profile).
public struct PetView: View {
    var store: any TokenUsageViewState
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.displayScale) var displayScale
    @Environment(\.hgssAssetBundle) var environmentAssetBundle
    @State var battleSurfaceAvailable = true
    let updateState: AppUpdateDisplayState
    let onOpenCloud: () -> Void
    let onCheckUpdates: (Bool) -> Void
    let onInstallUpdate: () -> Void
    let onOpenInstalledApp: () -> Void
    let onDismissUpdate: () -> Void
    let onCancelUpdate: () -> Void
    let onPanelVisibilityChange: (Bool) -> Void
    let sprite: (String) -> NSImage?
    let menuIcon: (String) -> NSImage?
    let spriteMetrics: (String) -> SpriteDisplayMetrics?
    let walkingRight: Bool?
    let jump: PetJump?
    let onTopContentInsetChange: (CGFloat) -> Void
    let onBottomContentInsetChange: (CGFloat) -> Void
    let onWalkingEnabledChange: (Bool) -> Void
    let onRoamingActivityChange: (Bool) -> Void
    let onWalkingBoundsChange: (CGRect?) -> Void
    let previewsMachineTypes: Bool
    @State var showsStatus = false
    @State var statusOpenedByUser = false
    @State var showsMainMenu = false
    @State var communicationMode: CommunicationMode = .menu
    @State var destination: PopoverDestination = .party
    /// The Lounge place, kept while a counter's screen is open; a menu entry starts over at the entrance.
    @State var loungeWalker = LoungeWalker(place: .entrance)
    @State var selectedPartyID: UUID?
    @State var partyBackSelected = false
    /// The encounter field's party cursor (the party count is Back); nil starts on the lead.
    @State var waitingPartyCursor: Int?
    /// The slot chosen on the encounter field, whose party menu opens once the party screen is shown.
    @State var waitingPartyMenuID: UUID?
    /// The wild Pokémon the player chose to battle; until then its encounter is asked on the waiting screen.
    @State var acceptedEncounterID: UUID?
    /// The HGSS wild-battle transition frame while 배틀하기 covers the field.
    @State var encounterTransitionFrame: HGSSWildEncounterTransition.Frame?
    @State var encounterAnswerCursor = 0
    @State var showsPartySummary = false
    @State var selectedRecoveryItem: InventoryItem?
    /// The HP rising on a battle party card, drawn on that Pokémon's battle bar too (2026-12-20 user decision).
    @State var battleRisingHP: (id: UUID, hp: Int)?
    @State var bagRecoveryOnly = false
    /// The bag was opened from a wild encounter's commands; closing it returns to that encounter.
    @State var bagReturnsToEncounter = false
    @State var accountPanel = AccountPanelState()
    @AppStorage(LanguagePreference.storageKey) var languagePreference = LanguagePreference.system.storedValue
    @AppStorage(PetDisplayPreferences.petScaleKey) var petScale = 1.0
    @AppStorage(PetDisplayPreferences.walkingKey) var allowsPetWalking = false
    @AppStorage(PetDisplayPreferences.miniPetKey) var usesMiniPet = false
    @AppStorage(PetDisplayPreferences.showsNameKey) var showsPetName = true
    @AppStorage(PetDisplayPreferences.showsExperienceKey) var showsPetExperience = true
    @AppStorage(AppVersionNotice.lastSeenVersionKey) var lastSeenAppVersion = ""
    @AppStorage(LoungeIntro.seenKey) var loungeIntroSeen = false
    /// Until the 펫 page is first opened its menu entry carries a 새로 badge (spec 2026-12-17-pet-menu-discoverability).
    @AppStorage(PetPage.seenKey) var petPageSeen = false
    /// Read so the menu redraws when settings turn the Lounge on or off.
    @AppStorage(LoungeSetting.storageKey) var loungeEnabled = true
    /// Lounge visits so far, so each brings the next four guests (docs/specs/2026-12-01-lounge-one-room.md D6).
    @AppStorage("lounge-guest-round") var loungeGuestRound = 0
    @State var versionNoticeLines: [String] = []
    @State var showsBattleInvitations = false
    @State var notificationLearningTarget: UUID?
    @State var routeMessage: String?
    @State var startsNewAdventure = false
    @State var editsTrainer = false
    /// The player closed the make-your-card question; it returns on the next launch or from the Trainer Card menu.
    @State var trainerSetupDismissed = false
    @State var starterCandidate = StarterSelectionState()
    @State var redRewardSession = RedRewardSession()
    @State var showsConnectionPanel = false
    @State var restoreAttempted = false
    @State var rosterReleaseChoice: UUID?
    /// The open challenge or forfeit question (spec 2026-11-28-gym-challenge-confirmation).
    @State var gameConfirmation: GameConfirmation?
    /// A nearby battle's steps and ending lines on the battle screen (`PetView+LinkBattle`).
    @State var linkPlayback = LinkBattlePlayback()
    @State var showsRestoreConfirmation = false
    @State var confirmationCursor = 0
    @State var storeCategory: InventoryCategory = .balls
    /// The Battle Frontier exchange clerk the BP screen belongs to.
    @State var exchangeCounter = BattlePointCounter.technicalMachines
    @State var bagCategory: InventoryCategory = .medicine
    @State var localPlayback = LocalBattlePlayback()
    /// Per-tick frames, read in the body only through `BattleFrameReader` (presence through `frames.live`).
    var frames: BattleFrameFeed { localPlayback.frames }
    var battleFrame: BattleAnimationFrame? {
        get { frames.remote }
        nonmutating set { frames.remote = newValue }
    }
    @State var entrancePlaybackID: UUID?
    enum EntranceConfirmation { case inactive, available, requested }
    @State var entranceConfirmation = EntranceConfirmation.inactive
    var entranceFrame: BattleAnimationFrame? {
        get { frames.entrance }
        nonmutating set { frames.entrance = newValue }
    }
    var gymLeaderFrame: GymLeaderFrame? {
        get { frames.gymLeader }
        nonmutating set { frames.gymLeader = newValue }
    }
    @State var lastBattlefieldPalette: Int?
    var gymCutIn: BattleFrameFeed.GymCutIn? {
        get { frames.gymCutIn }
        nonmutating set { frames.gymCutIn = newValue }
    }
    @State var enteredOpponents = Set<UUID>()
    @State var battlePlayingID: UUID?
    @State var battlePlaybackGate = BattlePlaybackGate()
    @State var battleMenu = "main"
    /// How long a refused command's line stays before the menu's line returns (app choice; HGSS waits for A).
    static var battleFeedbackDuration: Duration { .seconds(2) }
    /// Keep the two-screen size for post-battle prompts and the online encounter waiting screen.
    @State var holdsBattleCanvas = false
    /// A run command whose result is not known yet (server commands answer asynchronously).
    @State var awaitsRunResult = false
    /// A successful run returns to the main menu once its dialogue ends, not to the encounter waiting screen.
    @State var returnsToMenuAfterRun = false
    /// A badge earned in the last gym battle, celebrated once its battle dialogue has finished.
    @State var awardedBadge: AwardedBadge?
    @State var menuCursor = 0
    /// Index into `LocalSettingsRow.all` in display order.
    @State var settingsCursor = 0
    /// The pet page cursor: a `PetPage.Row` index, then `PetPage.backIndex` for 돌아가기.
    @State var petPageCursor = 0
    /// The 펫 page shows its GitHub window instead of its options (spec 2026-12-21-github-readme-pet-gif).
    @State var showsGitHubPet = false
    /// The badge case slot under the arrow keys; nil follows the current challenge.
    @State var badgeSelection: Int?
    @State var badgeFocus = BadgeCaseFocus.badges
    /// HGSS party flow: context menu for one Pokémon, then SWITCH target selection and its slide animation.
    @State var partyMenuID: UUID?
    @State var partyMenuCursor = 0
    /// The menu shows GIVE/TAKE instead of the commands.
    @State var partyMenuShowsItems = false
    /// What the last TAKE did, shown in the prompt bar until the next input.
    @State var partyNotice: String?
    /// The Pokémon the bag is choosing an item for (party GIVE).
    @State var heldItemRecipientID: UUID?
    /// Equal to `selectedRecoveryItem` while that item is being given instead of used.
    @State var givingItem: InventoryItem?
    @State var partySwapSourceID: UUID?
    @State var partySwapOffsets: [Int: CGFloat] = [:]
    @State var partySwapping = false
    /// The Pokémon whose nickname is being entered (party menu, PC menu or the question after a catch).
    @State var namingPokemonID: UUID?
    @State var nicknameQuestionCursor = 0
    @State var battleCursor = 0
    /// The battle party select-Pokémon screen (Shift / Summary / Check moves) is open for this Pokémon.
    @State var battleSelectedPokemonID: UUID?
    /// BattleInput_CursorSave_FightMenu: HGSS keeps one move cursor for the player's battler, in the battle's own data.
    @State var lastBattleMove = 0
    @State var shopNotice: String?
    /// Bumped on each menu entry so screen-owned state (cursor, page, open prompt) starts over.
    @State var screenEntry = 0
    @State var learnedMoveNotice: [String] = []
    @State var deferredLearningID: Int?
    @State var evolutionKeyMonitor: Any?
    /// True until the scene commits or cancels the pending evolution.
    @State var isEvolving = false
    /// The scene on screen; it outlives `isEvolving` for the congratulations message.
    @State var evolutionPlayback: EvolutionPlayback?
    /// The Pokémon just hatched while its scene plays (Johto stage 6); already saved in the party.
    @State var hatchingBaby: GamePokemon?
    @State var postEvolutionLearnerID: UUID?
    @State var evolutionConfirmSignal = 0
    @State var evolutionCancelSignal = 0
    /// Pokémon whose scene already ran while this panel was open without resolving its evolution.
    @State var skippedEvolutionIDs: Set<UUID> = []
    @State var completionBurst = false
    @State var showsPetCompletionEffect = false

    public init(
        tokenUsageStore: any TokenUsageViewState,
        sprite: @escaping (String) -> NSImage? = { _ in nil },
        spriteMetrics: @escaping (String) -> SpriteDisplayMetrics? = { _ in nil },
        menuIcon: @escaping (String) -> NSImage? = { _ in nil },
        walkingRight: Bool? = nil,
        jump: PetJump? = nil,
        updateState: AppUpdateDisplayState = .init(),
        onOpenCloud: @escaping () -> Void = {},
        onCheckUpdates: @escaping (Bool) -> Void = { _ in },
        onInstallUpdate: @escaping () -> Void = {}, onOpenInstalledApp: @escaping () -> Void = {},
        onDismissUpdate: @escaping () -> Void = {}, onCancelUpdate: @escaping () -> Void = {},
        onPanelVisibilityChange: @escaping (Bool) -> Void = { _ in },
        onTopContentInsetChange: @escaping (CGFloat) -> Void = { _ in },
        onBottomContentInsetChange: @escaping (CGFloat) -> Void = { _ in },
        onWalkingEnabledChange: @escaping (Bool) -> Void = { _ in },
        onRoamingActivityChange: @escaping (Bool) -> Void = { _ in },
        onWalkingBoundsChange: @escaping (CGRect?) -> Void = { _ in }
    ) {
        store = tokenUsageStore
        self.onOpenCloud = onOpenCloud
        self.updateState = updateState; self.onCheckUpdates = onCheckUpdates
        self.onOpenInstalledApp = onOpenInstalledApp
        self.onInstallUpdate = onInstallUpdate; self.onDismissUpdate = onDismissUpdate; self.onCancelUpdate = onCancelUpdate
        self.onPanelVisibilityChange = onPanelVisibilityChange
        self.sprite = sprite
        self.menuIcon = menuIcon
        self.spriteMetrics = spriteMetrics
        self.walkingRight = walkingRight
        self.jump = jump
        self.onTopContentInsetChange = onTopContentInsetChange
        self.onBottomContentInsetChange = onBottomContentInsetChange
        self.onWalkingEnabledChange = onWalkingEnabledChange
        self.onRoamingActivityChange = onRoamingActivityChange
        self.onWalkingBoundsChange = onWalkingBoundsChange
        #if DEBUG
        previewsMachineTypes = CommandLine.arguments.contains("--preview-tm-types")
        #else
        previewsMachineTypes = false
        #endif
    }

    public var body: some View {
        linkBattleObservedSurface
        .onChange(of: store.game.active?.id) { _, id in
            starterCandidate = StarterSelectionState()
            if id == nil {
                startsNewAdventure = false
                restoreAttempted = false
                removeEvolutionKeyMonitor()
                isEvolving = false
                evolutionPlayback = nil
                showsPetCompletionEffect = false
                learnedMoveNotice = []
                destination = .party
                showsPartySummary = false
                selectedRecoveryItem = nil
                showsMainMenu = false
                showsStatus = true
            }
            if id != nil {
                selectedPartyID = id
            }
        }
        .onChange(of: store.game.pokemon.map { $0.learning?.pending.first?.moveId }) { _, _ in
            deferredLearningID = nil
            if let id = postEvolutionLearnerID,
               !store.game.pokemon.contains(where: { $0.id == id && $0.learning?.pending.isEmpty == false }) {
                postEvolutionLearnerID = nil
            }
        }
        .onChange(of: store.game.active) { old, new in
            guard let old, let new, old.id == new.id, old.learning?.pending.isEmpty == false else { return }
            showLearnedMoveNotice(previous: old.moves, current: new.moves)
        }
        // A local refusal line (no running from a trainer, trapped) is read once: another command screen or a moment
        // later gives the box back to the menu's line ("…은 무엇을 할까?").
        .onChange(of: battleMenu) { _, _ in if store.online == nil, store.battleFeedback != nil { store.dismissBattleFeedback() } }
        .task(id: store.battleFeedback) {
            guard store.online == nil, let shown = store.battleFeedback else { return }
            try? await Task.sleep(for: Self.battleFeedbackDuration)
            if !Task.isCancelled, store.battleFeedback == shown { store.dismissBattleFeedback() }
        }
        .onAppear { if let route = store.notificationRoute { applyNotificationRoute(route) } }
        .onAppear { evaluateVersionNotice() }
        .onChange(of: store.notificationMessage) { _, message in
            if message != nil, linkBattle == nil { showsStatus = true; showsMainMenu = false; destination = .account; showsBattleInvitations = false }
        }
        .onChange(of: store.notificationRoute) { _, route in
            if let route { applyNotificationRoute(route) }
        }
        .onChange(of: updateState.blocksGameplay) { _, blocked in
            if !blocked, let route = store.notificationRoute { applyNotificationRoute(route) }
        }
        .onChange(of: languagePreference) { _, _ in
            Task { await store.refreshNotificationPermission(request: false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await store.refreshNotificationPermission(request: false) }
        }
        .onChange(of: showsStatus) { _, visible in
            onPanelVisibilityChange(visible)
            if visible { onCheckUpdates(false) }
            if visible { redRewardSession.panelOpened() } else { redRewardSession.panelClosed() }
            if visible, selectedPartyID == nil { selectedPartyID = store.game.activeID }
            // A hidden panel keeps the nearby trade going; showing it again returns to the trade screen.
            if let center = store.tradeCenter, center.isOpen {
                center.setHidden(!visible)
                if visible, !updateState.blocksGameplay, !promptsTrainerSetup { destination = .trade; communicationMode = .trade; showsMainMenu = false }
            }
            // The same for a nearby battle: it goes on hidden and the panel returns to the battle screen.
            if let center = store.linkBattleCenter, center.isOpen {
                center.setHidden(!visible)
                if visible, !updateState.blocksGameplay, !promptsTrainerSetup { destination = linkBattleDestination; communicationMode = .battle; showsMainMenu = false }
            }
            if !visible {
                dropScreenQuestions()
                selectedPartyID = nil
                partyBackSelected = false
                postEvolutionLearnerID = nil
                postponeEvolution()
            }
        }
    }

    private func evaluateVersionNotice() {
        let current = HGSSVersionNoticeView.currentVersion
        switch AppVersionNotice.decide(current: current, lastSeen: lastSeenAppVersion.isEmpty ? nil : lastSeenAppVersion,
                                       hasAdventure: !store.game.pokemon.isEmpty) {
        case .none: break
        case .record: lastSeenAppVersion = current
        case .show(let lines): versionNoticeLines = lines
        }
    }

    var usesItemCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && (destination == .bag || destination == .store || destination == .exchange)
    }

    /// The bag, the yen shop or the BP exchange, each drawn over the whole panel.
    @ViewBuilder func itemCanvasContent(for destination: PopoverDestination) -> some View {
        switch destination {
        case .bag: bagContent.id(screenEntry)
        case .exchange: exchangeContent.id(screenEntry)
        default: storeContent.id(screenEntry)
        }
    }

    var usesStarterCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && store.game.pokemon.isEmpty
    }

    var usesPartyCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && !showsPartySummary && !store.game.pokemon.isEmpty
    }

    var usesSummaryCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && showsPartySummary
    }

    var usesLoungeCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .lounge && !promptsTrainerSetup
    }

    var usesStorageCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .storage && store.online == nil
    }

    /// Adventures from before the Trainer Card are asked for the trainer's appearance and name when the panel opens,
    /// after the version notice and outside battles.
    var promptsTrainerSetup: Bool {
        store.online == nil && store.game.needsTrainerCard && !trainerSetupDismissed && versionNoticeLines.isEmpty
            && selectedRecoveryItem == nil && evolutionPlayback == nil && !isBattleInProgress && namingPokemonID == nil
            && store.game.nicknameOfferID == nil
    }

    /// The Trainer Card menu, or making the card before the first Pokémon of a new local adventure.
    var usesTrainerCanvas: Bool {
        // The version notice and the new-adventure question are single-screen panels shown instead of this canvas.
        // A save that cannot be written (canChooseStarter is false) keeps the briefcase and its warning instead.
        if promptsTrainerSetup { return true }
        guard !showsMainMenu, selectedRecoveryItem == nil, store.online == nil, versionNoticeLines.isEmpty else { return false }
        if destination == .trade { return store.tradeCenter != nil }
        return destination == .trainerCard || (usesStarterCanvas && startsNewAdventure && store.game.trainer == nil && store.canChooseStarter)
    }

    /// The Heart Scale move relearner uses both DS screens, like HGSS overlay 68.
    var usesRelearnerCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == .heartScale && givingItem != .heartScale && destination == .bag
    }

    /// The settled trade plays on both DS screens, like a battle.
    var usesTradeSequenceCanvas: Bool {
        usesTrainerCanvas && destination == .trade && !promptsTrainerSetup && store.tradeCenter?.completed != nil
    }

    var localEncounterOffer: WildEncounter? {
        guard store.online == nil, !isBattleInProgress, !frames.live.remote else { return nil }
        return store.game.pendingEncounter
    }

    var usesBattleCanvas: Bool {
        !showsMainMenu && destination == .battle && evolutionPlayback == nil
        && !asksEncounter
        && (hasBattleActivity || holdsBattleCanvas || awardedBadge != nil || nicknameOfferPokemon != nil)
    }

    /// A local wild Pokémon has appeared and the player has not chosen to battle it yet.
    var askedEncounter: WildEncounter? {
        guard let offer = localEncounterOffer, offer.pokemon.id != acceptedEncounterID, battleSteps.isEmpty else { return nil }
        return offer
    }

    var asksEncounter: Bool { askedEncounter != nil }

    /// Waiting for a wild encounter, or asking about one that appeared: one screen, the size of the menu.
    var usesEncounterField: Bool {
        !showsMainMenu && destination == .battle && evolutionPlayback == nil && selectedRecoveryItem == nil
            && !store.game.pokemon.isEmpty
            // A wild Pokémon is asked about before a badge or nickname question left from an earlier battle (as in 0.3.2).
            && (asksEncounter || !hasBattleActivity && awardedBadge == nil && nicknameOfferPokemon == nil)
    }

    /// The battle canvas (two screens) or the encounter field (one screen).
    var usesBattleSurface: Bool { usesBattleCanvas || usesEncounterField }

    var isBattleInProgress: Bool {
        !battleSteps.isEmpty || battleGame.battle != nil || store.online?.pvpBattle != nil || store.online?.battlePresentation != nil
    }

    var hasBattleActivity: Bool {
        !battleSteps.isEmpty || store.online?.pvpBattle != nil || frames.live.remote || store.online?.battlePresentation != nil || battleGame.battle != nil || battleGame.pendingEncounter != nil
    }

    var localBattleReadyToReturnToMenu: Bool {
        store.online == nil && !hasBattleActivity && awardedBadge == nil
            && nicknameOfferPokemon == nil && namingPokemonID == nil && evolutionPlayback == nil
    }

    /// What the open panel currently shows, reported for first-display analytics.
    var analyticsDisplays: [AnalyticsDisplay] {
        guard showsStatus, !showsMainMenu, !showsConnectionPanel, !updateState.visible, !updateState.blocksGameplay else { return [] }
        if isEvolving, let evolutionPlayback { return [.evolution(pokemonID: evolutionPlayback.pokemonID) ] }
        switch destination {
        case .party where selectedRecoveryItem == nil && store.firstPokemonGuide == nil:
            if showsPartySummary, let id = selectedPartyID { return id == store.game.egg?.id ? [] : [.pokemon([id], surface: .summary)] }
            let members = store.game.pokemon.prefix(store.rosterMaximumPokemonCount).map(\.id)
            return members.isEmpty ? [] : [.pokemon(members, surface: .party)]
        case .battle:
            if let step = store.localBattleSteps.first {
                var shown: [AnalyticsDisplay] = [.battleStep(step.id)]
                if step.levelUp != nil, let recipient = step.experienceRecipient { shown.append(.pokemon([recipient.id], surface: .battle)) }
                return shown
            }
            return store.game.pendingEncounter != nil ? [.encounter] : []
        default:
            return []
        }
    }

    func navigate(to target: PopoverDestination) {
        // A nearby battle keeps the screen until it is over; leaving asks to forfeit (spec "흐름").
        if linkBattle != nil { askToForfeitLinkBattle(); return }
        if let surface = AnalyticsSurface(rawValue: target.rawValue) { store.recordDisplay(.panel(surface, byUser: true)) }
        if target == .party, let learner = menuAttention.learningTarget {
            deferredLearningID = nil
            notificationLearningTarget = learner.id
        }
        menuCursor = PopoverDestination.menuOrder.firstIndex(of: target) ?? 0
        if target == .badges { badgeSelection = nil; badgeFocus = .badges }
        if target == .lounge {
            loungeWalker = .entry(round: loungeGuestRound)
            loungeGuestRound += 1
            store.recordLoungeVisit()
        }
        selectedRecoveryItem = nil
        heldItemRecipientID = nil
        showsPartySummary = false
        partyBackSelected = false
        bagRecoveryOnly = false
        battleCursor = 0
        petPageCursor = 0
        showsGitHubPet = false
        if target == .pet { petPageSeen = true }
        // Every menu entry opens the screen fresh, even when it is the screen that was already open.
        storeCategory = .balls; bagCategory = .medicine; shopNotice = nil
        showsBattleInvitations = false
        accountPanel.showsDeviceSessions = false; accountPanel.accountConfirmation = nil
        closePartyFlow(); selectedPartyID = store.game.activeID
        battleMenu = "main"
        editsTrainer = false
        communicationMode = .menu
        screenEntry += 1
        destination = target
        showsMainMenu = false
    }

    private func applyNotificationRoute(_ route: GameNotificationRoute) {
        showsStatus = true
        guard !updateState.blocksGameplay else { return }
        store.consumeNotificationRoute()
        if route.isNearbyRequest {
            let pendingID = route.kind == .trade ? store.tradeCenter?.session?.id : store.linkBattleCenter?.session?.id
            let expected: CommunicationMode = route.kind == .trade ? .trade : .battle
            guard pendingID == route.targetId, pendingCommunication == expected else {
                routeMessage = L10n.t("이미 처리했거나 시간이 지난 신청이에요.")
                return
            }
        }
        showsMainMenu = false; selectedRecoveryItem = nil; heldItemRecipientID = nil; dropScreenQuestions()
        notificationLearningTarget = nil
        // During a nearby battle every notification opens the battle, and its own route is dropped, not kept for later.
        if linkBattle != nil { destination = .battle; return }
        if route.kind == .learning, store.localBattleSteps.contains(where: { $0.learningMove != nil }) {
            destination = .battle
            showsPartySummary = false
            return
        }
        switch route.kind {
        case .gymRematch where route.johtoBadge != nil:
            guard let badge = route.johtoBadge, store.game.johtoRematchUnlocked() else { openMainMenu(); return }
            if store.game.battle != nil || !store.localBattleSteps.isEmpty { destination = .battle; return }
            navigate(to: .badges)
            badgeSelection = HGSSGymChallengeView.base(of: .johto, game: store.game)
                .map { $0 + (JohtoGymBadge.allCases.firstIndex(of: badge) ?? 0) }
            if !store.game.canRematch(badge, at: Date()) {
                routeMessage = store.game.hasWonRematch(badge.rawValue, on: Date())
                    ? L10n.t("오늘의 재대결은 이미 이겼어요. 다음 주에 다시 도전할 수 있어요.")
                    : L10n.t("오늘의 재대결 시간이 지났어요. 배지에서 다음 일정을 확인해 주세요.")
            }
        case .gymRematch:
            guard let badge = route.badge, store.game.rematchUnlocked else { openMainMenu(); return }
            if store.game.battle != nil || !store.localBattleSteps.isEmpty { destination = .battle; return }
            navigate(to: .badges)
            badgeSelection = GymBadge.allCases.firstIndex(of: badge)
            if !store.game.canRematch(badge, at: Date()) {
                routeMessage = store.game.hasWonRematch(badge.rawValue, on: Date())
                    ? L10n.t("오늘의 재대결은 이미 이겼어요. 다음 주에 다시 도전할 수 있어요.")
                    : L10n.t("오늘의 재대결 시간이 지났어요. 배지에서 다음 일정을 확인해 주세요.")
            }
        case .encounter:
            destination = .battle
            if store.game.pendingEncounter?.pokemon.id != route.targetId { routeMessage = L10n.t("이미 지나간 만남이에요. 현재 모험을 확인해 주세요.") }
        case .invitation:
            destination = .account; showsBattleInvitations = true
            if !(store.online?.battleInvitations ?? []).contains(where: { $0.id == route.targetId && $0.isPending() }) { routeMessage = L10n.t("이미 처리되었거나 만료된 도전장이에요.") }
        case .hatch:
            // The open menu hatches the ready egg by itself (`dueHatch`).
            showsMainMenu = true; showsPartySummary = false
            if store.game.egg?.id != route.targetId { routeMessage = L10n.t("이미 태어난 알이에요.") }
        case .evolution:
            // The open menu plays the waiting evolution by itself (`dueEvolutionID`).
            showsMainMenu = true; showsPartySummary = false
            guard let pet = store.game.pokemon.first(where: { $0.id == route.targetId }) else { routeMessage = L10n.t("현재 파티에 없는 포켓몬이에요."); return }
            if pet.progression.pendingEvolution == nil { routeMessage = L10n.t("이미 처리된 진화 소식이에요.") }
        case .trade:
            if store.linkBattleCenter?.blocksNewRequest == false { store.linkBattleCenter?.close() }
            destination = .trade; communicationMode = .trade
        case .linkBattle:
            if store.tradeCenter?.blocksNewRequest == false { store.tradeCenter?.close() }
            destination = .trade; communicationMode = .battle
        case .levelUp:
            if store.game.battle != nil || !store.localBattleSteps.isEmpty { destination = .battle; return }
            destination = .party
            guard store.game.pokemon.contains(where: { $0.id == route.targetId }) else {
                showsPartySummary = false
                routeMessage = L10n.t("현재 파티에 없는 포켓몬이에요.")
                return
            }
            selectedPartyID = route.targetId
            showsPartySummary = true
        case .learning:
            destination = .party; selectedPartyID = route.targetId; showsPartySummary = true
            guard let pet = store.game.pokemon.first(where: { $0.id == route.targetId }) else { routeMessage = L10n.t("현재 파티에 없는 포켓몬이에요."); return }
            if pet.learning?.pending.isEmpty == false {
                deferredLearningID = nil
                notificationLearningTarget = pet.id
                routeMessage = menuAttention.learningAfterBattle
            } else { routeMessage = L10n.t("이미 처리된 기술 학습 소식이에요.") }
        }
    }

    /// Questions one screen asked go with that screen: the panel reopens on the main menu, and a notification
    /// opens another screen, so neither may keep a question that would act on the screen left behind.
    /// A catch's nickname offer stays in the game and asks again on the battle screen.
    func dropScreenQuestions() {
        gameConfirmation = nil; showsRestoreConfirmation = false; rosterReleaseChoice = nil; routeMessage = nil
        namingPokemonID = nil
    }

    /// A Lounge counter's screen closed: back on the same tile, facing the same way, or out through the link
    /// counter's door after a trade or battle.
    func returnToLounge() {
        guard PopoverDestination.showsLounge else {
            communicationMode = .menu
            editsTrainer = false
            openMainMenu()
            return
        }
        loungeWalker.comeOut()
        communicationMode = .menu
        editsTrainer = false
        destination = .lounge
        showsMainMenu = false
    }

    func openMainMenu() {
        menuCursor = PopoverDestination.menuOrder.firstIndex(of: destination) ?? 0
        showsMainMenu = true
    }

    func menuIconView(_ name: String, size: CGFloat = 64) -> some View {
        Group {
            if let image = menuIcon(name) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            } else {
                Image(systemName: "questionmark.circle")
            }
        }.frame(width: size, height: size).accessibilityLabel(PokemonDisplayName.name(for: PokemonAppearance.speciesName(name)))
    }

}

/// The evolution being played, captured at its start because committing clears the pending evolution.
struct EvolutionPlayback {
    let id = UUID()
    let pokemonID: UUID
    let sourceSpeciesName: String
    let targetSpeciesName: String
    let displayName: String
}

enum PetViewTiming {
    /// Spec E2: a self-advancing battle phase visible this long without advancing counts as blocked.
    static let battleStallTimeout = Duration.seconds(30)
}
