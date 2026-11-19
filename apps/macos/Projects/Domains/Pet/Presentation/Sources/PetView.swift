import AppKit
import PetDomain
import SwiftUI

private enum PopoverDestination: String, CaseIterable, Identifiable {
    case party, battle, bag, store, badges, account, storage

    var id: Self { self }
    var title: String {
        switch self {
        case .party: L10n.t("포켓몬")
        case .battle: L10n.t("배틀")
        case .bag: L10n.t("가방")
        case .store: L10n.t("프렌들리숍")
        case .badges: L10n.t("배지")
        case .account: L10n.t("계정")
        case .storage: L10n.t("PC")
        }
    }
    var icon: String {
        switch self {
        case .party: "hgss-menu-pokemon"
        case .battle: "hgss-menu-battle"
        case .bag: "hgss-menu-bag"
        case .store: "hgss-menu-store"
        case .badges, .account, .storage: "hgss-menu-account"
        }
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

public struct PetView<UsageStore: TokenUsageViewState>: View {
    @ObservedObject private var store: UsageStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var battleSurfaceAvailable = true
    private let updateState: AppUpdateDisplayState
    private let onCheckUpdates: (Bool) -> Void
    private let onInstallUpdate: () -> Void
    private let onOpenInstalledApp: () -> Void
    private let onDismissUpdate: () -> Void
    private let onCancelUpdate: () -> Void
    private let sprite: (String) -> NSImage?
    private let menuIcon: (String) -> NSImage?
    private let spriteMetrics: (String) -> SpriteDisplayMetrics?
    private let onTopContentInsetChange: (CGFloat) -> Void
    private let previewsMachineTypes: Bool
    @State private var showsStatus = false
    @State private var statusOpenedByUser = false
    @State private var showsMainMenu = false
    @State private var destination: PopoverDestination = .party
    @State private var selectedPartyID: UUID?
    @State private var partyBackSelected = false
    @State private var showsPartySummary = false
    @State private var selectedRecoveryItem: InventoryItem?
    @State private var bagRecoveryOnly = false
    @State private var accountPanel = AccountPanelState()
    @AppStorage(LanguagePreference.storageKey) private var languagePreference = LanguagePreference.system.storedValue
    @AppStorage(PetDisplayPreferences.petScaleKey) private var petScale = 1.0
    @AppStorage(PetDisplayPreferences.miniPetKey) private var usesMiniPet = false
    @AppStorage(PetDisplayPreferences.showsNameKey) private var showsPetName = true
    @AppStorage(PetDisplayPreferences.showsExperienceKey) private var showsPetExperience = true
    @AppStorage(AppVersionNotice.lastSeenVersionKey) private var lastSeenAppVersion = ""
    @State private var versionNoticeLines: [String] = []
    @State private var showsBattleInvitations = false
    @State private var notificationLearningTarget: UUID?
    @State private var routeMessage: String?
    @State private var startsNewAdventure = false
    @State private var starterCandidate = StarterSelectionState()
    @State private var showsConnectionPanel = false
    @State private var restoreAttempted = false
    @State private var rosterReleaseChoice: UUID?
    @State private var showsGymForfeitConfirmation = false
    @State private var showsRestoreConfirmation = false
    @State private var confirmationCursor = 0
    @State private var storeCategory: InventoryCategory = .balls
    @State private var bagCategory: InventoryCategory = .medicine
    @State private var localPlaybackFrame: BattleAnimationFrame?
    @State private var completedLocalBattleStepID: UUID?
    @State private var localPlaybackStepID: UUID?
    @State private var localPlaybackBusy = false
    @State private var battleFrame: BattleAnimationFrame?
    @State private var entrancePlaybackID: UUID?
    @State private var entranceFrame: BattleAnimationFrame?
    @State private var gymLeaderFrame: GymLeaderFrame?
    @State private var enteredOpponents = Set<UUID>()
    @State private var battlePlayingID: UUID?
    @State private var battlePlaybackGate = BattlePlaybackGate()
    @State private var battleMenu = "main"
    /// Keep the two-screen size for post-battle prompts and the online encounter waiting screen.
    @State private var holdsBattleCanvas = false
    /// A run command whose result is not known yet (server commands answer asynchronously).
    @State private var awaitsRunResult = false
    /// A successful run returns to the main menu once its dialogue ends, not to the encounter waiting screen.
    @State private var returnsToMenuAfterRun = false
    /// A badge earned in the last gym battle, celebrated once its battle dialogue has finished.
    @State private var awardedBadge: GymBadge?
    @State private var menuCursor = 0
    /// HGSS party flow: context menu for one Pokémon, then SWITCH target selection and its slide animation.
    @State private var partyMenuID: UUID?
    @State private var partyMenuCursor = 0
    @State private var partySwapSourceID: UUID?
    @State private var partySwapOffsets: [Int: CGFloat] = [:]
    @State private var partySwapping = false
    /// The Pokémon whose nickname is being entered (party menu, PC menu or the question after a catch).
    @State private var namingPokemonID: UUID?
    @State private var nicknameQuestionCursor = 0
    @State private var battleCursor = 0
    /// HGSS reopens the move list on the move last used by that Pokémon.
    @State private var lastBattleMove: [UUID: Int] = [:]
    @State private var shopNotice: String?
    @State private var learnedMoveNotice: [String] = []
    @State private var deferredLearningID: Int?
    @State private var evolutionKeyMonitor: Any?
    /// True until the scene commits or cancels the pending evolution.
    @State private var isEvolving = false
    /// The scene on screen; it outlives `isEvolving` for the congratulations message.
    @State private var evolutionPlayback: EvolutionPlayback?
    @State private var postEvolutionLearnerID: UUID?
    @State private var evolutionConfirmSignal = 0
    @State private var evolutionCancelSignal = 0
    /// Pokémon whose scene already ran while this panel was open without resolving its evolution.
    @State private var skippedEvolutionIDs: Set<UUID> = []
    @State private var completionBurst = false
    @State private var showsPetCompletionEffect = false

    public init(
        tokenUsageStore: UsageStore,
        sprite: @escaping (String) -> NSImage? = { _ in nil },
        spriteMetrics: @escaping (String) -> SpriteDisplayMetrics? = { _ in nil },
        menuIcon: @escaping (String) -> NSImage? = { _ in nil },
        updateState: AppUpdateDisplayState = .init(),
        onCheckUpdates: @escaping (Bool) -> Void = { _ in },
        onInstallUpdate: @escaping () -> Void = {}, onOpenInstalledApp: @escaping () -> Void = {},
        onDismissUpdate: @escaping () -> Void = {}, onCancelUpdate: @escaping () -> Void = {},
        onTopContentInsetChange: @escaping (CGFloat) -> Void = { _ in }
    ) {
        _store = ObservedObject(wrappedValue: tokenUsageStore)
        self.updateState = updateState; self.onCheckUpdates = onCheckUpdates
        self.onOpenInstalledApp = onOpenInstalledApp
        self.onInstallUpdate = onInstallUpdate; self.onDismissUpdate = onDismissUpdate; self.onCancelUpdate = onCancelUpdate
        self.sprite = sprite
        self.menuIcon = menuIcon
        self.spriteMetrics = spriteMetrics
        self.onTopContentInsetChange = onTopContentInsetChange
        #if DEBUG
        previewsMachineTypes = CommandLine.arguments.contains("--preview-tm-types")
        #else
        previewsMachineTypes = false
        #endif
    }

    private var petSurface: some View {
        let hasPokemon = store.game.active != nil
        let surface = PetSurfaceMetrics.size(hasPokemon: hasPokemon, mini: usesMiniPet)
        let scaled = PetSurfaceMetrics.size(hasPokemon: hasPokemon, scale: petScale, mini: usesMiniPet)
        return ZStack(alignment: .center) {
            if let pet = store.game.active {
                desktopPet(pet, zoom: scaled.width / surface.width)
            } else {
                StarterInvitationView()
                    .onAppear { onTopContentInsetChange(0) }
            }
        }
        .frame(width: surface.width, height: surface.height)
        .scaleEffect(scaled.width / surface.width, anchor: .topLeading)
        .frame(width: scaled.width, height: scaled.height, alignment: .topLeading)
        .contentShape(Rectangle())

        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(petAccessibilityLabel)
        .accessibilityAction { toggleStatusByUser() }
        .contextMenu {
            if hasPokemon {
                Toggle(L10n.t("미니 펫"), isOn: $usesMiniPet)
                Toggle(L10n.t("이름 표시"), isOn: $showsPetName)
                Toggle(L10n.t("경험치 표시"), isOn: $showsPetExperience)
                Divider()
            }
            Button(L10n.t("종료")) { NSApp.terminate(nil) }
        }
        .gesture(
            DragGesture(minimumDistance: 5)
                .exclusively(before: TapGesture().onEnded { toggleStatusByUser() })
        )
        .pixelGamePanel(isPresented: $showsStatus, dualScreen: (usesBattleCanvas || usesStorageCanvas) && !showsConnectionPanel && !updateState.visible && !updateState.blocksGameplay) {
            Group {
                if updateState.visible || updateState.blocksGameplay {
                    HGSSAppUpdateView(state: updateState, onInstall: onInstallUpdate, onRetry: { onCheckUpdates(true) },
                                      onLater: onDismissUpdate, onCancel: onCancelUpdate, onOpenInstalled: onOpenInstalledApp)
                } else if !versionNoticeLines.isEmpty, !usesBattleCanvas {
                    HGSSVersionNoticeView(version: HGSSVersionNoticeView.currentVersion, lines: versionNoticeLines) {
                        lastSeenAppVersion = HGSSVersionNoticeView.currentVersion
                        versionNoticeLines = []
                    }
                } else if showsConnectionPanel {
                    connectionPanel
                } else if destination == .party, !showsMainMenu, store.game.pokemon.isEmpty, !startsNewAdventure {
                    adventureEntry
                } else if destination == .party, !showsMainMenu, let pokemon = store.firstPokemonGuide {
                    firstPokemonGuide(pokemon)
                } else {
                    statusContent
                        .disabled(store.gameCommandInFlight || store.accountOperationInFlight)
                }
            }
            .frame(width: 512, height: (usesBattleCanvas || usesStorageCanvas) && !showsConnectionPanel && !updateState.visible && !updateState.blocksGameplay ? 768 : 384)
            .overlay { namingOverlay }
            // Rebuild the panel in the new language; navigation state above this view is kept.
            .id(LanguagePreference(storedValue: languagePreference).resolved())
        }
    }

    private var battleObservedSurface: some View {
        petSurface
        .onAppear {
            if previewsMachineTypes && store.isLocalOnly {
                bagCategory = .technicalMachines
                destination = .bag
                showsMainMenu = false
                showsStatus = true
                return
            }
            if store.game.active == nil { showsStatus = true }
            if store.game.pokemon.isEmpty { openStarterSelection() }
            if !store.localBattleSteps.isEmpty {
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
            do { try await Task.sleep(for: PetViewTiming.battleStallTimeout) } catch { return }
            store.recordDisplay(.battleStalled)
        }
        .onChange(of: store.connectionIssue) { _, issue in
            if issue != nil { showsConnectionPanel = true; showsStatus = true }
        }
        .onChange(of: store.connectionPhase) { previous, phase in
            if showsStatus, phase.needsAttention, previous != phase { showsConnectionPanel = true }
        }
        .onChange(of: store.localBattleSteps.isEmpty) { _, empty in
            if !empty { battleMenu = "main"; battleCursor = 0; entranceFrame = nil; gymLeaderFrame = nil }
        }
        .onChange(of: dueEvolutionID, initial: true) { _, id in
            if let id { startEvolution(id) }
        }
        .onChange(of: hasBattleActivity) { _, active in
            if active { holdsBattleCanvas = true }
            else if returnsToMenuAfterRun { returnsToMenuAfterRun = false; openMainMenu() }
        }
        .onChange(of: localBattleReadyToReturnToMenu) { _, ready in
            if ready, destination == .battle, !showsMainMenu { openMainMenu() }
        }
        .onChange(of: store.gameCommandInFlight) { _, _ in resolveRunResult() }
        .onChange(of: store.game.earnedGymBadges.count) { previous, count in
            if count > previous { awardedBadge = store.game.earnedGymBadges.last?.badge }
        }
        .onChange(of: destination) { _, current in
            if current != .battle { holdsBattleCanvas = false; awardedBadge = nil }
            closePartyFlow()
        }
        .onChange(of: showsMainMenu) { _, shown in
            if shown { holdsBattleCanvas = false; awardedBadge = nil; closePartyFlow() }
        }
        .task(id: "\(store.localBattleSteps.first?.id.uuidString ?? "none")-\(evolutionHoldsBattleDialogue)") { await playLocalDamage() }
        .task(id: battlePlaybackKey) { await playBattlePresentation() }
        .task(id: battleEntranceKey) { await playBattleEntrance() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in battleSurfaceAvailable = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in battleSurfaceAvailable = true }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in battleSurfaceAvailable = false }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in battleSurfaceAvailable = true }
    }

    public var body: some View {
        battleObservedSurface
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
        .onAppear { if let route = store.notificationRoute { applyNotificationRoute(route) } }
        .onAppear { evaluateVersionNotice() }
        .onChange(of: store.notificationMessage) { _, message in
            if message != nil { showsStatus = true; showsMainMenu = false; destination = .account; showsBattleInvitations = false }
        }
        .onChange(of: store.notificationRoute) { _, route in
            if let route { applyNotificationRoute(route) }
        }
        .onChange(of: updateState.blocksGameplay) { _, blocked in
            if !blocked, let route = store.notificationRoute { applyNotificationRoute(route) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await store.refreshNotificationPermission(request: false) }
        }
        .onChange(of: showsStatus) { _, visible in
            if visible { onCheckUpdates(false) }
            if visible, selectedPartyID == nil { selectedPartyID = store.game.activeID }
            if !visible {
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

    private var evolutionAlert: some View {
        Text(L10n.t("오잉..?"))
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .fixedSize()
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(.black, lineWidth: 2) }
            .shadow(color: .black.opacity(0.35), radius: 0, x: 2, y: 2)
            .accessibilityLabel(L10n.t("진화할 수 있습니다"))
    }

    private var petAccessibilityLabel: String {
        guard let pet = store.game.active else { return L10n.t("가방을 열어 첫 포켓몬 고르기") }
        let displayName = PokemonDisplayName.name(of: pet)
        if pet.hp == 0 { return L10n.t("{displayName}, 기절", ["displayName": displayName]) }
        return store.isAgentActive ? L10n.t("AI와 함께 작업 중인 {displayName}", ["displayName": displayName]) : displayName
    }

    private var encounterAlert: some View {
        HGSSFieldExclamation()
            .accessibilityLabel(L10n.t("야생 포켓몬이 나타났습니다"))
    }

    @ViewBuilder
    private func spriteView(_ name: String, size: CGFloat, maxWidth: CGFloat? = nil) -> some View {
        if let image = sprite(name) {
            let width = maxWidth ?? size
            let scale = spriteScale(name, width: width, height: size)
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: width, height: size)
                .scaleEffect(scale)
        } else {
            Text(String(name.prefix(1)))
                .font(.system(size: 36, weight: .black))
                .frame(width: maxWidth ?? size, height: size)
        }
    }

    private func spriteScale(_ name: String, width: CGFloat, height: CGFloat) -> CGFloat {
        EvolutionSpriteSizing.scale(for: name, canvas: CGSize(width: width, height: height)) {
            spriteMetrics($0) ?? sprite($0).map {
                SpriteDisplayMetrics(size: $0.size, opaquePixels: Int($0.size.width * $0.size.height))
            }
        }
    }

    private func desktopPet(_ pet: GamePokemon, zoom: CGFloat) -> some View {
        let icon = usesMiniPet ? menuIcon(pet.name) : nil
        let regular = sprite(pet.name)
        let image = icon ?? regular
        let canvas = PetSurfaceMetrics.canvas(mini: usesMiniPet)
        let standardCanvas = PetSurfaceMetrics.spriteCanvas
        let standardScale = spriteScale(pet.name, width: standardCanvas.width, height: standardCanvas.height)
        let scale: CGFloat
        if let icon, let regular {
            let original = DesktopPetLayout.visibleSize(regular, canvas: standardCanvas, scale: standardScale)
            let miniature = DesktopPetLayout.visibleSize(icon, canvas: canvas, scale: 1)
            scale = DesktopPetLayout.halfSizeScale(original: original, icon: miniature)
        } else {
            scale = icon == nil ? standardScale : 1
        }
        let layout = DesktopPetLayout(mini: usesMiniPet, imageSize: image?.size ?? .zero, imageScale: scale,
            footRow: image.map(HGSSBattleSpriteStore.footRow) ?? 0,
            nameplateHeight: PetNameplate.height(showsName: showsPetName, showsExperience: showsPetExperience))
        let effectScale: CGFloat = usesMiniPet ? 0.5 : 1
        let effectY = PetSurfaceMetrics.alertHeadroom / 2
        let columns = image.map(HGSSBattleSpriteStore.columnTops) ?? []
        let evolution = pet.hp > 0 && pet.progression.pendingEvolution != nil && !awaitsLevelUpDialogue(pet.id)
            ? layout.evolutionAnchor(columnTops: columns) : nil
        let encounter = pet.hp > 0 && evolution == nil && store.game.pendingEncounter != nil
            ? layout.encounterOrigin(columnTops: columns, bodyColumns: image.map(HGSSBattleSpriteStore.encounterBodyColumns) ?? [])
            : nil
        let topInset = layout.topContentInset(columnTops: columns, alertTop: evolution?.y ?? encounter?.y, zoom: zoom)
        return ZStack {
            if showsPetCompletionEffect, pet.hp > 0 {
                Circle().fill(.white.opacity(0.85))
                    .frame(width: 76, height: 76).blur(radius: 6)
                    .scaleEffect(effectScale).offset(y: effectY)
                Circle().stroke(.white, lineWidth: 4)
                    .frame(width: 60, height: 60)
                    .scaleEffect(effectScale * (completionBurst ? 1.5 : 0.4))
                    .opacity(completionBurst ? 0 : 1).offset(y: effectY)
            }
            desktopPetSprite(pet, image: image, layout: layout)
            PetNameplate(pokemon: pet, showsName: showsPetName, showsExperience: showsPetExperience)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .offset(y: layout.nameplate.top)
            if showsPetCompletionEffect, pet.hp > 0 {
                Image(systemName: "sparkles")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .mint, radius: 4)
                    .scaleEffect(effectScale)
                    .offset(x: 32 * effectScale, y: effectY - 32 * effectScale)
            }
            if let anchor = evolution {
                evolutionAlert
                    .scaleEffect(layout.evolutionAlertScale, anchor: .topTrailing)
                    .frame(width: anchor.x, alignment: .trailing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(y: anchor.y)
            } else if let origin = encounter {
                encounterAlert
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .onChange(of: topInset, initial: true) { _, value in onTopContentInsetChange(value) }
    }

    private func desktopPetSprite(_ pet: GamePokemon, image: NSImage?, layout: DesktopPetLayout) -> some View {
        let name = pet.name
        let fainted = pet.hp == 0
        let dancing = !fainted && store.isAgentActive && !reduceMotion
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !dancing)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.36) / 0.36
            let bounce = dancing ? (1 - cos(phase * 2 * .pi)) / 2 : 0
            Group {
                if let image {
                    Image(nsImage: image)
                        .interpolation(.none).resizable().scaledToFit()
                        .frame(width: layout.canvas.width, height: layout.canvas.height)
                        .scaleEffect(layout.imageScale)
                } else {
                    Text(String(name.prefix(1)))
                }
            }
            .frame(width: layout.canvas.width, height: layout.canvas.height)
            .saturation(fainted ? 0 : 1)
            .opacity(fainted ? 0.55 : 1)
            .offset(y: layout.spriteOffset - bounce * (layout.mini ? 3 : 6))
            .rotationEffect(.degrees(bounce * 4))
            .overlay(alignment: .bottomLeading) {
                if fainted { HGSSStatusBadge(status: nil, fainted: true).padding(.leading, 6) }
            }
            .transaction { $0.animation = nil }
        }
    }

    private var menuAttention: MainMenuAttention {
        MainMenuAttention(game: store.game, steps: store.localBattleSteps,
            hasRemoteBattle: store.pvpBattle != nil || store.battlePresentation != nil,
            canPresentMoveLearning: store.canPresentMoveLearning)
    }

    private func menuNotices(_ item: PopoverDestination) -> [String] {
        switch item {
        case .battle: return menuAttention.battleBadge.map { [$0] } ?? []
        case .party: return menuAttention.pokemonBadges
        default: return []
        }
    }

    private var popoverPrompt: String {
        if showsMainMenu { return menuAttention.prompt }
        if selectedRecoveryItem != nil { return store.recoveryMessage ?? L10n.t("어느 포켓몬에게 사용할까요?") }
        switch destination {
        case .party:
            if showsPartySummary { return L10n.t("포켓몬의 상태를 확인해 주세요.") }
            if partySwapSourceID != nil { return L10n.t("어디로 이동할까요?") }
            if let notice = menuAttention.learningAfterBattle { return notice }
            if let id = partyMenuID, let pokemon = store.game.pokemon.first(where: { $0.id == id }) {
                return L10n.t("{pokemon|을/를} 어떻게 할까요?", ["pokemon": PokemonDisplayName.name(of: pokemon)])
            }
            return L10n.t("포켓몬을 선택해 주세요.")
        case .store: return L10n.t("어떤 도구를 구입할까요?")
        case .bag: return L10n.t("사용할 도구를 선택해 주세요.")
        case .battle: return L10n.t("다음 행동을 선택해 주세요.")
        case .badges: return L10n.t("배지를 모아 보세요.")
        case .account: return store.isLocalOnly ? L10n.t("모험을 안전하게 보관하세요.") : L10n.t("연결 상태를 확인해 주세요.")
        case .storage: return store.isLocalOnly ? L10n.t("포켓몬을 선택해 주세요.") : L10n.t("PC 보관함은 로컬 모험에서 쓸 수 있어요.")
        }
    }

    private var usesItemCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && (destination == .bag || destination == .store)
    }

    private var usesStarterCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && store.game.pokemon.isEmpty
    }

    private var usesPartyCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && !showsPartySummary && !store.game.pokemon.isEmpty
    }

    private var usesSummaryCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && showsPartySummary
    }

    private var usesStorageCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .storage && store.isLocalOnly
    }

    private var usesBattleCanvas: Bool {
        !showsMainMenu && destination == .battle && evolutionPlayback == nil
        && (hasBattleActivity || holdsBattleCanvas || nicknameOfferPokemon != nil)
    }

    private var isBattleInProgress: Bool {
        !store.localBattleSteps.isEmpty || store.game.battle != nil || store.pvpBattle != nil || store.battlePresentation != nil
    }

    private var hasBattleActivity: Bool {
        !store.localBattleSteps.isEmpty || store.pvpBattle != nil || battleFrame != nil || store.battlePresentation != nil || store.game.battle != nil || store.game.pendingEncounter != nil
    }

    private var localBattleReadyToReturnToMenu: Bool {
        store.isLocalOnly && !hasBattleActivity && awardedBadge == nil
            && nicknameOfferPokemon == nil && namingPokemonID == nil && evolutionPlayback == nil
    }

    private func menuTitle(_ destination: PopoverDestination) -> String {
        if store.isLocalOnly && destination == .account { return L10n.t("저장·설정") }
        if store.isLocalOnly && destination == .battle { return L10n.t("배틀") }
        return destination.title
    }

    private var statusContent: some View {
        VStack(spacing: usesItemCanvas || usesBattleCanvas || usesStarterCanvas || usesStorageCanvas ? 0 : 4) {
            if let evolutionPlayback {
                evolutionScene(evolutionPlayback)
            } else {
            if selectedRecoveryItem == nil && !usesItemCanvas && !usesPartyCanvas && !usesSummaryCanvas && !usesBattleCanvas && !usesStarterCanvas && !usesStorageCanvas {
            HStack {
                HGSSMenuHeading(title: menuTitle(showsMainMenu ? PopoverDestination.allCases[menuCursor] : destination),
                                icon: showsMainMenu ? PopoverDestination.allCases[menuCursor].icon : destination.icon)
                Spacer()
                if !showsMainMenu {
                    Button(L10n.t("메뉴")) { showsMainMenu = true }
                        .buttonStyle(HGSSButtonStyle(minimumHeight: HGSS.Metrics.menuButtonHeight))
                }
            }
            .padding(.horizontal, 6)
            }
            if showsMainMenu {
              LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(PopoverDestination.allCases) { item in
                    Button {
                        bagRecoveryOnly = false
                        navigate(to: item)
                    } label: {
                        HGSSMenuButtonLabel(title: menuTitle(item), icon: item.icon, notices: menuNotices(item))
                        .pixelPanel(fill: PopoverDestination.allCases[menuCursor] == item ? HGSS.darkGreen : HGSS.menuGreen, lineWidth: 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white)
                    .onHover { hovering in
                        if hovering { menuCursor = PopoverDestination.allCases.firstIndex(of: item) ?? 0 }
                    }
                }
              }
              .padding(12)
              Spacer(minLength: 0)
            } else if let item = selectedRecoveryItem, !usesBattleCanvas {
                if item.category == .technicalMachines {
                    MachineTeachingPanel(item: item, party: store.game.pokemon,
                        canUse: store.game.inventory.quantity(of: item) > 0 && store.game.battle == nil && store.canPresentMoveLearning,
                        icon: { AnyView(menuIconView($0.name, size: 32)) }, onBack: { selectedRecoveryItem = nil },
                        onTeach: { store.teachMachine(item, pokemonID: $0, replacing: $1) })
                } else {
                    recoverySelection(item).frame(width: 512, height: 384)
                }
            } else if usesStorageCanvas {
                storageContent
            } else if usesSummaryCanvas {
                partyContent
            } else if usesStarterCanvas {
                starterSelection
            } else if usesItemCanvas || usesBattleCanvas {
                Group {
                    if usesBattleCanvas { battleContent }
                    else if destination == .bag { bagContent } else { storeContent }
                }
                .overlay(alignment: .topTrailing) {
                    if !usesBattleCanvas {
                        // Fixed slot: centred on the bag's pocket-icon row and flush with the item grid's right edge.
                        Button(L10n.t("메뉴")) { showsMainMenu = true }
                            .buttonStyle(HGSSButtonStyle(minimumHeight: HGSS.Metrics.menuButtonHeight))
                            .frame(height: HGSS.Metrics.itemHeader)
                            .padding(HGSS.Metrics.inset)
                    }
                }
            } else {
            ScrollView {
                Group {
                    if let item = selectedRecoveryItem {
                        recoverySelection(item)
                    } else {
                        switch destination {
                        case .party: partyContent
                        case .battle: battleContent
                        case .bag: bagContent
                        case .store: storeContent
                        case .badges: badgeCaseContent
                        case .storage: Text(popoverPrompt).padding(12)
                        case .account:
                            if showsBattleInvitations {
                                BattleInvitationPanel(owner: store.invitationOwnerID, invitations: store.battleInvitations,
                                    busy: store.invitationBusy, message: store.invitationMessage,
                                    onSend: { id in Task { await store.sendBattleInvitation(to: id) } },
                                    onRespond: { id, status in Task { await store.respondBattleInvitation(id, status: status) } },
                                    onRefresh: { Task { await store.refreshBattleInvitations(force: true) } },
                                    onBack: { showsBattleInvitations = false })
                                if store.pvpBattle != nil {
                                    Button(L10n.t("통신대전으로")) { destination = .battle; showsBattleInvitations = false }
                                }
                            } else { accountContent }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            }
            if selectedRecoveryItem == nil && !usesItemCanvas && !usesSummaryCanvas && !usesBattleCanvas && !usesStarterCanvas && !usesStorageCanvas {
            HGSSPromptBar(text: popoverPrompt, backSelected: usesPartyCanvas && partyBackSelected,
                buttonHeight: showsMainMenu ? HGSS.Metrics.menuButtonHeight : HGSS.Metrics.buttonHeight) {
                    if selectedRecoveryItem != nil { selectedRecoveryItem = nil }
                    else if showsPartySummary { showsPartySummary = false }
                    else if partyMenuID != nil || partySwapSourceID != nil { if !partySwapping { closePartyFlow() } }
                    else { showsMainMenu = true }
            }
            .padding(4)
            }
            }
        }
        .padding(evolutionPlayback != nil || selectedRecoveryItem != nil || usesItemCanvas || usesPartyCanvas || usesSummaryCanvas || usesBattleCanvas || usesStarterCanvas || usesStorageCanvas ? 0 : 4)
        .background(HGSS.aqua, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.slate, lineWidth: 2) }
        .font(HGSS.font(16))
        .buttonStyle(HGSSButtonStyle())
        .environment(\.colorScheme, .light)
        .overlay {
            if let message = routeMessage {
                VStack(spacing: 12) { Text(message).hgssDialogue(); Button(L10n.t("확인")) { routeMessage = nil } }
                    .padding(20).frame(width: 440).background(HGSS.paper)
            } else if let message = learnedMoveNotice.first {
                Button { learnedMoveNotice.removeFirst() } label: {
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HGSSBattleMessageBox(text: message, showsContinue: true).frame(width: 512, height: 96)
                    }.frame(width: 512, height: 384).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .gameKeyboard(priority: 80) { key in
                    if key == .confirm || key == .cancel || key == .back { learnedMoveNotice.removeFirst() }
                    return true
                }
            } else if let pet = learningPanelPokemon, let move = pet.learning?.pending.first {
                MoveLearningPanel(pokemon: pet, move: move,
                    onLearn: { id, slot in store.chooseLearnedMove(pokemonID: pet.id, moveID: id, replacing: slot) },
                    onLater: {
                        deferredLearningID = move.moveId
                        postEvolutionLearnerID = nil
                    }, feedback: store.isLocalOnly ? nil : store.battleFeedback, busy: store.gameCommandInFlight)
                .id("\(pet.id)-\(move.moveId ?? 0)")
                .onAppear { recordLearningShown(pokemonID: pet.id, move: move, surface: .party) }
            }
        }
        .gameKeyboard(handle: handleGameKey)
        .onExitCommand { _ = handleGameKey(.cancel) }
        .onChange(of: destination) { _, next in
            menuCursor = PopoverDestination.allCases.firstIndex(of: next) ?? 0
            selectedRecoveryItem = nil
            showsPartySummary = false
            battleCursor = 0
            if next == .party, selectedPartyID == nil { selectedPartyID = store.game.activeID }
        }
        .overlay {
            if showsGymForfeitConfirmation {
                VStack(spacing: 18) {
                    Text(L10n.t("관장전을 포기하시겠습니까?")).font(HGSS.font(22))
                    Text(L10n.t("배지는 지급되지 않습니다.")).font(HGSS.font(18))
                    HStack {
                        Button(L10n.t("계속 싸운다")) { showsGymForfeitConfirmation = false }.buttonStyle(HGSSButtonStyle(selected: confirmationCursor == 0))
                        Button(L10n.t("포기한다")) {
                            showsGymForfeitConfirmation = false
                            store.forfeitGym(); battleMenu = "main"; destination = .badges
                        }.buttonStyle(HGSSButtonStyle(selected: confirmationCursor == 1))
                    }
                }.padding(24).background(HGSS.paper)
                    .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                    .buttonStyle(HGSSButtonStyle())
                    .gameKeyboard(priority: 80) { key in
                        handleConfirmationKey(key, restore: false)
                    }
            } else if showsRestoreConfirmation {
                VStack(spacing: 18) {
                    Text(L10n.t("백업으로 모험을 복원할까요?"))
                        .font(HGSS.font(22))
                    Text(L10n.t("선택한 백업으로 교체합니다. 현재 모험은 직전 백업으로 보존됩니다."))
                        .font(HGSS.font(18)).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(L10n.t("취소")) { showsRestoreConfirmation = false }.buttonStyle(HGSSButtonStyle(selected: confirmationCursor == 0))
                        Button(L10n.t("파일 선택")) { showsRestoreConfirmation = false; store.importLocalSave() }.buttonStyle(HGSSButtonStyle(selected: confirmationCursor == 1))
                    }
                }.padding(24).frame(width: 440).background(HGSS.paper)
                    .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                    .buttonStyle(HGSSButtonStyle())
                    .gameKeyboard(priority: 80) { key in
                        handleConfirmationKey(key, restore: true)
                    }
            }
        }
        .confirmationDialog(
            rosterReleaseDialogTitle,
            isPresented: Binding(
                get: { rosterReleaseChoice != nil },
                set: { if !$0 { rosterReleaseChoice = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(rosterReleaseActionTitle, role: .destructive) {
                if let id = rosterReleaseChoice { store.resolveRosterRelease(releasing: id) }
                rosterReleaseChoice = nil
            }
            Button(L10n.t("취소"), role: .cancel) { rosterReleaseChoice = nil }
        }
    }

    private func recordLearningShown(pokemonID: UUID, move: GameMove, surface: AnalyticsSurface) {
        guard let moveID = move.moveId else { return }
        store.recordDisplay(.moveLearning(pokemonID: pokemonID, moveID: moveID, surface: surface))
    }

    /// Identifies a visible battle phase that advances without input; nil while waiting for the user.
    private var battleStallKey: String? {
        guard showsStatus, usesBattleCanvas,
              localPlaybackBusy || battleFrame != nil || entranceFrame != nil else { return nil }
        return store.localBattleSteps.first?.id.uuidString ?? "entrance"
    }

    private func toggleStatusByUser() {
        if !showsStatus {
            statusOpenedByUser = true
            showsMainMenu = true
            showsPartySummary = false
            selectedRecoveryItem = nil
            partyBackSelected = false
            bagRecoveryOnly = false
            if store.game.pokemon.isEmpty { openStarterSelection() }
            else if !store.localBattleSteps.isEmpty {
                destination = .battle
                showsMainMenu = false
            } else if waitingEvolutionID == nil, store.canPresentMoveLearning, menuAttention.learningTarget != nil {
                navigate(to: .party)
            }
        }
        showsStatus.toggle()
    }

    /// Without a Pokémon the panel opens on the starter briefcase, not the main menu. Local adventures
    /// skip the new/restore choice; the preserved online path still asks first.
    private func openStarterSelection() {
        showsMainMenu = false
        destination = .party
        if store.isLocalOnly { startsNewAdventure = true }
    }

    private var partyMenuOnLeft: Bool {
        (store.game.pokemon.firstIndex { $0.id == partyMenuID } ?? 0) % 2 == 1
    }

    private var partyMenuOptions: [HGSSPartyContextMenu.Option] {
        let target = store.game.pokemon.first { $0.id == partyMenuID }
        return HGSSPartyContextMenu.options(
            inBattle: store.game.battle != nil, isLocalOnly: store.isLocalOnly,
            canLead: target.map { $0.hp > 0 && $0.id != store.game.activeID } ?? false)
    }

    private func closePartyFlow() {
        guard !partySwapping else { return }
        partyMenuID = nil; partySwapSourceID = nil; partyMenuCursor = 0
    }

    /// A click or Enter on a slot: opens the context menu, or completes SWITCH when a source is chosen.
    private func selectPartySlot(_ id: UUID) {
        guard !partySwapping else { return }
        partyBackSelected = false
        selectedPartyID = id
        if let source = partySwapSourceID {
            partySwapSourceID = nil
            // Choosing the source again cancels without a swap, as in HGSS.
            if source != id { Task { await animatePartySwap(source, id) } }
        } else {
            partyMenuID = id; partyMenuCursor = 0
        }
    }

    private func choosePartyMenu(_ option: HGSSPartyContextMenu.Option) {
        guard let id = partyMenuID else { return }
        partyMenuID = nil; partyMenuCursor = 0
        switch option {
        case .summary: openPartySummary(id)
        case .lead: store.chooseActive(id)
        case .swap: partySwapSourceID = id
        case .nickname: namingPokemonID = id
        case .quit: break
        }
    }

    private func handlePartyFlowKey(_ key: GameKey) -> Bool {
        if partySwapping { return true }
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
        let members = Array(store.game.pokemon.prefix(store.rosterMaximumPokemonCount))
        let index = members.firstIndex { $0.id == selectedPartyID } ?? 0
        switch key {
        case .confirm: if members.indices.contains(index) { selectPartySlot(members[index].id) }
        case .cancel, .back: closePartyFlow()
        case .up, .down, .left, .right, .number:
            // Target selection skips the back button; HGSS moves only between occupied slots here.
            let next = GamePartyNavigation.move(key, index: index, count: members.count)
            if members.indices.contains(next) { selectedPartyID = members[next].id }
        default: return false
        }
        return true
    }

    /// HGSS `sub_0207FD6C`: both panels slide out in 16 steps of 8 DS pixels (left column left, right column right),
    /// trade contents, then slide back. Reduced motion swaps at once.
    private func animatePartySwap(_ source: UUID, _ target: UUID) async {
        guard let a = store.game.pokemon.firstIndex(where: { $0.id == source }),
              let b = store.game.pokemon.firstIndex(where: { $0.id == target }) else { return }
        guard !reduceMotion else { store.swapPokemon(source, target); return }
        partySwapping = true
        defer { partySwapping = false; partySwapOffsets = [:] }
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

    /// What the open panel currently shows, reported for first-display analytics.
    private var analyticsDisplays: [AnalyticsDisplay] {
        guard showsStatus, !showsMainMenu, !showsConnectionPanel, !updateState.visible, !updateState.blocksGameplay else { return [] }
        if isEvolving, let evolutionPlayback { return [.evolution(pokemonID: evolutionPlayback.pokemonID) ] }
        switch destination {
        case .party where selectedRecoveryItem == nil && store.firstPokemonGuide == nil:
            if showsPartySummary, let id = selectedPartyID { return [.pokemon([id], surface: .summary)] }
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

    private func navigate(to target: PopoverDestination) {
        if let surface = AnalyticsSurface(rawValue: target.rawValue) { store.recordDisplay(.panel(surface, byUser: true)) }
        if target == .party, let learner = menuAttention.learningTarget {
            deferredLearningID = nil
            notificationLearningTarget = learner.id
        }
        menuCursor = PopoverDestination.allCases.firstIndex(of: target) ?? 0
        selectedRecoveryItem = nil
        showsPartySummary = false
        partyBackSelected = false
        bagRecoveryOnly = false
        battleCursor = 0
        destination = target
        showsMainMenu = false
    }

    private func applyNotificationRoute(_ route: GameNotificationRoute) {
        showsStatus = true
        guard !updateState.blocksGameplay else { return }
        store.consumeNotificationRoute()
        showsMainMenu = false; selectedRecoveryItem = nil; routeMessage = nil
        notificationLearningTarget = nil
        if route.kind == .learning, store.localBattleSteps.contains(where: { $0.learningMove != nil }) {
            destination = .battle
            showsPartySummary = false
            return
        }
        switch route.kind {
        case .encounter:
            destination = .battle
            if store.game.pendingEncounter?.pokemon.id != route.targetId { routeMessage = L10n.t("이미 지나간 만남이에요. 현재 모험을 확인해 주세요.") }
        case .invitation:
            destination = .account; showsBattleInvitations = true
            if !store.battleInvitations.contains(where: { $0.id == route.targetId && $0.isPending() }) { routeMessage = L10n.t("이미 처리되었거나 만료된 도전장이에요.") }
        case .evolution:
            // The open menu plays the waiting evolution by itself (`dueEvolutionID`).
            showsMainMenu = true; showsPartySummary = false
            guard let pet = store.game.pokemon.first(where: { $0.id == route.targetId }) else { routeMessage = L10n.t("현재 파티에 없는 포켓몬이에요."); return }
            if pet.progression.pendingEvolution == nil { routeMessage = L10n.t("이미 처리된 진화 소식이에요.") }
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

    private func handleConfirmationKey(_ key: GameKey, restore: Bool) -> Bool {
        switch key {
        case .left, .up: confirmationCursor = 0
        case .right, .down: confirmationCursor = 1
        case .cancel, .back:
            showsRestoreConfirmation = false; showsGymForfeitConfirmation = false
        case .confirm:
            showsRestoreConfirmation = false; showsGymForfeitConfirmation = false
            if confirmationCursor == 1 {
                if restore { store.importLocalSave() }
                else { store.forfeitGym(); battleMenu = "main"; destination = .badges }
            }
        default: break
        }
        return true
    }

    private func showLearnedMoveNotice(previous: [GameMove]?, current: [GameMove]?, pokemonName: String? = nil) {
        guard store.localBattleSteps.isEmpty else { return }
        guard let previous, let current,
              let name = pokemonName ?? store.game.active.map({ PokemonDisplayName.name(of: $0) }) else { return }
        let previousNames = Set(previous.map(\.name))
        let added = current.filter { !previousNames.contains($0.name) }
        guard !added.isEmpty else { return }
        learnedMoveNotice = MoveLearningReceipt.messages(pokemon: name, previous: previous, current: current)
        showsStatus = true
    }

    private func handleGameKey(_ key: GameKey) -> Bool {
        if evolutionPlayback != nil {
            if key == .cancel { showsStatus = false; return true }
            if key == .confirm { evolutionConfirmSignal += 1; return true }
            return false
        }
        // Esc hides the panel during a battle; the battle itself stays where it is.
        if key == .cancel, usesBattleCanvas, isBattleInProgress {
            showsStatus = false
            return true
        }
        if destination == .battle, !store.localBattleSteps.isEmpty {
            let defeatDialogue = store.localBattleSteps.contains { $0.defeatStage != nil }
            if !localPlaybackBusy, key == .confirm || defeatDialogue && (key == .cancel || key == .back) {
                store.advanceLocalBattleDialogue()
            }
            return true
        }
        guard !store.gameCommandInFlight, !showsGymForfeitConfirmation else { return false }
        if routeMessage != nil {
            if key == .confirm || key == .cancel || key == .back { routeMessage = nil }
            if case .pocket = key { return false }
            return true
        }
        if rosterReleaseChoice != nil {
            if key == .cancel || key == .back { rosterReleaseChoice = nil; return true }
            return false // Native confirmation keeps its own keyboard/focus semantics.
        }
        if case .destination(let index) = key, PopoverDestination.allCases.indices.contains(index) {
            navigate(to: PopoverDestination.allCases[index])
            return true
        }
        if key == .menu { menuCursor = PopoverDestination.allCases.firstIndex(of: destination) ?? 0; showsMainMenu = true; return true }
        if destination == .party, !showsMainMenu, !showsPartySummary, selectedRecoveryItem == nil,
           partySwapping || partyMenuID != nil || partySwapSourceID != nil {
            return handlePartyFlowKey(key)
        }
        if key == .cancel || key == .back {
            if showsMainMenu { showsStatus = false }
            else if selectedRecoveryItem != nil { selectedRecoveryItem = nil }
            else if showsPartySummary { showsPartySummary = false }
            else if destination == .battle && battleMenu != "main" { battleMenu = "main"; battleCursor = 0 }
            else { showsMainMenu = true; menuCursor = PopoverDestination.allCases.firstIndex(of: destination) ?? 0 }
            return true
        }
        if showsMainMenu {
            if key == .confirm {
                navigate(to: PopoverDestination.allCases[menuCursor])
            } else {
                switch key {
                case .up, .down, .left, .right, .number:
                    menuCursor = GameGridNavigation.move(key, index: menuCursor, count: PopoverDestination.allCases.count)
                default: return false
                }
            }
            return true
        }
        guard selectedRecoveryItem == nil, !showsPartySummary else { return false }
        if destination == .party {
            let members = Array(store.game.pokemon.prefix(store.rosterMaximumPokemonCount))
            if members.isEmpty {
                return false // StarterBriefcaseView owns exploration and deliberate confirmation.
            } else {
                let index = members.firstIndex { $0.id == selectedPartyID } ?? 0
                if key == .confirm {
                    if partyBackSelected { showsMainMenu = true; partyBackSelected = false }
                    else { selectPartySlot(members[index].id) }
                } else {
                    switch key {
                    case .up, .down, .left, .right, .number:
                        let next = GamePartyNavigation.move(key, index: partyBackSelected ? members.count : index, count: members.count)
                        partyBackSelected = next == members.count
                        if !partyBackSelected { selectedPartyID = members[next].id }
                    default: return false
                    }
                }
            }
            return true
        }
        if destination == .battle, (isGymBattle || store.isLocalOnly),
           battleMenu == "party" || store.game.battle?.awaitsPlayerSwitch == true {
            guard !isBattlePlaying else { return true }
            let members = store.game.pokemon
            let selectable = members.indices.filter { members[$0].hp > 0 && members[$0].id != store.game.activeID }
            guard let first = selectable.first else { return true }
            if !selectable.contains(battleCursor) { battleCursor = first }
            if key == .confirm {
                switchBattlePokemon(to: members[battleCursor].id)
            } else {
                switch key {
                case .up, .down, .left, .right, .number:
                    battleCursor = GameGridNavigation.move(key, index: battleCursor, count: members.count, selectable: selectable)
                default: return false
                }
            }
            return true
        }
        if destination == .battle, let pet = store.game.active {
            guard !isBattlePlaying else { return true }
            if store.game.pendingEncounter == nil, store.game.battle == nil, key == .confirm {
                showsMainMenu = true
                return true
            }
            guard store.game.pendingEncounter != nil || store.game.battle != nil else { return false }
            if key == .confirm { activateBattleSelection(pet) }
            else {
                switch key {
                case .up, .down, .left, .right, .number:
                    if battleMenu == "main", store.game.pendingEncounter == nil, !store.battleControlledElsewhere {
                        let current = selectedBattleSlot(pet)
                        let next: Int
                        switch key {
                        case .left: next = current == 3 ? 2 : current == 2 ? 1 : current
                        case .right: next = current == 1 ? 2 : current == 2 ? 3 : current
                        case .up: next = 0
                        case .down: next = current == 0 ? 2 : current
                        default: next = GameGridNavigation.move(key, index: current, count: 4)
                        }
                        let enabled = enabledBattleSlots(pet)
                        if enabled.contains(next) { battleCursor = next }
                        else if key == .left || key == .right {
                            let lower = enabled.filter { $0 > 0 }
                            battleCursor = GameListNavigation.move(key, index: current, selectable: lower)
                        } else if key == .down, let lower = enabled.first(where: { $0 > 0 }) {
                            battleCursor = lower
                        }
                    } else {
                        battleCursor = GameGridNavigation.move(key, index: selectedBattleSlot(pet), count: battleOptionCount(pet),
                                                               selectable: enabledBattleSlots(pet))
                    }
                default: return false
                }
            }
            return true
        }
        return false
    }

    private func battleAvailableMoves(_ pet: GamePokemon) -> [GameMove] {
        guard store.isLocalOnly, let battle = store.game.battle else { return pet.moves }
        return LocalBattleMoveAvailability.moves(pokemon:pet,opponent:battle.wild,
            conditions:battle.playerConditions ?? [:],opponentConditions:battle.opponentConditions ?? [:])
    }

    private func canUseBattleStruggle(_ pet: GamePokemon) -> Bool {
        (store.isLocalOnly || isGymBattle) ? GymMoveEligibility.canUseStruggle(battleAvailableMoves(pet)) : battleAvailableMoves(pet).allSatisfy { $0.pp == 0 }
    }

    private func battleOptionCount(_ pet: GamePokemon) -> Int {
        if store.battleControlledElsewhere { return 1 }
        if store.game.pendingEncounter != nil { return 2 }
        return battleMenu == "moves" ? battleAvailableMoves(pet).count + (canUseBattleStruggle(pet) ? 2 : 1) : 4
    }

    private func enabledBattleSlots(_ pet: GamePokemon) -> [Int] {
        if store.battleControlledElsewhere { return [0] }
        if store.game.pendingEncounter != nil { return [0, 1] }
        if battleMenu == "moves" {
            var slots = battleAvailableMoves(pet).indices.filter { pet.hp > 0 && battleAvailableMoves(pet)[$0].pp > 0 && (isGymBattle ? GymMoveEligibility.isExecutable(battleAvailableMoves(pet)[$0]) : battleAvailableMoves(pet)[$0].supported != false) }
            if canUseBattleStruggle(pet), pet.hp > 0 { slots.append(battleAvailableMoves(pet).count) }
            slots.append(battleOptionCount(pet) - 1) // Returning never executes a move.
            return slots
        }
        var enabled = pet.hp > 0 ? [0, 1, 3] : [1, 3]
        if store.isLocalOnly || isGymBattle || store.game.activitySyncVersion == 1 { enabled.append(2) }
        return enabled.sorted()
    }

    private func selectedBattleSlot(_ pet: GamePokemon) -> Int {
        let enabled = enabledBattleSlots(pet)
        return enabled.contains(battleCursor) ? battleCursor : enabled.first ?? 0
    }

    private var canSubmitBattleInput: Bool {
        destination == .battle && !showsMainMenu && !isBattlePlaying && !store.gameCommandInFlight
            && !store.battleControlledElsewhere && store.game.battle != nil
    }

    private func selectBattleFight(_ pet: GamePokemon) {
        guard canSubmitBattleInput, battleMenu == "main", store.game.activeID == pet.id,
              store.game.battle?.awaitsPlayerSwitch != true else { return }
        if store.isLocalOnly, let action = LocalBattleFightPolicy.forcedAction(player: pet, battle: store.game.battle) {
            battleMenu = "main"; battleCursor = 0
            switch action {
            case let .move(slot): store.useMove(at: slot)
            case .recharge: store.useMove(at: -1)
            }
        } else {
            battleMenu = "moves"; battleCursor = lastBattleMove[pet.id] ?? 0
        }
    }

    private func useBattleMove(_ pet: GamePokemon, at slot: Int) {
        guard canSubmitBattleInput, battleMenu == "moves", store.game.activeID == pet.id,
              store.game.battle?.awaitsPlayerSwitch != true else { return }
        if slot >= 0 { lastBattleMove[pet.id] = slot }
        store.useMove(at: slot)
    }

    private func switchBattlePokemon(to id: UUID) {
        guard canSubmitBattleInput, battleMenu == "party" || store.game.battle?.awaitsPlayerSwitch == true else { return }
        store.switchGym(to: id)
        battleMenu = "main"
        battleCursor = 0
    }

    private func runFromWildBattle() {
        awaitsRunResult = !store.isLocalOnly
        store.runAway()
        resolveRunResult()
    }

    /// A rejected run leaves the battle or encounter in place; only a completed run returns to the menu.
    private func resolveRunResult() {
        guard awaitsRunResult, !store.gameCommandInFlight else { return }
        awaitsRunResult = false
        guard store.game.battle == nil, store.game.pendingEncounter == nil else { return }
        if hasBattleActivity { returnsToMenuAfterRun = true } else { openMainMenu() }
    }

    private func openMainMenu() {
        menuCursor = PopoverDestination.allCases.firstIndex(of: destination) ?? 0
        showsMainMenu = true
    }

    private func activateBattleSelection(_ pet: GamePokemon) {
        guard !isBattlePlaying, !store.gameCommandInFlight else { return }
        if store.battleControlledElsewhere { store.takeBattleControl(); return }
        let index = selectedBattleSlot(pet)
        if store.game.pendingEncounter != nil {
            if index == 0 { battleMenu = "main"; store.startBattle() } else { runFromWildBattle() }
        } else if battleMenu == "moves" {
            if index < battleAvailableMoves(pet).count { useBattleMove(pet, at: index) }
            else if index == battleOptionCount(pet) - 1 { battleMenu = "main"; battleCursor = 0 }
            else { useBattleMove(pet, at: -1) }
        } else {
            switch index {
            case 0: selectBattleFight(pet)
            case 1: battleMenu = "bag"
            case 2:
                if isGymBattle { confirmationCursor = 0; showsGymForfeitConfirmation = true }
                else if store.isLocalOnly || store.game.activitySyncVersion == 1 { runFromWildBattle() }
            case 3:
                if isGymBattle || store.isLocalOnly { battleMenu = "party"; battleCursor = 0 } else { destination = .party }
            default: break
            }
        }
    }

    private var partyContent: some View {
      Group {
        if showsPartySummary, let selected = store.game.pokemon.first(where: { $0.id == selectedPartyID }) {
            PartyPokemonSummaryView(pokemon: selected, sprite: HGSSBattleSpriteStore.image(name: selected.name, back: false) ?? sprite(selected.name),
                isActive: selected.id == store.game.activeID,
                onBack: { showsPartySummary = false },
                onHeal: { bagRecoveryOnly = true; destination = .bag },
                onChooseActive: { store.chooseActive(selected.id) },
                canChooseActive: selected.hp > 0 && store.game.battle == nil,
                onLearn: store.canPresentMoveLearning ? { moveID, slot in store.chooseLearnedMove(pokemonID: selected.id, moveID: moveID, replacing: slot) } : nil,
                learningFeedback: store.isLocalOnly ? nil : store.battleFeedback, learningBusy: store.gameCommandInFlight,
                onLearningShown: { move in recordLearningShown(pokemonID: selected.id, move: move, surface: .summary) },
                party: store.game.pokemon, menuIcon: menuIcon, onSelectPokemon: { selectedPartyID = $0 })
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
        } else {
            HGSSPartyArtwork(name: "party-empty")
                .frame(width: HGSS.ds(128), height: HGSS.ds(48))
                .accessibilityLabel(L10n.t("빈 포켓몬 슬롯"))
        }
    }

    private func partyCard(_ pokemon: GamePokemon, isSelected: Bool, isLead: Bool, isSwapSource: Bool = false) -> some View {
        HGSSPartyCard(pokemon: pokemon, isSelected: isSelected, isActive: pokemon.id == store.game.activeID, isLead: isLead,
                      isSwapSource: isSwapSource) {
            menuIconView(pokemon.name, size: 64)
        }
    }

    private func menuIconView(_ name: String, size: CGFloat = 64) -> some View {
        Group {
            if let image = menuIcon(name) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            } else {
                Image(systemName: "questionmark.circle")
            }
        }.frame(width: size, height: size).accessibilityLabel(PokemonDisplayName.name(for: name))
    }

    private var starterSelection: some View {
        StarterBriefcaseView(initialState: starterCandidate,
            onCandidateChange: { starterCandidate.move(to: $0) }) { species in
            guard store.canChooseStarter, store.game.pokemon.isEmpty, !store.gameCommandInFlight,
                  !store.accountOperationInFlight, !updateState.blocksGameplay else { return false }
            Task { await store.prepareStarter(species) }
            return true
        }
    }

    @ViewBuilder private var adventureEntry: some View {
        if store.isLocalOnly {
            AdventureChoicePanel(title: L10n.t("모험을 시작할까요?"), message: L10n.t("함께 모험할 첫 포켓몬을 골라 주세요."),
                actions: [.init(id: "new", title: L10n.t("새 모험"), enabled: store.canChooseStarter) { startsNewAdventure = true },
                          // Manual backup UI is reserved for a later release.
                          // .init(id: "backup", title: "백업 불러오기") { confirmationCursor = 0; showsRestoreConfirmation = true },
                          .init(id: "dismiss", title: L10n.t("나중에")) { showsStatus = false }])
        } else {
        // Online onboarding is retained but hidden in local v0.1.0.
        AdventureChoicePanel(title: L10n.t("모험을 시작할까요?"),
            message: L10n.t("처음이라면 새 모험을 시작하세요.\n다른 Mac의 모험은 GitHub 계정으로 불러올 수 있어요."),
            detail: restoreAttempted || store.connectionPhase.needsAttention ? store.syncStatus : nil,
            busy: store.accountOperationInFlight,
            actions: [
                .init(id: "new", title: L10n.t("새 모험"), enabled: store.canChooseStarter) { startsNewAdventure = true },
                .init(id: "restore", title: L10n.t("기존 모험 불러오기")) {
                    if store.hasSyncConflict { navigate(to: .account); return }
                    Task {
                        await store.restoreAdventure()
                        restoreAttempted = true
                        if store.hasSyncConflict { navigate(to: .account) }
                    }
                },
                .init(id: "dismiss", title: L10n.t("나중에")) { showsStatus = false }
            ])
        }
    }

    @ViewBuilder private func firstPokemonGuide(_ species: String) -> some View {
        if store.isLocalOnly {
            AdventureChoicePanel(title: L10n.t("{pokemon|을/를} 선택했어요!", ["pokemon": PokemonDisplayName.name(for: species)]),
                message: L10n.t("Claude Code·Codex의 로컬 토큰으로 성장해요.\nClaude·ChatGPT 앱 활동도 성장에 반영해요. 대화 내용이나 앱의 토큰은 수집하지 않아요."),
                pokemon: species, actions: [.init(id: "start", title: L10n.t("모험 시작")) { store.dismissFirstPokemonGuide() }])
        } else {
        AdventureChoicePanel(title: L10n.t("{pokemon|을/를} 선택했어요!", ["pokemon": PokemonDisplayName.name(for: species)]),
            message: L10n.t("Claude Code나 Codex 작업이 확인되면 펫이 춤춰요.\n그 작업에서 사용한 토큰으로 경험치가 쌓여요."),
            detail: store.connectionPhase.title + (store.isSignedIn ? L10n.t(" · AI 작업을 시작해 보세요.") : L10n.t(" · 로그인하면 온라인 모험을 이어갈 수 있어요.")),
            pokemon: species, busy: store.accountOperationInFlight,
            actions: [
                .init(id: "connect", title: store.isSignedIn ? L10n.t("연결 상태 확인") : L10n.t("GitHub 연결하기")) {
                    if store.isSignedIn { showsConnectionPanel = true }
                    else { Task { await store.signInAndSync() } }
                },
                .init(id: "dismiss", title: store.isSignedIn ? L10n.t("모험 시작") : L10n.t("나중에")) { store.dismissFirstPokemonGuide() }
            ])
        }
    }

    @ViewBuilder private var connectionPanel: some View {
        if store.isLocalOnly {
            AdventureChoicePanel(title: L10n.t("로컬 저장"), message: store.connectionIssue ?? L10n.t("이 Mac에 모험을 저장합니다."),
                actions: [
                    .init(id: "retry", title: L10n.t("저장 다시 확인")) { store.retryLocalSave() },
                    .init(id: "close", title: L10n.t("닫기")) { showsConnectionPanel = false; store.dismissConnectionIssue() }
                ])
        } else {
        AdventureChoicePanel(title: store.connectionPhase.title,
            message: store.connectionIssue ?? store.syncStatus ?? L10n.t("연결과 저장 상태를 확인할 수 있어요."),
            detail: L10n.t("다시 확인은 저장 상태만 확인해요. 구매나 배틀 행동을 새로 실행하지 않아요."),
            busy: store.accountOperationInFlight || store.connectionPhase == .checking,
            actions: [
                .init(id: "account", title: store.hasSyncConflict ? L10n.t("저장본 선택하기") : L10n.t("계정 화면")) {
                    showsConnectionPanel = false; store.dismissConnectionIssue(); navigate(to: .account)
                },
                .init(id: "retry", title: L10n.t("다시 확인"), enabled: !store.hasSyncConflict) { Task { await store.retryConnection() } },
                .init(id: "dismiss", title: L10n.t("닫기")) { showsConnectionPanel = false; store.dismissConnectionIssue() }
            ])
        }
    }

    @ViewBuilder
    private var rosterResolutionContent: some View {
        if store.game.requiresRosterCapacityResolution(maximumPokemonCount: store.rosterMaximumPokemonCount) {
            Divider()
            if let pending = store.game.pendingCapturedPokemon {
                Text(L10n.t("새로 잡은 {pokemon|을/를} 보관하려면 한 마리를 놓아주세요", ["pokemon": PokemonDisplayName.name(of: pending)]))
                    .font(HGSS.font(14, bold: true))
                HStack {
                    Button(L10n.t("새 포켓몬 놓아주기"), role: .destructive) { rosterReleaseChoice = pending.id }
                    ForEach(store.game.pokemon) { pokemon in
                        Button(L10n.t("{pokemon} 교체", ["pokemon": PokemonDisplayName.name(of: pokemon)])) { rosterReleaseChoice = pokemon.id }
                            .font(HGSS.font(14))
                    }
                }
            } else {
                Text(L10n.t("보유 한도를 초과했습니다. 포켓몬을 선택해 정리해 주세요."))
                    .font(HGSS.font(14, bold: true))
                ForEach(store.game.pokemon) { pokemon in
                    Button(L10n.t("{pokemon} 놓아주기", ["pokemon": PokemonDisplayName.name(of: pokemon)]), role: .destructive) { rosterReleaseChoice = pokemon.id }
                        .font(HGSS.font(14))
                }
            }
        }
    }

    private var battlePlaybackKey: String {
        "\(updateState.visible)-\(updateState.blocksGameplay)-\(store.battlePresentation?.id.uuidString ?? "none")-\(showsStatus)-\(destination.rawValue)-\(showsMainMenu)-\(selectedRecoveryItem != nil)-\(battleSurfaceAvailable)-\(reduceMotion)"
    }

    private var blocksBattleEntrance: Bool {
        if showsConnectionPanel || updateState.visible || updateState.blocksGameplay || routeMessage != nil || !learnedMoveNotice.isEmpty { return true }
        // The evolution scene comes right after the level-up dialogue, before the next opponent enters.
        if evolutionPlayback != nil || waitingEvolutionID != nil { return true }
        return learningPanelPokemon != nil
    }

    private var learningPanelPokemon: GamePokemon? {
        guard evolutionPlayback == nil, store.canPresentMoveLearning else { return nil }
        let pending = store.game.pokemon.filter { $0.learning?.pending.first != nil }
        let learner: GamePokemon?
        if let id = postEvolutionLearnerID, let evolved = pending.first(where: { $0.id == id }) {
            learner = evolved
        } else if destination == .party, !showsMainMenu, !usesSummaryCanvas {
            learner = pending.first(where: { $0.id == notificationLearningTarget }) ?? pending.first
        } else {
            return nil
        }
        guard let move = learner?.learning?.pending.first, move.moveId != deferredLearningID else { return nil }
        return learner
    }

    private var battleEntranceKey: String {
        let opponent = store.game.pendingEncounter?.pokemon.id ?? store.game.battle?.wild.id
        return "\(blocksBattleEntrance)-" +
            "\(store.gameCommandInFlight)-\(store.gymEntranceOpponentID?.uuidString ?? "none")-\(opponent?.uuidString ?? "none")-\(showsStatus)-\(usesBattleCanvas)-\(battleSurfaceAvailable)-\(store.battlePresentation?.id.uuidString ?? "none")-\(reduceMotion)"
    }

    @MainActor
    private func playBattleEntrance(beforeLocalDialogue: Bool = false) async {
        guard showsStatus, usesBattleCanvas, battleSurfaceAvailable, !blocksBattleEntrance, !store.gameCommandInFlight,
              (store.localBattleSteps.isEmpty || beforeLocalDialogue), store.battlePresentation == nil,
              let player = store.game.active, player.hp > 0,
              store.game.battle?.awaitsPlayerSwitch != true,
              let opponent = store.game.pendingEncounter?.pokemon ?? store.game.battle?.wild else { return }
        guard enteredOpponents.insert(opponent.id).inserted else {
            // An interrupted preview is already consumed, but the pending encounter
            // still needs its atomic start before any command menu becomes available.
            if awaitsLocalWildEntry { store.startBattle() }
            return
        }
        let timeline = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: reduceMotion,
            mode: isGymBattle ? .trainer : .wild)
        let playbackID = UUID()
        entrancePlaybackID = playbackID
        defer {
            if entrancePlaybackID == playbackID {
                entranceFrame = nil; gymLeaderFrame = nil
                entrancePlaybackID = nil
                store.acknowledgeGymEntrance(opponent.id)
            }
        }
        if store.gymEntranceOpponentID == opponent.id, let badge = store.game.battle?.gym?.badge {
            let leader = GymLeaderTimeline(gymId: badge.rawValue, leaderName: badge.leaderName, reducedMotion: reduceMotion)
            do {
                let clock = ContinuousClock(), start = clock.now
                for tick in 0...leader.totalFrames {
                    try Task.checkCancellation()
                    if FramePacing.passed(tick, last: leader.totalFrames, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                    entranceFrame = canonicalBattleFrame(player: player, opponent: opponent)
                    gymLeaderFrame = leader.frame(at: tick)
                    try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667)))
                }
            } catch { return }
            gymLeaderFrame = nil
            let duration = reduceMotion ? 0 : max(HGSSPokemonEntry.shared?.duration(pokemon: player, back: true) ?? 0,
                HGSSPokemonEntry.shared?.duration(pokemon: opponent, back: false) ?? 0)
            do {
                let clock = ContinuousClock(), start = clock.now
                for tick in 0...duration {
                    try Task.checkCancellation()
                    if FramePacing.passed(tick, last: duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                    var value = canonicalBattleFrame(player: player, opponent: opponent)
                    if !reduceMotion { value.playerEntryTick = tick; value.opponentEntryTick = tick }
                    entranceFrame = value
                    try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667)))
                }
            } catch { return }
            return
        }
        do {
            let clock = ContinuousClock(), start = clock.now
            for frame in 0...timeline.totalFrames {
                try Task.checkCancellation()
                if FramePacing.passed(frame, last: timeline.totalFrames, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                var value = timeline.frame(at: frame)
                value.weather = store.game.battle?.weather
                value.weatherMotion = !reduceMotion
                entranceFrame = value
                try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(frame + 1) * 16_666_667)))
            }
        } catch { return }
        if !Task.isCancelled, awaitsLocalWildEntry, store.game.pendingEncounter?.pokemon.id == opponent.id {
            store.startBattle()
        }
    }

    @MainActor
    private func playBattlePresentation() async {
        entranceFrame = nil
        gymLeaderFrame = nil
        guard let presentation = store.battlePresentation else { return }
        guard showsStatus, !updateState.visible, !updateState.blocksGameplay, destination == .battle, !showsMainMenu, selectedRecoveryItem == nil,
              battleSurfaceAvailable, battlePlaybackGate.claim(presentation.id) else {
            store.acknowledgeBattlePresentation(presentation.id)
            return
        }
        battlePlayingID = presentation.id
        battleMenu = "main"
        defer {
            if battlePlayingID == presentation.id { battleFrame = nil; gymLeaderFrame = nil; battlePlayingID = nil }
            store.acknowledgeBattlePresentation(presentation.id)
        }
        let timeline = BattleTimeline(presentation, catalog: BattleAnimationCatalog.load(), reducedMotion: reduceMotion)
        do {
            let clock = ContinuousClock(), start = clock.now
            for frame in 0...timeline.totalFrames {
                try Task.checkCancellation()
                if FramePacing.passed(frame, last: timeline.totalFrames, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                battleFrame = timeline.frame(at: frame)
                try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(frame + 1) * 16_666_667)))
            }
            if let gymId = presentation.gymId, let badge = GymBadge(rawValue: gymId), store.game.battle == nil {
                let won = store.game.gymProgress?.clearedBadges.contains(gymId) == true
                let result = GymLeaderTimeline(gymId: gymId, leaderName: badge.leaderName,
                    reducedMotion: reduceMotion, result: won)
                let clock = ContinuousClock(), start = clock.now
                for tick in 0..<result.totalFrames {
                    try Task.checkCancellation()
                    if FramePacing.passed(tick, last: result.totalFrames - 1, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                    gymLeaderFrame = result.frame(at: tick)
                    try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667)))
                }
            }
        } catch { /* Cancellation reconciles to the already committed server state. */ }
    }

    @ViewBuilder private var battleContent: some View {
        if let battle = store.pvpBattle, let owner = store.invitationOwnerID {
            PvpBattlePanel(battle: battle, owner: owner, inventory: battle.inventory,
                busy: store.pvpBusy, feedback: store.pvpMessage, sprite: sprite,
                onAction: { action in Task { await store.submitPvpAction(action) } },
                onRefresh: { Task { await store.refreshPvpBattle() } },
                onClose: { store.dismissPvpBattle() })
        } else if let step = store.localBattleSteps.first, let stage = step.defeatStage, stage.isRecoveryScreen {
            Button {
                if !localPlaybackBusy { store.advanceLocalBattleDialogue() }
            } label: {
                HGSSDefeatScene(message: step.message,
                    blackOpacity: (currentLocalPlaybackFrame ?? localDialogueFrame)?.defeatBlack ?? 0)
            }
            .buttonStyle(.plain)
            .disabled(localPlaybackBusy)
            .accessibilityLabel(L10n.t("{message} 다음", ["message": "\(step.message)"]))
        }
        else if let pet = store.localBattleSteps.first?.player ?? battleFrame?.player ?? entranceFrame?.player ?? store.battlePresentation?.player ?? store.game.active,
                let opponent = store.localBattleSteps.first?.opponent ?? battleFrame?.opponent ?? entranceFrame?.opponent ?? store.battlePresentation?.opponent ?? store.game.battle?.wild ?? store.game.pendingEncounter?.pokemon {
            VStack(spacing: 0) {
                HGSSBattleScene(frame: entranceFrame ?? currentLocalPlaybackFrame ?? localDialogueFrame ?? battleFrame ?? canonicalBattleFrame(player: pet, opponent: opponent),
                    sprite: sprite, message: battleMessage, mode: isGymBattle ? .trainer : .wild, partyCount: displayedBattlePartyCount, leaderFrame: gymLeaderFrame)
                    .overlay(alignment: .bottomTrailing) {
                        if !store.localBattleSteps.isEmpty {
                            Button { store.advanceLocalBattleDialogue() } label: {
                                ZStack(alignment: .bottomTrailing) {
                                    Color.clear
                                    if !localPlaybackBusy, store.localBattleSteps.first?.defeatStage == nil, store.localBattleSteps.first?.learningMove == nil {
                                        Text("▼").font(HGSS.text(.secondary)).padding(.trailing, 24).padding(.bottom, 12)
                                    }
                                }
                                .frame(width: 512, height: 96)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(localPlaybackBusy || store.localBattleSteps.first?.learningMove != nil)
                            .accessibilityLabel(L10n.t("다음 배틀 대화"))
                            .help(L10n.t("클릭 또는 Enter로 다음 대화"))
                        }
                    }
                .overlay(alignment: .topTrailing) {
                    if let step = store.localBattleSteps.first, let summary = step.levelUp {
                        // HGSS adds an icon nameplate only when the Pokémon that leveled up is not on the field.
                        let benched = LocalBattleExperiencePresentation.isBenched(step) ? step.experienceRecipient : nil
                        HGSSLevelUpStats(summary: summary, nameplate: benched.map { pokemon in
                            .init(name: PokemonDisplayName.name(of: pokemon), level: step.experienceDisplayLevel ?? pokemon.progression.profile.level,
                                  icon: menuIcon(pokemon.name))
                        }).padding(.top, 64).padding(.trailing, 8)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .top) {
                    if let step = store.localBattleSteps.first, let move = step.learningMove,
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
                .zIndex(store.localBattleSteps.first?.learningMove == nil ? 0 : 1)
                if let item = selectedRecoveryItem {
                    recoverySelection(item).frame(width: 512, height: 384)
                } else if (isGymBattle || store.isLocalOnly) && (battleMenu == "party" || store.game.battle?.awaitsPlayerSwitch == true), !isBattlePlaying, !store.battleControlledElsewhere {
                    gymPartyPicker
                } else if battleMenu == "bag", !isBattlePlaying, store.game.battle != nil, !store.battleControlledElsewhere {
                    battleInventory
                } else {
                    battleControls(pet)
                        .overlay(Color.white.opacity((currentLocalPlaybackFrame ?? localDialogueFrame)?.defeatDialogueWhite ?? 0).allowsHitTesting(false))
                }
            }
            .frame(width: 512, height: 768)
            .background(HGSS.paper)
            .overlay(Color.black.opacity((currentLocalPlaybackFrame ?? localDialogueFrame)?.battleExitOpacity ?? 0).allowsHitTesting(false))
        } else if usesBattleCanvas, let caught = nicknameOfferPokemon {
            nicknameQuestion(caught)
        } else if usesBattleCanvas, let badge = awardedBadge {
            HGSSBadgeAwardScreen(badge: badge, earnedCount: store.game.gymBadgeTier, partyCount: store.game.pokemon.count,
                onGyms: { awardedBadge = nil; destination = .badges },
                onMenu: { awardedBadge = nil; menuCursor = PopoverDestination.allCases.firstIndex(of: destination) ?? 0; showsMainMenu = true })
            .background(HGSS.paper)
        } else if usesBattleCanvas {
            HGSSEncounterWaitingScreen(partyCount: store.game.pokemon.count, pet: {
                if let pet = store.game.active, sprite(pet.name) != nil {
                    spriteView(pet.name, size: 128)
                        .accessibilityLabel(PokemonDisplayName.name(of: pet))
                }
            }, onMenu: { menuCursor = PopoverDestination.allCases.firstIndex(of: destination) ?? 0; showsMainMenu = true })
            .background(HGSS.paper)
        } else {
            VStack(spacing: 20) {
                Spacer()
                if let pet = store.game.active, sprite(pet.name) != nil {
                    spriteView(pet.name, size: 112, maxWidth: 112)
                        .accessibilityLabel(PokemonDisplayName.name(of: pet))
                }
                Text(L10n.t("다음 만남을 기다리고 있어요"))
                    .font(HGSS.text())
                Text(L10n.t("작업을 이어가면 야생 포켓몬을 만날 수 있어요."))
                    .font(HGSS.text(.secondary))
                    .multilineTextAlignment(.center)
                Spacer()
            }
            .foregroundStyle(Color(red: 0.10, green: 0.22, blue: 0.23))
            .padding(24)
            .frame(maxWidth: .infinity)
            .frame(height: 300)
        }
    }

    private func permanentLearningPokemon(_ pokemon: GamePokemon) -> GamePokemon {
        var result = pokemon
        result.restoreTemporaryBattleForm()
        return result
    }

    private func canonicalBattleFrame(player: GamePokemon, opponent: GamePokemon) -> BattleAnimationFrame {
        var frame = LocalBattleIdlePresentation.frame(player: player, opponent: opponent)
        frame.weather = store.game.battle?.weather
        frame.weatherMotion = !reduceMotion
        return frame
    }

    @MainActor private func playLocalDamage() async {
        localPlaybackFrame = nil
        localPlaybackBusy = false
        guard let step = store.localBattleSteps.first, !evolutionHoldsBattleDialogue else { return }
        // Start receipts may already contain entry abilities. Finish the initial send-out
        // before showing them; commands and dialogue advance stay blocked throughout.
        if step.startsBattle {
            localPlaybackBusy = true
            await playBattleEntrance(beforeLocalDialogue: true)
            guard !Task.isCancelled else { localPlaybackBusy = false; return }
            localPlaybackBusy = false
        }
        completedLocalBattleStepID = nil
        localPlaybackStepID = step.id
        defer {
            if !Task.isCancelled, store.localBattleSteps.first?.id == step.id {
                completedLocalBattleStepID = step.id
                if step.capture == nil, step.pokemonTransition == nil, step.defeatStage == nil, !step.fadesBattleOut {
                    localPlaybackFrame = LocalBattleDialoguePresentation.frame(step: step, completed: true,
                        pendingFaints: pendingLocalFaintIDs, reducedMotion: reduceMotion)
                }
            }
        }
        if !step.hitSteps.isEmpty {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = false }
            for hit in step.hitSteps {
                guard !Task.isCancelled else { return }
                await playLocalDamageStep(hit, keepBusyBetweenHits: true)
            }
            return
        }
        await playLocalDamageStep(step)
    }

    /// Plays a 30Hz page timeline (weather, confusion, end-of-turn residual) into the battle frame.
    @MainActor private func playLocalTicks(_ duration: Int, keepBusyBetweenHits: Bool, frame: (Int) -> BattleAnimationFrame) async {
        localPlaybackBusy = true
        defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
        let clock = ContinuousClock()
        let start = clock.now
        for tick in 0...duration {
            guard !Task.isCancelled else { return }
            if FramePacing.passed(tick, last: duration, clock: clock, start: start, nanoseconds: 33_333_333) { continue }
            localPlaybackFrame = frame(tick)
            do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 33_333_333))) } catch { return }
        }
    }

    @MainActor private func playLocalDamageStep(_ step: LocalBattleStep, keepBusyBetweenHits: Bool = false) async {
        if let timeline = LocalWeatherTimeline(step: step, reducedMotion: reduceMotion) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if let timeline = LocalConfusionTimeline(step: step, reducedMotion: reduceMotion) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if let timeline = LocalResidualTimeline(step: step, reducedMotion: reduceMotion) {
            return await playLocalTicks(timeline.duration, keepBusyBetweenHits: keepBusyBetweenHits, frame: timeline.frame(at:))
        }
        if step.fadesBattleOut {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let timeline = LocalBattleExitTimeline(reducedMotion: reduceMotion)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(step: step, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if store.localBattleSteps.first?.id == step.id { store.advanceLocalBattleDialogue() }
            return
        }
        if let stage = step.defeatStage {
            localPlaybackBusy = true
            defer { localPlaybackBusy = keepBusyBetweenHits }
            let timeline = HGSSDefeatTimeline(stage: stage, reducedMotion: reduceMotion)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if stage.advancesAutomatically, store.localBattleSteps.first?.id == step.id { store.advanceLocalBattleDialogue() }
            return
        }
        if let transition = step.pokemonTransition {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            if !transition.isPlayer { enteredOpponents.insert(step.opponent.id) }
            let timeline = HGSSSwitchTimeline(transition: transition, reducedMotion: reduceMotion,
                entryDuration: HGSSPokemonEntry.shared?.duration(pokemon: transition.isPlayer ? step.player : step.opponent, back: transition.isPlayer) ?? 0)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if store.localBattleSteps.first?.id == step.id { store.advanceLocalBattleDialogue() }
            return
        }
        if let capture = step.capture {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let timeline = HGSSCaptureTimeline(attempt: capture, reducedMotion: reduceMotion)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            if store.localBattleSteps.first?.id == step.id { store.advanceLocalBattleDialogue() }
            return
        }
        let animatedMove = step.playsMoveAnimation ? step.move : nil
        if let isPlayer = step.faintedSideIsPlayer {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...LocalFaintFeedback.duration(reducedMotion: reduceMotion) {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: LocalFaintFeedback.duration(reducedMotion: reduceMotion), clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = LocalFaintFeedback.frame(player: step.player, opponent: step.opponent,
                    message: step.message, isPlayer: isPlayer, tick: tick, reducedMotion: reduceMotion)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            return
        }
        if let change = step.statChange, change.amount != 0 {
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let direction: HGSSStatStageEffects.Direction = change.amount > 0 ? .increase : .decrease
            let timeline = HGSSStatStageEffects.timeline(direction: direction)
            let statClock = ContinuousClock()
            let statStart = statClock.now
            for tick in 0..<timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration - 1, clock: statClock, start: statStart, nanoseconds: 16_666_667) { continue }
                var frame = BattleAnimationFrame(player: step.player, opponent: step.opponent)
                frame.message = step.message
                frame.statStage = .init(isPlayer: change.isPlayer, direction: direction, frame: reduceMotion ? 18 : tick)
                frame.weatherMotion = !reduceMotion
                localPlaybackFrame = frame
                do { try await statClock.sleep(until:statStart.advanced(by:.nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            return
        }
        if let award = step.experienceAward {
            // A page without text only fills the rest of the bar; it moves on by itself, as in HGSS.
            defer {
                if step.message.isEmpty, !Task.isCancelled, store.localBattleSteps.first?.id == step.id { store.advanceLocalBattleDialogue() }
            }
            guard !reduceMotion, !LocalBattleExperiencePresentation.isBenched(step),
                  award.finalNormalizedExperience > award.initialNormalizedExperience else { return }
            localPlaybackBusy = true
            defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
            let timeline = BattleExperienceTimeline(initial: award.initialNormalizedExperience, final: award.finalNormalizedExperience)
            let clock = ContinuousClock()
            let start = clock.now
            for tick in 0...timeline.duration {
                guard !Task.isCancelled else { return }
                if FramePacing.passed(tick, last: timeline.duration, clock: clock, start: start, nanoseconds: 16_666_667) { continue }
                localPlaybackFrame = LocalBattleExperiencePresentation.frame(step: step, tick: tick)
                do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * 16_666_667))) } catch { return }
            }
            return
        }
        guard let playerHP = step.initialPlayerHP, let opponentHP = step.initialOpponentHP,
              animatedMove != nil || playerHP != step.player.hp || opponentHP != step.opponent.hp else { return }
        localPlaybackBusy = true
        defer { localPlaybackFrame = nil; localPlaybackBusy = keepBusyBetweenHits }
        // Announce the move first, then scroll HP. This never changes the committed battle result.
        let original = animatedMove?.moveId.flatMap {
            HGSSOriginalMovePlayback.cached(moveID: $0, actorIsPlayer: step.playerActs, animationVariant: step.animationVariant,
                actorFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: step.playerActs ? step.player : step.opponent, back: step.playerActs),
                targetFootDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: step.playerActs ? step.opponent : step.player, back: !step.playerActs),
                movePower: animatedMove?.power,
                actorPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: step.playerActs ? step.player : step.opponent, back: step.playerActs),
                targetPicturePoint: HGSSPokemonPictureMetadata.picturePoint(pokemon: step.playerActs ? step.opponent : step.player, back: !step.playerActs),
                actorShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: step.playerActs ? step.player : step.opponent, back: step.playerActs),
                targetShadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: step.playerActs ? step.opponent : step.player, back: !step.playerActs),
                actorDex: KantoSpecies.species(named:(step.playerActs ? step.player : step.opponent).battleAppearanceName)?.dexNumber,
                targetDex: KantoSpecies.species(named:(step.playerActs ? step.opponent : step.player).battleAppearanceName)?.dexNumber)
        }
        if let original {
            let candidates = [original.motion.frames.firstIndex(where: { !$0.isEmpty }), original.motion.frames.indices.max(by: { original.motion.frames[$0].count < original.motion.frames[$1].count })].compactMap { $0 }
            for tick in Set(candidates) {
                HGSSParticleCompositor.prewarm(samples: original.samples(at: tick), programs: original.programs,
                    projection: { original.projection(for: $0, at: tick) }, bundle: .main)
            }
        }
        let effectFrames = original.map { $0.duration } ?? (animatedMove == nil ? 0 : 24)
        let windup = original == nil && animatedMove != nil ? 6 : 0
        let playbackClock = ContinuousClock()
        let playbackStart = playbackClock.now
        // Original main-loop tasks advance every two DS VBlanks (nominal30Hz).
        // Reference Role Play palette callbacks confirm four display frames per delay1 step.
        let tickNanoseconds: Int64 = 33_333_333
        for tick in 0...(windup + effectFrames + 18) {
            guard !Task.isCancelled else { return }
            if FramePacing.passed(tick, last: (windup + effectFrames + 18), clock: playbackClock, start: playbackStart, nanoseconds: tickNanoseconds) { continue }
            var frame = BattleAnimationFrame(player: step.player, opponent: step.opponent)
            let progress = min(1, max(0, Double(tick - windup - effectFrames) / 18))
            frame.player.hp = playerHP + Int(Double(step.player.hp - playerHP) * progress)
            frame.opponent.hp = opponentHP + Int(Double(step.opponent.hp - opponentHP) * progress)
            frame.message = step.message
            if tick < windup + effectFrames {
                if let before = step.initialPlayerSubstitute { frame.player.battleSubstitute = before }
                if let before = step.initialOpponentSubstitute { frame.opponent.battleSubstitute = before }
            }
            if let move = animatedMove, (windup..<(windup + effectFrames)).contains(tick) {
                frame.target = step.playerActs ? "opponent" : "player"
                frame.move = move.name
                frame.effectProgress = Double(tick - windup) / Double(effectFrames)
                if let original {
                    frame.originalMoveID = move.moveId
                    frame.originalPlayerActs = step.playerActs
                    frame.originalAnimationVariant = step.animationVariant
                    frame.originalMovePower = move.power
                    frame.originalFrame = reduceMotion ? original.duration / 2 : tick - windup
                    let visual = original.visualFrame(at: frame.originalFrame!, reducedMotion: reduceMotion)
                    frame.originalVisuals = visual
                    if step.playerActs {
                        frame.playerX = visual.actorOffset.x; frame.playerY = visual.actorOffset.y
                        frame.opponentX = visual.targetOffset.x; frame.opponentY = visual.targetOffset.y
                    } else {
                        frame.opponentX = visual.actorOffset.x; frame.opponentY = visual.actorOffset.y
                        frame.playerX = visual.targetOffset.x; frame.playerY = visual.targetOffset.y
                    }
                }
                frame.weatherMotion = !reduceMotion
                let effects = ["fire": "flame", "water": "water", "electric": "electric", "grass": "leaf", "ice": "ice", "psychic": "psychic", "ghost": "psychic", "dark": "psychic", "poison": "psychic", "flying": "wing", "dragon": "flame", "bug": "leaf", "ground": "impact", "rock": "impact", "steel": "impact", "fighting": "impact", "normal": "impact"]
                frame.effect = effects[move.type?.lowercased() ?? ""] ?? "impact"
                if move.damageClass == "status" {
                    frame.effect = "psychic"
                    if ["Recover", "Rest", "Synthesis", "Moonlight", "Morning Sun", "Soft-Boiled", "Milk Drink", "Slack Off"].contains(move.name) {
                        frame.effect = "recovery"
                        frame.target = step.playerActs ? "player" : "opponent"
                    }
                }
                if original == nil, !reduceMotion, move.damageClass != "status" {
                    let displacement = CGFloat(sin(frame.effectProgress * .pi) * 12)
                    if step.playerActs { frame.playerX = displacement }
                    else { frame.opponentX = -displacement }
                }
            }
            localPlaybackFrame = frame
            do { try await playbackClock.sleep(until: playbackStart.advanced(by: .nanoseconds(Int64(tick + 1) * tickNanoseconds))) } catch { return }
        }
    }

    private var displayedBattlePartyCount: Int {
        store.localBattleSteps.first?.capture?.initialPartyCount ?? store.game.pokemon.count
    }

    private var currentLocalPlaybackFrame: BattleAnimationFrame? {
        localPlaybackStepID == store.localBattleSteps.first?.id ? localPlaybackFrame : nil
    }

    private var pendingLocalFaintIDs: Set<UUID> {
        Set(store.localBattleSteps.compactMap { page -> UUID? in
            guard let side = page.faintedSideIsPlayer else { return nil }
            return side ? page.player.id : page.opponent.id
        })
    }

    private var localDialogueFrame: BattleAnimationFrame? {
        guard let step = store.localBattleSteps.first else { return nil }
        if let stage = step.defeatStage {
            return HGSSDefeatTimeline(stage: stage, reducedMotion: reduceMotion)
                .frame(player: step.player, opponent: step.opponent, message: step.message, at: 0)
        }
        if let transition = step.pokemonTransition {
            return HGSSSwitchTimeline(transition: transition, reducedMotion: reduceMotion,
                entryDuration: HGSSPokemonEntry.shared?.duration(pokemon: transition.isPlayer ? step.player : step.opponent, back: transition.isPlayer) ?? 0)
                .frame(player: step.player, opponent: step.opponent, message: step.message, at: 0)
        }
        if let capture = step.capture {
            let timeline = HGSSCaptureTimeline(attempt: capture, reducedMotion: reduceMotion)
            return timeline.frame(player: step.player, opponent: step.opponent, message: step.message, at: timeline.duration)
        }
        return LocalBattleDialoguePresentation.frame(step: step, completed: completedLocalBattleStepID == step.id,
            pendingFaints: pendingLocalFaintIDs, reducedMotion: reduceMotion)
    }

    private var awaitsLocalWildEntry: Bool {
        store.isLocalOnly && store.game.pendingEncounter != nil && (store.game.active?.hp ?? 0) > 0
    }

    private var isBattlePlaying: Bool {
        !store.localBattleSteps.isEmpty || battleFrame != nil || entranceFrame != nil || store.battlePresentation != nil
            || (awaitsLocalWildEntry && showsStatus && usesBattleCanvas)
    }

    private var battleMessage: String {
        if let gymLeaderFrame, !gymLeaderFrame.message.isEmpty { return gymLeaderFrame.message }
        if let entranceFrame { return entranceFrame.message }
        if let step = store.localBattleSteps.first {
            // Confusion and residual pages show their message only at the original point in the subscript.
            if step.confusion != nil || step.residual != nil || step.weather?.healsHP == true, let frame = localPlaybackFrame { return frame.message }
            if step.confusion?.phase == .inflicted, completedLocalBattleStepID != step.id { return "" }
            return step.message
        }
        if let frame = battleFrame ?? entranceFrame, !frame.message.isEmpty { return frame.message }
        if store.gameCommandInFlight { return L10n.t("잠시 기다려 주세요.") }
        if let feedback = store.battleFeedback { return MoveDisplayName.localizeKnownNames(in: feedback) }
        if store.battleControlledElsewhere { return L10n.t("다른 기기에서 배틀 중입니다.") }
        if store.isLocalOnly, store.game.battle != nil, let pet = store.game.active {
            return LocalBattleIdlePresentation.message(for: pet)
        }
        if store.game.battle != nil { return MoveDisplayName.localizeKnownNames(in: store.game.battle?.log ?? L10n.t("다음 행동을 선택해 주세요.")) }
        return L10n.t("야생 포켓몬이 나타났다!")
    }

    private func battleControls(_ pet: GamePokemon) -> some View {
        let waiting = isBattlePlaying || store.gameCommandInFlight
        let mode: HGSSBattleCommandScreen.Mode = waiting ? .waiting :
            store.battleControlledElsewhere ? .takeover :
            store.game.pendingEncounter != nil ? .pendingEncounter : battleMenu == "moves" ? .moves : .main
        return HGSSBattleCommandScreen(
            mode: mode, moves: battleAvailableMoves(pet),
            struggleAvailable: (store.isLocalOnly || isGymBattle) ? GymMoveEligibility.canUseStruggle(battleAvailableMoves(pet)) : nil, trainerBattle: isGymBattle, selectedIndex: selectedBattleSlot(pet),
            partyCount: displayedBattlePartyCount, opponentPartyCount: store.game.battle?.gym?.remainingCount,
            canAct: !waiting, canFight: pet.hp > 0 && store.game.battle?.awaitsPlayerSwitch != true,
            canRun: store.isLocalOnly || isGymBattle || store.game.activitySyncVersion == 1 || store.game.pendingEncounter != nil,
            runDisabledReason: L10n.t("지금은 도망칠 수 없습니다."),
            runTitle: isGymBattle ? L10n.t("포기") : L10n.t("도망"),
            partyHelp: (isGymBattle || store.isLocalOnly) ? L10n.t("포켓몬을 교대합니다. 자발 교대는 상대 턴을 소비합니다.") : L10n.t("포켓몬 정보를 확인합니다."),
            unavailableMoveReason: store.isLocalOnly ? L10n.t("지금은 이 기술을 사용할 수 없습니다.") : isGymBattle ? L10n.t("이 기술은 현재 관장전에서 사용할 수 없습니다.") : nil,
            message: localPlaybackBusy ? L10n.t("잠시 기다려 주세요") : !store.localBattleSteps.isEmpty ? L10n.t("대화창 클릭 · Enter 다음") : isBattlePlaying ? L10n.t("잠시 기다려 주세요") : nil,
            onFight: { selectBattleFight(pet) },
            onBag: { battleMenu = "bag" },
            onRun: { if isGymBattle { confirmationCursor = 0; showsGymForfeitConfirmation = true } else { runFromWildBattle() } },
            onParty: { if isGymBattle || store.isLocalOnly { battleMenu = "party"; battleCursor = 0 } else { destination = .party } },
            onStart: { battleMenu = "main"; store.startBattle() }, onTakeControl: { store.takeBattleControl() },
            onMove: { useBattleMove(pet, at: $0) },
            onCancel: {
                if battleMenu == "moves" { battleMenu = "main"; battleCursor = 0 }
                else { showsMainMenu = true }
            })
    }

    private var isGymBattle: Bool { store.localBattleSteps.first?.gymID != nil || store.game.battle?.gym != nil || store.battlePresentation?.gymId != nil }

    private var gymPartyPicker: some View {
        let selectable = store.game.pokemon.indices.filter { store.game.pokemon[$0].hp > 0 && store.game.pokemon[$0].id != store.game.activeID }
        let selection = selectable.contains(battleCursor) ? battleCursor : selectable.first ?? battleCursor
        return HGSSGymPartyPicker(pokemon: store.game.pokemon, activeID: store.game.activeID,
            selectedIndex: selection, forced: store.game.battle?.awaitsPlayerSwitch == true,
            busy: store.gameCommandInFlight, menuIcon: menuIcon, isGym: isGymBattle,
            onSwitch: switchBattlePokemon,
            onCancel: { battleMenu = "main"; battleCursor = 0 },
            onExit: { if isGymBattle { confirmationCursor = 0; showsGymForfeitConfirmation = true } else { runFromWildBattle() } })
    }

    private var battleInventory: some View {
        let categories = InventoryCategory.battleBagPockets
        let category = categories.contains(bagCategory) ? bagCategory : .medicine
        return HGSSItemBrowser(categories: categories, category: Binding(get: { category }, set: { bagCategory = $0 }),
            entries: store.game.inventory.bagItems(in: category).map { item in
                .init(item: item, detail: "×\(store.game.inventory.quantity(of: item))",
                    explanation: isGymBattle && item.category == .balls ? L10n.t("관장 포켓몬은 포획할 수 없습니다.") : item.effectDescription,
                    actionTitle: L10n.t("사용한다"), canAct: item != .ppUp && !(item.category == .balls && (isGymBattle || store.game.battle?.awaitsPlayerSwitch == true)))
            }, money: nil, notice: nil, emptyMessage: "", emptyAction: nil,
            onCancel: { battleMenu = "main" }) { item in
                battleMenu = "main"
                if item.category == .balls { store.throwBall(item) }
                else { selectedRecoveryItem = item }
            }
    }

    private func useRecovery(_ item: InventoryItem, pokemonID: UUID, moveSlot: Int?) {
        if store.game.battle != nil { selectedRecoveryItem = nil; destination = .battle; battleMenu = "main" }
        store.useItem(item, on: pokemonID, moveSlot: moveSlot)
    }

    @ViewBuilder private var accountContent: some View {
        if store.isLocalOnly {
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.t("이 Mac의 모험")).font(HGSS.font(18, bold: true))
                Text(L10n.t("모험은 이 Mac에 자동으로 저장됩니다.")).font(HGSS.font(14))
                AppUpdateSettingsRow { onCheckUpdates(true) }
                // Manual backup UI is reserved for a later release.
                // Button("백업 내보내기") { store.exportLocalSave() }
                // Button("백업 불러오기") { confirmationCursor = 0; showsRestoreConfirmation = true }
                Text(store.notificationStatus).font(HGSS.font(14))
                Button(L10n.t("알림 설정")) { store.openNotificationSettings() }
                if let message = store.accountMessage { Text(message).font(HGSS.font(14)) }
                LanguageSettingRow()
            }
        } else {
        // GitHub, account deletion, device sessions and PvP stay hidden in local v0.1.0.
        AccountPanel(store: store, state: $accountPanel, onCheckUpdates: onCheckUpdates,
            onInvitations: { showsBattleInvitations = true })
    }

    }

    private var rosterReleaseDialogTitle: String {
        guard let id = rosterReleaseChoice else { return L10n.t("포켓몬 놓아주기") }
        if let pending = store.game.pendingCapturedPokemon, id == pending.id {
            return L10n.t("새로 잡은 {pokemon|을/를} 놓아줄까요?", ["pokemon": PokemonDisplayName.name(of: pending)])
        }
        let name = store.game.pokemon.first(where: { $0.id == id }).map { PokemonDisplayName.name(of: $0) } ?? L10n.t("포켓몬")
        return L10n.t("{pokemon|을/를} 놓아줄까요?", ["pokemon": name])
    }

    private var rosterReleaseActionTitle: String {
        guard let id = rosterReleaseChoice else { return L10n.t("놓아주기") }
        if let pending = store.game.pendingCapturedPokemon, id == pending.id { return L10n.t("새 포켓몬 놓아주기") }
        if let pending = store.game.pendingCapturedPokemon { return L10n.t("기존 포켓몬 놓아주고 {pokemon} 등록", ["pokemon": PokemonDisplayName.name(of: pending)]) }
        return L10n.t("포켓몬 놓아주기")
    }

    private var storageContent: some View {
        HGSSPCStorageView(game: store.game, sprite: sprite, menuIcon: menuIcon,
            apply: { change in store.game.battle != nil ? .inBattle : store.changeStorage(change) },
            onClose: { menuCursor = PopoverDestination.allCases.firstIndex(of: destination) ?? 0; showsMainMenu = true },
            onNickname: { namingPokemonID = $0 })
    }

    // MARK: Nicknames (spec 2026-11-16-pokemon-nickname)

    private func pokemon(withID id: UUID) -> GamePokemon? {
        store.game.pokemon.first { $0.id == id }
            ?? store.game.storage.boxes.lazy.flatMap(\.slots).compactMap { $0 }.first { $0.id == id }
    }

    /// A just-caught Pokémon still waiting for "Give it a nickname?", once the battle dialogue is over.
    private var nicknameOfferPokemon: GamePokemon? {
        guard namingPokemonID == nil, store.localBattleSteps.isEmpty, store.game.battle == nil,
              let id = store.game.nicknameOfferID else { return nil }
        return pokemon(withID: id)
    }

    @ViewBuilder private var namingOverlay: some View {
        if let id = namingPokemonID, let pokemon = pokemon(withID: id) {
            let dual = (usesBattleCanvas || usesStorageCanvas) && !showsConnectionPanel && !updateState.visible && !updateState.blocksGameplay
            HGSSNamingScreen(
                prompt: L10n.t("{pokemon}의 이름은?", ["pokemon": PokemonDisplayName.name(for: pokemon.name)]),
                initialText: pokemon.nickname ?? "", gender: pokemon.gender, dualScreen: dual,
                onCommit: { text in
                    if store.renamePokemon(id, to: text) == nil { namingPokemonID = nil } else { NSSound.beep() }
                },
                onCancel: {
                    if store.game.nicknameOfferID == id { store.dismissNicknameOffer() }
                    namingPokemonID = nil
                }) {
                menuIconView(pokemon.name)
            }
            .id(id)
        }
    }

    private func nicknameQuestion(_ pokemon: GamePokemon) -> some View {
        HGSSNicknameQuestion(name: PokemonDisplayName.name(of: pokemon), cursor: $nicknameQuestionCursor,
                             onYes: { nicknameQuestionCursor = 0; namingPokemonID = pokemon.id },
                             onNo: { nicknameQuestionCursor = 0; store.dismissNicknameOffer() }) {
            spriteView(pokemon.name, size: 160)
        }
        .background(HGSS.paper)
    }

    private var badgeCaseContent: some View {
        HGSSGymChallengeView(game: store.game, signedIn: store.isLocalOnly || store.isSignedIn,
            busy: store.gameCommandInFlight || store.hasSyncConflict || store.pvpBattle?.isActive == true,
            feedback: store.battleFeedback) { badge in
                battleMenu = "main"; battleCursor = 0
                destination = .battle
                store.startGym(badge)
            }
    }

    private var storeContent: some View {
        let offers = store.isLocalOnly ? StoreCatalog.offers : store.serverStoreOffers.filter { $0.item != .ether && $0.item != .maxEther }
        let level = store.game.active?.progression.profile.level ?? 0
        return HGSSItemBrowser(
            categories: InventoryCategory.shopPockets, category: $storeCategory,
            entries: offers.map { offer in
                let unlocked = offer.isUnlocked(badgeTier: store.game.gymBadgeTier, petLevel: level)
                let isFull = store.isLocalOnly && store.game.inventory.quantity(of: offer.item) >= Inventory.maximumQuantity
                return .init(item: offer.item, detail: "¥\(offer.price)",
                    explanation: L10n.t("보유 ×{quantity} · 구입 조건: 배지 {requiredBadgeTier}개, 대표 포켓몬 Lv.{requiredPetLevel} 이상", ["quantity": "\(store.game.inventory.quantity(of: offer.item))", "requiredBadgeTier": "\(offer.requiredBadgeTier)", "requiredPetLevel": "\(offer.requiredPetLevel)"]),
                    actionTitle: !unlocked ? L10n.t("잠김") : isFull ? L10n.t("최대 보유") : L10n.t("1개 구입"), canAct: unlocked && !isFull && !store.gameCommandInFlight,
                    maximumQuantity: store.isLocalOnly ? store.game.purchasableQuantity(of: offer.item) : nil, unitPrice: offer.price,
                    heldQuantity: store.game.inventory.quantity(of: offer.item),
                    refusal: !unlocked ? L10n.t("아직 살 수 없는 상품이에요.")
                        : isFull ? L10n.t("{item}은(는) 최대 {maximumQuantity}개까지 가질 수 있습니다.", ["item": offer.item.displayName, "maximumQuantity": "\(Inventory.maximumQuantity)"]) : nil,
                    requirement: unlocked ? nil : L10n.t("배지 {requiredBadgeTier}개 · 대표 포켓몬 Lv.{requiredPetLevel} 이상", ["requiredBadgeTier": "\(offer.requiredBadgeTier)", "requiredPetLevel": "\(offer.requiredPetLevel)"]))
            },
            money: store.game.money, notice: shopNotice,
            emptyMessage: L10n.t("상품을 불러오지 못했습니다. 다시 시도해 주세요."),
            emptyAction: nil, onCancel: { showsMainMenu = true }
        ) { item in
            guard let offer = offers.first(where: { $0.item == item }) else { return }
            if store.isLocalOnly && store.game.inventory.quantity(of: item) >= Inventory.maximumQuantity {
                shopNotice = L10n.t("{item}은(는) 최대 {maximumQuantity}개까지 가질 수 있습니다.", ["item": item.displayName, "maximumQuantity": "\(Inventory.maximumQuantity)"])
            } else if store.game.money < offer.price {
                shopNotice = L10n.t("잔액이 부족합니다. 필요한 금액: ¥{price}", ["price": "\(offer.price)"])
            } else {
                store.purchase(item, quantity: 1)
                shopNotice = store.isLocalOnly ? (store.connectionIssue ?? store.game.message) : L10n.t("{item} 구매를 요청했습니다.", ["item": item.displayName])
            }
        } onPurchase: { item, quantity in
            store.purchase(item, quantity: quantity)
            shopNotice = store.connectionIssue ?? store.game.message
        }
        .onChange(of: storeCategory) { _, _ in shopNotice = nil }
        .accessibilityLabel(L10n.t("프렌들리숍, 보유 금액 {money}엔", ["money": "\(store.game.money)"]))
    }

    private var bagContent: some View {
        let pockets = store.isLocalOnly ? InventoryCategory.bagPockets : InventoryCategory.battleBagPockets
        let categories = bagRecoveryOnly ? [.medicine] : pockets
        let category = categories.contains(bagCategory) ? bagCategory : .medicine
        let isMachinePocket = category == .technicalMachines
        let showsMachineSamples = isMachinePocket && previewsMachineTypes
        let items = showsMachineSamples ? InventoryItem.technicalMachineTypeSamples : store.game.inventory.bagItems(in: category)
        return VStack(spacing: 4) {
            HGSSItemBrowser(
                categories: categories,
                category: Binding(get: { category }, set: { bagCategory = $0 }),
                entries: items.map { item in
                    .init(item: item, detail: "×\(showsMachineSamples ? 1 : store.game.inventory.quantity(of: item))",
                        explanation: item.technicalMachineMoveID.flatMap { id in
                            MoveInformation.catalog.first { $0.id == id }?.localizedDescription
                        } ?? item.effectDescription,
                        actionTitle: isMachinePocket ? L10n.t("호환 확인") : item.category == .balls ? L10n.t("배틀용") : L10n.t("사용한다"),
                        canAct: item.category != .balls)
                },
                money: nil, notice: nil,
                // An empty pocket shows only its empty slots, as in HGSS.
                emptyMessage: "", emptyAction: nil,
                onCancel: { showsMainMenu = true },
                action: { selectedRecoveryItem = $0 }, showsBagInspector: !bagRecoveryOnly)
        }
    }

    private func recoverySelection(_ item: InventoryItem) -> some View {
        RecoveryItemPanel(store: store, item: item, selectedPokemonID: $selectedPartyID,
            sprite: { menuIconView($0) }, onBack: { selectedRecoveryItem = nil },
            onUse: { useRecovery(item, pokemonID: $0, moveSlot: $1) })
    }

    private func evolutionScene(_ playback: EvolutionPlayback) -> some View {
        HGSSEvolutionScreen(
            sourceName: playback.sourceSpeciesName, targetName: playback.targetSpeciesName,
            messages: .init(
                evolving: L10n.t("오잉..? {pokemon}의 상태가...!", ["pokemon": playback.displayName]),
                congratulations: L10n.t("축하합니다! {pokemon|으로/로} 진화했습니다!", ["pokemon": PokemonDisplayName.name(for: playback.targetSpeciesName)]),
                stopped: L10n.t("어라…? {pokemon}의 변화가 멈췄다!", ["pokemon": playback.displayName])),
            confirmSignal: evolutionConfirmSignal, cancelSignal: evolutionCancelSignal,
            onCommit: { commitEvolution(playback) },
            onFinish: { evolved in
                if !evolved { cancelEvolution() }
                finishEvolutionPlayback(offerLearning: evolved)
            })
        .id(playback.id)
    }

    /// The Pokémon whose evolution scene is due: one is waiting (party order) and the open panel shows
    /// the menu or the battle with nothing else in front. During a battle that is the moment the turn's
    /// dialogue ends; outside one it is the moment the pet is clicked.
    private var dueEvolutionID: UUID? {
        guard showsStatus, evolutionPlayback == nil, showsMainMenu || destination == .battle,
              store.localBattleSteps.isEmpty || evolutionHoldsBattleDialogue, store.battlePresentation == nil, store.pvpBattle == nil,
              !localPlaybackBusy, battleFrame == nil, entranceFrame == nil, gymLeaderFrame == nil,
              namingPokemonID == nil, nicknameOfferPokemon == nil, !store.gameCommandInFlight,
              !showsConnectionPanel, !updateState.visible, !updateState.blocksGameplay,
              routeMessage == nil, learnedMoveNotice.isEmpty, learningPanelPokemon == nil, !showsGymForfeitConfirmation else { return nil }
        return waitingEvolutionID
    }

    /// The battle dialogue has not yet shown this Pokémon's experience and level-up lines.
    private func awaitsLevelUpDialogue(_ id: UUID) -> Bool {
        store.localBattleSteps.contains { $0.experienceRecipient?.id == id }
    }

    /// The queued dialogue is past the level-up lines of the Pokémon about to evolve: the scene plays
    /// here, before the next opponent comes out or the battle ends.
    private var evolutionHoldsBattleDialogue: Bool {
        guard let step = store.localBattleSteps.first else { return false }
        if evolutionPlayback != nil { return true }
        guard !step.followsEvolution, let id = waitingEvolutionID else { return false }
        return !awaitsLevelUpDialogue(id)
    }

    /// The next Pokémon (party order) still owed its evolution scene while this panel is open.
    private var waitingEvolutionID: UUID? {
        // Only a local adventure evolves benched Pokémon and evolves during a battle.
        let waiting = store.isLocalOnly ? store.game.pokemon : store.game.battle == nil ? [store.game.active].compactMap { $0 } : []
        return waiting.first { $0.progression.pendingEvolution != nil && !skippedEvolutionIDs.contains($0.id) }?.id
    }

    private func startEvolution(_ id: UUID) {
        guard !isEvolving, evolutionPlayback == nil, let pokemon = store.game.pokemon.first(where: { $0.id == id }),
              let evolution = pokemon.progression.pendingEvolution else { return }
        isEvolving = true
        evolutionKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.contains(.command),
                  event.charactersIgnoringModifiers?.lowercased() == "c" else { return event }
            Task { @MainActor in evolutionCancelSignal += 1 }
            return nil
        }
        evolutionPlayback = EvolutionPlayback(pokemonID: id, sourceSpeciesName: evolution.sourceSpeciesName,
            targetSpeciesName: evolution.targetSpeciesName, displayName: PokemonDisplayName.name(of: pokemon))
    }

    /// The scene reached its congratulations frame: the species changes and the desktop pet sparkles.
    private func commitEvolution(_ playback: EvolutionPlayback) {
        guard isEvolving else { return }
        store.acceptPendingEvolution(of: playback.pokemonID)
        removeEvolutionKeyMonitor()
        isEvolving = false
        guard playback.pokemonID == store.game.activeID, store.game.active?.name == playback.targetSpeciesName else { return }
        completionBurst = false
        showsPetCompletionEffect = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            withAnimation(.easeOut(duration: 1.0)) { completionBurst = true }
        }
    }

    /// The player stopped the evolution; the next level-up offers it again.
    private func cancelEvolution() {
        guard isEvolving, let evolutionPlayback else { return }
        removeEvolutionKeyMonitor()
        isEvolving = false
        store.cancelPendingEvolution(of: evolutionPlayback.pokemonID)
    }

    /// The scene ended. An evolution it could not resolve waits for the panel to open again.
    private func finishEvolutionPlayback(offerLearning: Bool) {
        guard let playback = evolutionPlayback else { return }
        if store.game.pokemon.contains(where: { $0.id == playback.pokemonID && $0.progression.pendingEvolution != nil }) {
            skippedEvolutionIDs.insert(playback.pokemonID)
        } else if offerLearning {
            if !store.localBattleSteps.isEmpty {
                destination = .battle
                showsMainMenu = false
            } else if store.game.pokemon.contains(where: { $0.id == playback.pokemonID && $0.learning?.pending.isEmpty == false }) {
                postEvolutionLearnerID = playback.pokemonID
                deferredLearningID = nil
            }
        }
        evolutionPlayback = nil
        showsPetCompletionEffect = false
    }

    /// The panel closed: an unfinished scene decides nothing and plays again the next time it opens.
    private func postponeEvolution() {
        removeEvolutionKeyMonitor()
        isEvolving = false
        evolutionPlayback = nil
        showsPetCompletionEffect = false
        skippedEvolutionIDs = []
    }

    private func removeEvolutionKeyMonitor() {
        if let evolutionKeyMonitor { NSEvent.removeMonitor(evolutionKeyMonitor) }
        evolutionKeyMonitor = nil
    }
}

/// The evolution being played, captured at its start because committing clears the pending evolution.
private struct EvolutionPlayback {
    let id = UUID()
    let pokemonID: UUID
    let sourceSpeciesName: String
    let targetSpeciesName: String
    let displayName: String
}

private enum PetViewTiming {
    /// Spec E2: a self-advancing battle phase visible this long without advancing counts as blocked.
    static let battleStallTimeout = Duration.seconds(30)
}
