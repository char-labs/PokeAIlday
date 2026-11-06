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
public protocol TokenUsageViewState: ObservableObject {
    var notificationStatus: String { get }
    var notificationRoute: GameNotificationRoute? { get }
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
    func signInAndSync() async
    func refreshDeviceSessions() async
    func revokeDeviceSession(_ id: UUID) async
    func resolveSyncConflict(useServer: Bool)
    func resolveRosterRelease(releasing id: UUID)
    func chooseStarter(_ species: String)
    func chooseActive(_ id: UUID)
    func startBattle()
    func startGym(_ badge: GymBadge)
    func switchGym(to id: UUID)
    func forfeitGym()
    func runAway()
    func useMove(at slot: Int)
    func resolveVictory(capture: Bool)
    func purchase(_ item: InventoryItem)
    func useItem(_ item: InventoryItem, moveSlot: Int?)
    func useItem(_ item: InventoryItem, on pokemonID: UUID, moveSlot: Int?)
    func loadRecoveryOptions(for item: InventoryItem) async
    func throwBall(_ ball: InventoryItem)
    func usePotion()
    func useEther()
    func freeRest()
    func acceptPendingEvolution()
    func cancelPendingEvolution()
}

public extension TokenUsageViewState {
    var gymEntranceOpponentID: UUID? { nil }
    func acknowledgeGymEntrance(_ id: UUID) {}
    func startGym(_ badge: GymBadge) {}
    func switchGym(to id: UUID) {}
    func forfeitGym() {}
    var notificationStatus: String { "알림 설정을 확인해 주세요." }
    var notificationRoute: GameNotificationRoute? { nil }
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

private enum PopoverDestination: String, CaseIterable, Identifiable {
    case party, battle, bag, store, badges, account

    var id: Self { self }
    var title: String {
        switch self {
        case .party: "포켓몬"
        case .battle: "배틀"
        case .bag: "가방"
        case .store: "프렌들리숍"
        case .badges: "배지"
        case .account: "계정"
        }
    }
    var icon: String {
        switch self {
        case .party: "hgss-menu-pokemon"
        case .battle: "hgss-menu-battle"
        case .bag: "hgss-menu-bag"
        case .store: "hgss-menu-store"
        case .badges, .account: "hgss-menu-account"
        }
    }
}

private extension View {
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
    private let onDismissUpdate: () -> Void
    private let onCancelUpdate: () -> Void
    private let movePet: (CGSize) -> Void
    private let sprite: (String) -> NSImage?
    private let menuIcon: (String) -> NSImage?
    private let spriteMetrics: (String) -> SpriteDisplayMetrics?
    @State private var dragTracker = PetDragTracker()
    @State private var showsStatus = false
    @State private var showsMainMenu = false
    @State private var destination: PopoverDestination = .party
    @State private var selectedPartyID: UUID?
    @State private var showsPartySummary = false
    @State private var selectedRecoveryItem: InventoryItem?
    @State private var bagRecoveryOnly = false
    @State private var showsDeviceSessions = false
    @State private var showsBattleInvitations = false
    @State private var notificationLearningTarget: UUID?
    @State private var notificationEvolutionTarget: UUID?
    @State private var routeMessage: String?
    @State private var isSigningIn = false
    @State private var accountConfirmation: Bool?
    @State private var rosterReleaseChoice: UUID?
    @State private var showsGymForfeitConfirmation = false
    @State private var storeCategory: InventoryCategory = .balls
    @State private var bagCategory: InventoryCategory = .medicine
    @State private var battleFrame: BattleAnimationFrame?
    @State private var entranceFrame: BattleAnimationFrame?
    @State private var gymLeaderFrame: GymLeaderFrame?
    @State private var enteredOpponents = Set<UUID>()
    @State private var battlePlayingID: UUID?
    @State private var battlePlaybackGate = BattlePlaybackGate()
    @State private var battleMenu = "main"
    @State private var menuCursor = 0
    @State private var battleCursor = 0
    @State private var starterCursor = 0
    @State private var shopNotice: String?
    @State private var learnedMoveNotice: String?
    @State private var deferredLearningID: Int?
    @State private var evolutionTask: Task<Void, Never>?
    @State private var evolutionKeyMonitor: Any?
    @State private var isEvolving = false
    @State private var showsEvolvedSprite = false
    @State private var usesWhiteSilhouette = false
    @State private var flashesWhite = false
    @State private var completedEvolutionName: String?
    @State private var completionBurst = false
    @State private var showsPetCompletionEffect = false

    public init(
        tokenUsageStore: UsageStore,
        movePet: @escaping (CGSize) -> Void = { _ in },
        sprite: @escaping (String) -> NSImage? = { _ in nil },
        spriteMetrics: @escaping (String) -> SpriteDisplayMetrics? = { _ in nil },
        menuIcon: @escaping (String) -> NSImage? = { _ in nil },
        updateState: AppUpdateDisplayState = .init(),
        onCheckUpdates: @escaping (Bool) -> Void = { _ in },
        onInstallUpdate: @escaping () -> Void = {}, onDismissUpdate: @escaping () -> Void = {}, onCancelUpdate: @escaping () -> Void = {}
    ) {
        _store = ObservedObject(wrappedValue: tokenUsageStore)
        self.updateState = updateState; self.onCheckUpdates = onCheckUpdates
        self.onInstallUpdate = onInstallUpdate; self.onDismissUpdate = onDismissUpdate; self.onCancelUpdate = onCancelUpdate
        self.movePet = movePet
        self.sprite = sprite
        self.menuIcon = menuIcon
        self.spriteMetrics = spriteMetrics
    }

    public var body: some View {
        Button {
            showsStatus.toggle()
        } label: {
            ZStack(alignment: .center) {
                if let pet = store.game.active {
                    if showsPetCompletionEffect {
                        Circle()
                            .fill(.white.opacity(0.85))
                            .frame(width: 76, height: 76)
                            .blur(radius: 6)
                        Circle()
                            .stroke(.white, lineWidth: 4)
                            .frame(width: 60, height: 60)
                            .scaleEffect(completionBurst ? 1.5 : 0.4)
                            .opacity(completionBurst ? 0 : 1)
                    }
                    desktopPetSprite(pet.name)
                    if showsPetCompletionEffect {
                        Image(systemName: "sparkles")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .mint, radius: 4)
                            .offset(x: 32, y: -32)
                    }
                } else {
                    Image(systemName: "questionmark.circle.fill")
                        .font(.system(size: 45))
                        .foregroundStyle(.yellow)
                        .frame(width: 88, height: 88)
                }
                if store.game.active?.progression.pendingEvolution != nil {
                    evolutionAlert
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(6)
                } else if store.game.pendingEncounter != nil {
                    encounterAlert
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(6)
                }
            }
            .frame(width: 112, height: 112)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(petAccessibilityLabel)
        .contextMenu {
            Button("앱 종료") { NSApp.terminate(nil) }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 5)
                .onChanged { _ in
                    let pointer = NSEvent.mouseLocation
                    movePet(
                        dragTracker.delta(
                            for: CGSize(width: pointer.x, height: pointer.y)
                        )
                    )
                }
                .onEnded { _ in dragTracker.reset() }
        )
        .pixelGamePanel(isPresented: $showsStatus, dualScreen: usesBattleCanvas && !updateState.visible && !updateState.blocksGameplay) {
            Group {
                if updateState.visible || updateState.blocksGameplay {
                    HGSSAppUpdateView(state: updateState, onInstall: onInstallUpdate, onRetry: { onCheckUpdates(true) },
                                      onLater: onDismissUpdate, onCancel: onCancelUpdate)
                } else {
                    statusContent
                        .disabled(store.gameCommandInFlight || store.accountOperationInFlight)
                }
            }
            .frame(width: 512, height: usesBattleCanvas && !updateState.visible && !updateState.blocksGameplay ? 768 : 384)
        }
        .onAppear {
            if store.game.active == nil { showsStatus = true }
        }
        .task(id: battlePlaybackKey) { await playBattlePresentation() }
        .task(id: battleEntranceKey) { await playBattleEntrance() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didHideNotification)) { _ in battleSurfaceAvailable = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didUnhideNotification)) { _ in battleSurfaceAvailable = true }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)) { _ in battleSurfaceAvailable = false }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in battleSurfaceAvailable = true }
        .onChange(of: store.game.active?.id) { _, id in
            if id == nil {
                evolutionTask?.cancel()
                removeEvolutionKeyMonitor()
                isEvolving = false
                completedEvolutionName = nil
                showsPetCompletionEffect = false
                learnedMoveNotice = nil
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
            if store.game.pokemon.contains(where: { $0.learning?.pending.isEmpty == false }) {
                showsStatus = true
            }
        }
        .onChange(of: store.game.active?.moves) { old, new in
            guard let old, let new, let pet = store.game.active else { return }
            let added = new.filter { move in !old.contains(where: { $0.name == move.name }) }
            guard !added.isEmpty else { return }
            learnedMoveNotice = "\(LearningText.subject(PokemonDisplayName.name(for: pet.name))) 새로\n\(LearningText.object(added.map { MoveDisplayName.name(for: $0) }.joined(separator: ", "))) 배웠다!"
            showsStatus = true
        }
        .onAppear { if let route = store.notificationRoute { applyNotificationRoute(route) } }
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
                if isEvolving { cancelEvolution() }
            }
        }
    }

    private var evolutionAlert: some View {
        Text("오잉..?")
            .font(.system(size: 11, weight: .black, design: .monospaced))
            .fixedSize()
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.white, in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).stroke(.black, lineWidth: 2) }
            .shadow(color: .black.opacity(0.35), radius: 0, x: 2, y: 2)
            .accessibilityLabel("진화할 수 있습니다")
    }

    private var petAccessibilityLabel: String {
        let petName = store.game.active?.name ?? "펫"
        return store.isAgentActive ? "AI와 함께 작업 중인 \(petName)" : petName
    }

    private var encounterAlert: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3)
                .fill(.white)
                .frame(width: 28, height: 27)
                .overlay {
                    RoundedRectangle(cornerRadius: 3).stroke(.black, lineWidth: 2)
                }
            Text("!")
                .font(.system(size: 21, weight: .black, design: .monospaced))
                .foregroundStyle(.red)
        }
        .overlay(alignment: .bottomLeading) {
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 9))
                .foregroundStyle(.white)
                .offset(x: 3, y: 7)
        }
        .accessibilityLabel("야생 포켓몬이 나타났습니다")
    }

    @ViewBuilder
    private func spriteView(_ name: String, size: CGFloat, maxWidth: CGFloat? = nil) -> some View {
        if let image = sprite(name) {
            let width = maxWidth ?? size
            let scale = maxWidth.map { maxWidth in
                EvolutionSpriteSizing.scale(for: name, canvas: CGSize(width: maxWidth, height: size)) {
                    spriteMetrics($0) ?? sprite($0).map { image in
                        SpriteDisplayMetrics(size: image.size, opaquePixels: Int(image.size.width * image.size.height))
                    }
                }
            } ?? 1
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

    private func desktopPetSprite(_ name: String) -> some View {
        let isDancing = store.isAgentActive && !reduceMotion
        return Group {
            if let image = sprite(name) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            } else {
                Text(String(name.prefix(1)))
            }
        }
            .frame(width: 88, height: 80)
            .offset(y: 8)
            .offset(y: isDancing ? -6 : 0)
            .rotationEffect(.degrees(isDancing ? 4 : 0))
            .animation(
                isDancing
                    ? .easeInOut(duration: 0.18).repeatForever(autoreverses: true)
                    : .easeOut(duration: 0.16),
                value: isDancing
            )
    }

    private var popoverPrompt: String {
        if showsMainMenu { return "무엇을 할까요?" }
        if selectedRecoveryItem != nil { return store.recoveryMessage ?? "어느 포켓몬에게 사용할까요?" }
        switch destination {
        case .party: return showsPartySummary ? "포켓몬의 상태를 확인해 주세요." : "포켓몬을 선택해 주세요."
        case .store: return "어떤 도구를 구입할까요?"
        case .bag: return "사용할 도구를 선택해 주세요."
        case .battle: return "다음 행동을 선택해 주세요."
        case .badges: return "모은 배지를 확인해 주세요."
        case .account: return "연결 상태를 확인해 주세요."
        }
    }

    private var usesItemCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && (destination == .bag || destination == .store)
    }

    private var usesPartyCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && !showsPartySummary && !store.game.pokemon.isEmpty
    }

    private var usesSummaryCanvas: Bool {
        !showsMainMenu && selectedRecoveryItem == nil && destination == .party && showsPartySummary
    }

    private var usesBattleCanvas: Bool {
        !showsMainMenu && destination == .battle && !isEvolving && completedEvolutionName == nil
        && (store.pvpBattle != nil || battleFrame != nil || store.battlePresentation != nil || store.game.battle != nil || store.game.pendingEncounter != nil)
    }

    private var statusContent: some View {
        VStack(spacing: usesItemCanvas || usesBattleCanvas ? 0 : 4) {
            if isEvolving, let evolution = store.game.active?.progression.pendingEvolution {
                evolutionScene(evolution)
            } else if let completedEvolutionName {
                evolutionCompletionScene(completedEvolutionName)
            } else {
            if store.game.active?.progression.pendingEvolution != nil && !usesBattleCanvas {
                Button("진화 시작") { startEvolution() }
                    .disabled(store.game.battle != nil || store.gameCommandInFlight)
            }
            if !usesItemCanvas && !usesPartyCanvas && !usesSummaryCanvas && !usesBattleCanvas {
            HStack {
                HStack(spacing: 8) {
                    HGSSMenuIcon(resource: showsMainMenu ? PopoverDestination.allCases[menuCursor].icon : destination.icon)
                    Text(showsMainMenu ? PopoverDestination.allCases[menuCursor].title : destination.title)
                        .font(HGSS.font(16, bold: true))
                }
                Spacer()
                Button(showsMainMenu ? "화면으로" : "메뉴") { showsMainMenu.toggle() }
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
                        HGSSMenuButtonLabel(title: item.title, icon: item.icon)
                        .pixelPanel(fill: PopoverDestination.allCases[menuCursor] == item ? Color(red: 0.04, green: 0.48, blue: 0.29) : Color(red: 0.08, green: 0.68, blue: 0.39), lineWidth: 1)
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
            } else if usesSummaryCanvas {
                partyContent
            } else if usesItemCanvas || usesBattleCanvas {
                Group {
                    if usesBattleCanvas { battleContent }
                    else if destination == .bag { bagContent } else { storeContent }
                }
                .overlay(alignment: .topTrailing) {
                    if !usesBattleCanvas {
                    HStack {
                        Button("메뉴") { showsMainMenu = true }
                    }
                    .padding(8)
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
                        case .account:
                            if showsBattleInvitations {
                                BattleInvitationPanel(owner: store.invitationOwnerID, invitations: store.battleInvitations,
                                    busy: store.invitationBusy, message: store.invitationMessage,
                                    onSend: { id in Task { await store.sendBattleInvitation(to: id) } },
                                    onRespond: { id, status in Task { await store.respondBattleInvitation(id, status: status) } },
                                    onRefresh: { Task { await store.refreshBattleInvitations(force: true) } },
                                    onBack: { showsBattleInvitations = false })
                                if store.pvpBattle != nil {
                                    Button("통신대전으로") { destination = .battle; showsBattleInvitations = false }
                                }
                            } else { accountContent }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            }
            if !usesItemCanvas && !usesSummaryCanvas && !usesBattleCanvas {
            HGSSPromptBar(text: popoverPrompt) {
                    if selectedRecoveryItem != nil { selectedRecoveryItem = nil }
                    else if showsPartySummary { showsPartySummary = false }
                    else { showsMainMenu = true }
            }
            .padding(4)
            }
            }
        }
        .padding(usesItemCanvas || usesPartyCanvas || usesSummaryCanvas || usesBattleCanvas ? 0 : 4)
        .background(HGSS.aqua)
        .overlay { Rectangle().stroke(HGSS.slate, lineWidth: 2) }
        .font(HGSS.font(16))
        .buttonStyle(HGSSButtonStyle())
        .environment(\.colorScheme, .light)
        .overlay {
            if let id = notificationEvolutionTarget, let pet = store.game.pokemon.first(where: { $0.id == id }), pet.progression.pendingEvolution != nil {
                VStack(spacing: 12) {
                    Text("\(LearningText.nominative(PokemonDisplayName.name(for: pet.name))) 진화를 하고 싶어요!").font(HGSS.text())
                    if pet.id == store.game.activeID {
                        Button("진화 화면 열기") { notificationEvolutionTarget = nil; destination = .battle; startEvolution() }
                            .disabled(store.game.battle != nil || store.gameCommandInFlight)
                    } else {
                        Text("대표 펫으로 선택한 뒤 진화를 시작할 수 있어요.").font(HGSS.font(16))
                        Button("대표 펫으로 변경") { store.chooseActive(pet.id) }.disabled(store.game.battle != nil || store.gameCommandInFlight)
                    }
                    Button("나중에") { notificationEvolutionTarget = nil }
                }.padding(20).frame(width: 440).background(HGSS.paper)
                    .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
            } else if let message = routeMessage {
                VStack(spacing: 12) { Text(message).font(HGSS.text()); Button("확인") { routeMessage = nil } }
                    .padding(20).frame(width: 440).background(HGSS.paper)
            } else if store.game.battle == nil, !isEvolving,
               let pet = store.game.pokemon.first(where: { $0.id == notificationLearningTarget && $0.learning?.pending.first != nil }) ?? store.game.pokemon.first(where: { $0.learning?.pending.first != nil }),
               let move = pet.learning?.pending.first, move.moveId != deferredLearningID {
                MoveLearningPanel(pokemon: pet, move: move,
                    onLearn: { id, slot in store.chooseLearnedMove(pokemonID: pet.id, moveID: id, replacing: slot) },
                    onLater: { deferredLearningID = move.moveId }, feedback: store.battleFeedback)
            } else if let learnedMoveNotice {
                VStack(spacing: 16) {
                    Text(learnedMoveNotice).font(HGSS.text())
                    Button("확인") { self.learnedMoveNotice = nil }
                }
                .padding(20).frame(width: 440)
                .background(HGSSFrame().fill(HGSS.paper))
                .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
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
        .confirmationDialog("관장전을 포기하시겠습니까?", isPresented: $showsGymForfeitConfirmation, titleVisibility: .visible) {
            Button("포기하고 패배 처리", role: .destructive) { store.forfeitGym(); battleMenu = "main" }
            Button("계속 싸운다", role: .cancel) {}
        } message: {
            Text("배지는 지급되지 않습니다. 회복 후 같은 관장에게 다시 도전할 수 있습니다.")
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
            Button("취소", role: .cancel) { rosterReleaseChoice = nil }
        }
    }

    private func navigate(to target: PopoverDestination) {
        menuCursor = PopoverDestination.allCases.firstIndex(of: target) ?? 0
        selectedRecoveryItem = nil
        showsPartySummary = false
        bagRecoveryOnly = false
        battleCursor = 0
        destination = target
        showsMainMenu = false
    }

    private func applyNotificationRoute(_ route: GameNotificationRoute) {
        showsStatus = true
        guard !updateState.blocksGameplay else { return }
        showsMainMenu = false; selectedRecoveryItem = nil; routeMessage = nil
        notificationLearningTarget = nil; notificationEvolutionTarget = nil
        switch route.kind {
        case .encounter:
            destination = .battle
            if store.game.pendingEncounter?.pokemon.id != route.targetId { routeMessage = "이미 지나간 만남이에요. 현재 모험을 확인해 주세요." }
        case .invitation:
            destination = .account; showsBattleInvitations = true
            if !store.battleInvitations.contains(where: { $0.id == route.targetId && $0.isPending() }) { routeMessage = "이미 처리되었거나 만료된 도전장이에요." }
        case .evolution, .learning:
            destination = .party; selectedPartyID = route.targetId; showsPartySummary = true
            guard let pet = store.game.pokemon.first(where: { $0.id == route.targetId }) else { routeMessage = "현재 파티에 없는 포켓몬이에요."; return }
            if route.kind == .evolution {
                if pet.progression.pendingEvolution != nil { notificationEvolutionTarget = pet.id }
                else { routeMessage = "이미 처리된 진화 소식이에요." }
            } else {
                if pet.learning?.pending.isEmpty == false { deferredLearningID = nil; notificationLearningTarget = pet.id }
                else { routeMessage = "이미 처리된 기술 학습 소식이에요." }
            }
        }
    }

    private func handleGameKey(_ key: GameKey) -> Bool {
        guard !store.gameCommandInFlight, !showsGymForfeitConfirmation else { return false }
        if notificationEvolutionTarget != nil || routeMessage != nil {
            if key == .cancel || key == .back { notificationEvolutionTarget = nil; routeMessage = nil }
            if case .pocket = key { return false }
            return true
        }
        if rosterReleaseChoice != nil {
            if key == .cancel || key == .back { rosterReleaseChoice = nil; return true }
            return false // Native confirmation keeps its own keyboard/focus semantics.
        }
        if isEvolving || completedEvolutionName != nil {
            if key == .cancel { showsStatus = false; return true }
            return false
        }
        if case .destination(let index) = key, PopoverDestination.allCases.indices.contains(index) {
            navigate(to: PopoverDestination.allCases[index])
            return true
        }
        if key == .menu { menuCursor = PopoverDestination.allCases.firstIndex(of: destination) ?? 0; showsMainMenu = true; return true }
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
                if key == .confirm { store.chooseStarter(["Bulbasaur", "Charmander", "Squirtle"][starterCursor]) }
                else {
                    switch key {
                    case .up, .down, .left, .right, .number:
                        starterCursor = GameGridNavigation.move(key, index: starterCursor, count: 3, columns: 3)
                    default: return false
                    }
                }
            } else {
                let index = members.firstIndex { $0.id == selectedPartyID } ?? 0
                if key == .confirm { selectedPartyID = members[index].id; showsPartySummary = true }
                else {
                    switch key {
                    case .up, .down, .left, .right, .number:
                        selectedPartyID = members[GameGridNavigation.move(key, index: index, count: members.count)].id
                    default: return false
                    }
                }
            }
            return true
        }
        if destination == .battle, isGymBattle,
           battleMenu == "party" || store.game.battle?.gym?.awaitingSwitch == true {
            guard !isBattlePlaying else { return true }
            let members = store.game.pokemon
            let selectable = members.indices.filter { members[$0].hp > 0 && members[$0].id != store.game.activeID }
            guard let first = selectable.first else { return true }
            if !selectable.contains(battleCursor) { battleCursor = first }
            if key == .confirm {
                store.switchGym(to: members[battleCursor].id); battleMenu = "main"; battleCursor = 0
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
            guard store.game.pendingEncounter != nil || store.game.battle != nil else { return false }
            if key == .confirm { activateBattleSelection(pet) }
            else {
                switch key {
                case .up, .down, .left, .right, .number:
                    battleCursor = GameGridNavigation.move(key, index: selectedBattleSlot(pet), count: battleOptionCount(pet),
                                                           selectable: enabledBattleSlots(pet))
                default: return false
                }
            }
            return true
        }
        return false
    }

    private func canUseBattleStruggle(_ pet: GamePokemon) -> Bool {
        isGymBattle ? GymMoveEligibility.canUseStruggle(pet.moves) : pet.moves.allSatisfy { $0.pp == 0 }
    }

    private func battleOptionCount(_ pet: GamePokemon) -> Int {
        if store.battleControlledElsewhere { return 1 }
        if store.game.pendingEncounter != nil { return 2 }
        return battleMenu == "moves" ? pet.moves.count + (canUseBattleStruggle(pet) ? 2 : 1) : 4
    }

    private func enabledBattleSlots(_ pet: GamePokemon) -> [Int] {
        if store.battleControlledElsewhere { return [0] }
        if store.game.pendingEncounter != nil { return [0, 1] }
        if battleMenu == "moves" {
            var slots = pet.moves.indices.filter { pet.hp > 0 && pet.moves[$0].pp > 0 && (isGymBattle ? GymMoveEligibility.isExecutable(pet.moves[$0]) : pet.moves[$0].supported != false) }
            if canUseBattleStruggle(pet), pet.hp > 0 { slots.append(pet.moves.count) }
            slots.append(battleOptionCount(pet) - 1) // Returning never executes a move.
            return slots
        }
        var enabled = pet.hp > 0 ? [0, 1, 3] : [1, 3]
        if isGymBattle || store.game.activitySyncVersion == 1 { enabled.append(2) }
        return enabled.sorted()
    }

    private func selectedBattleSlot(_ pet: GamePokemon) -> Int {
        let enabled = enabledBattleSlots(pet)
        return enabled.contains(battleCursor) ? battleCursor : enabled.first ?? 0
    }

    private func activateBattleSelection(_ pet: GamePokemon) {
        guard !isBattlePlaying, !store.gameCommandInFlight else { return }
        if store.battleControlledElsewhere { store.takeBattleControl(); return }
        let index = selectedBattleSlot(pet)
        if store.game.pendingEncounter != nil {
            if index == 0 { battleMenu = "main"; store.startBattle() } else { store.runAway() }
        } else if battleMenu == "moves" {
            if index < pet.moves.count { store.useMove(at: index) }
            else if index == battleOptionCount(pet) - 1 { battleMenu = "main"; battleCursor = 0 }
            else { store.useMove(at: -1) }
        } else {
            switch index {
            case 0: battleMenu = "moves"; battleCursor = 0
            case 1: battleMenu = "bag"
            case 2:
                if isGymBattle { showsGymForfeitConfirmation = true }
                else if store.game.activitySyncVersion == 1 { store.runAway() }
            case 3:
                if isGymBattle { battleMenu = "party"; battleCursor = 0 } else { destination = .party }
            default: break
            }
        }
    }

    private var partyContent: some View {
      Group {
        if showsPartySummary, let selected = store.game.pokemon.first(where: { $0.id == selectedPartyID }) {
            PartyPokemonSummaryView(pokemon: selected, sprite: sprite(selected.name),
                isActive: selected.id == store.game.activeID,
                onBack: { showsPartySummary = false },
                onHeal: { bagRecoveryOnly = true; destination = .bag },
                onChooseActive: { store.chooseActive(selected.id) },
                canChooseActive: store.game.battle == nil,
                onLearn: { moveID, slot in store.chooseLearnedMove(pokemonID: selected.id, moveID: moveID, replacing: slot) },
                learningFeedback: store.battleFeedback)
        } else {
        VStack(alignment: .leading, spacing: 6) {
            if store.game.pokemon.isEmpty {
                starterSelection
            } else {
                HGSSPartyGrid(maximum: store.rosterMaximumPokemonCount) { partySlot(at: $0) }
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
            Button { selectedPartyID = pokemon.id; showsPartySummary = true } label: {
                partyCard(pokemon, isSelected: selectedPartyID == pokemon.id, isLead: index == 0)
            }
            .buttonStyle(.plain)
        } else {
            HGSSPartyArtwork(name: "party-empty")
                .frame(width: HGSS.ds(128), height: HGSS.ds(48))
                .accessibilityLabel("빈 포켓몬 슬롯")
        }
    }

    private func partyCard(_ pokemon: GamePokemon, isSelected: Bool, isLead: Bool) -> some View {
        HGSSPartyCard(pokemon: pokemon, isSelected: isSelected, isActive: pokemon.id == store.game.activeID, isLead: isLead) {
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
        }.frame(width: size, height: size).accessibilityLabel(name)
    }

    private var starterSelection: some View {
        VStack(spacing: 12) {
            Text("스타팅 포켓몬을 선택하세요").font(HGSS.font(14, bold: true))
            HStack(spacing: 8) {
            ForEach(["Bulbasaur", "Charmander", "Squirtle"], id: \.self) { name in
                Button {
                    starterCursor = ["Bulbasaur", "Charmander", "Squirtle"].firstIndex(of: name) ?? 0
                    store.chooseStarter(name)
                } label: {
                    VStack(spacing: 6) {
                        menuIconView(name)
                        Text(name == "Bulbasaur" ? "이상해씨" : name == "Charmander" ? "파이리" : "꼬부기")
                            .font(HGSS.font(16))
                    }
                    .frame(maxWidth: .infinity)
                }
                    .buttonStyle(HGSSButtonStyle(selected: ["Bulbasaur", "Charmander", "Squirtle"][starterCursor] == name))
                    .font(HGSS.font(14))
            }
            }
        }
    }

    @ViewBuilder
    private var rosterResolutionContent: some View {
        if store.game.requiresRosterCapacityResolution(maximumPokemonCount: store.rosterMaximumPokemonCount) {
            Divider()
            if let pending = store.game.pendingCapturedPokemon {
                Text("새로 잡은 \(pending.name)을 보관하려면 한 마리를 놓아주세요")
                    .font(HGSS.font(14, bold: true))
                HStack {
                    Button("새 포켓몬 놓아주기", role: .destructive) { rosterReleaseChoice = pending.id }
                    ForEach(store.game.pokemon) { pokemon in
                        Button("\(pokemon.name) 교체") { rosterReleaseChoice = pokemon.id }
                            .font(HGSS.font(14))
                    }
                }
            } else {
                Text("서버 정책 한도를 초과했습니다. 포켓몬을 선택해 정리해 주세요.")
                    .font(HGSS.font(14, bold: true))
                ForEach(store.game.pokemon) { pokemon in
                    Button("\(pokemon.name) 놓아주기", role: .destructive) { rosterReleaseChoice = pokemon.id }
                        .font(HGSS.font(14))
                }
            }
        }
    }

    private var battlePlaybackKey: String {
        "\(updateState.visible)-\(updateState.blocksGameplay)-\(store.battlePresentation?.id.uuidString ?? "none")-\(showsStatus)-\(destination.rawValue)-\(showsMainMenu)-\(selectedRecoveryItem != nil)-\(battleSurfaceAvailable)-\(reduceMotion)"
    }

    private var battleEntranceKey: String {
        let opponent = store.game.pendingEncounter?.pokemon.id ?? store.game.battle?.wild.id
        return "\(store.gameCommandInFlight)-\(store.gymEntranceOpponentID?.uuidString ?? "none")-\(opponent?.uuidString ?? "none")-\(showsStatus)-\(usesBattleCanvas)-\(battleSurfaceAvailable)-\(store.battlePresentation?.id.uuidString ?? "none")-\(reduceMotion)"
    }

    @MainActor
    private func playBattleEntrance() async {
        guard showsStatus, usesBattleCanvas, battleSurfaceAvailable, !store.gameCommandInFlight, store.battlePresentation == nil,
              let player = store.game.active,
              let opponent = store.game.pendingEncounter?.pokemon ?? store.game.battle?.wild,
              enteredOpponents.insert(opponent.id).inserted else { return }
        let timeline = BattleEntranceTimeline(player: player, opponent: opponent, reducedMotion: reduceMotion,
            mode: isGymBattle ? .trainer : .wild)
        defer {
            entranceFrame = nil; gymLeaderFrame = nil
            store.acknowledgeGymEntrance(opponent.id)
        }
        if store.gymEntranceOpponentID == opponent.id, let badge = store.game.battle?.gym?.badge {
            let leader = GymLeaderTimeline(gymId: badge.rawValue, leaderName: badge.leaderName, reducedMotion: reduceMotion)
            do {
                for tick in 0...leader.totalFrames {
                    try Task.checkCancellation()
                    entranceFrame = canonicalBattleFrame(player: player, opponent: opponent)
                    gymLeaderFrame = leader.frame(at: tick)
                    try await Task.sleep(for: .nanoseconds(16_666_667))
                }
            } catch { return }
            gymLeaderFrame = nil
            return
        }
        do {
            for frame in 0...timeline.totalFrames {
                try Task.checkCancellation()
                var value = timeline.frame(at: frame)
                value.weather = store.game.battle?.weather
                value.weatherMotion = !reduceMotion
                entranceFrame = value
                try await Task.sleep(for: .nanoseconds(16_666_667))
            }
        } catch { /* Interrupted entries remain consumed; reopening shows canonical state. */ }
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
            for frame in 0...timeline.totalFrames {
                try Task.checkCancellation()
                battleFrame = timeline.frame(at: frame)
                try await Task.sleep(for: .nanoseconds(16_666_667))
            }
            if let gymId = presentation.gymId, let badge = GymBadge(rawValue: gymId), store.game.battle == nil {
                let won = store.game.gymProgress?.clearedBadges.contains(gymId) == true
                let result = GymLeaderTimeline(gymId: gymId, leaderName: badge.leaderName,
                    reducedMotion: reduceMotion, result: won)
                for tick in 0..<result.totalFrames {
                    try Task.checkCancellation()
                    gymLeaderFrame = result.frame(at: tick)
                    try await Task.sleep(for: .nanoseconds(16_666_667))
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
        } else if let evolution = store.game.active?.progression.pendingEvolution, isEvolving { evolutionScene(evolution) }
        else if let completedEvolutionName { evolutionCompletionScene(completedEvolutionName) }
        else if let pet = battleFrame?.player ?? entranceFrame?.player ?? store.battlePresentation?.player ?? store.game.active,
                let opponent = battleFrame?.opponent ?? entranceFrame?.opponent ?? store.battlePresentation?.opponent ?? store.game.battle?.wild ?? store.game.pendingEncounter?.pokemon {
            VStack(spacing: 0) {
                HGSSBattleScene(frame: battleFrame ?? entranceFrame ?? canonicalBattleFrame(player: pet, opponent: opponent),
                    sprite: sprite, message: battleMessage, mode: isGymBattle ? .trainer : .wild, partyCount: store.game.pokemon.count, leaderFrame: gymLeaderFrame)
                if let item = selectedRecoveryItem {
                    recoverySelection(item).frame(width: 512, height: 384)
                } else if isGymBattle && (battleMenu == "party" || store.game.battle?.gym?.awaitingSwitch == true), !isBattlePlaying, !store.battleControlledElsewhere {
                    gymPartyPicker
                } else if battleMenu == "bag", !isBattlePlaying, store.game.battle != nil, !store.battleControlledElsewhere {
                    battleInventory
                } else {
                    battleControls(pet)
                }
            }
            .frame(width: 512, height: 768)
            .background(HGSS.paper)
        } else {
            Text(store.battleFeedback ?? (store.game.message.isEmpty ? "야생 포켓몬을 기다리고 있습니다." : store.game.message))
                .font(HGSS.text(.secondary)).padding(12)
        }
    }

    private func canonicalBattleFrame(player: GamePokemon, opponent: GamePokemon) -> BattleAnimationFrame {
        var frame = BattleAnimationFrame(player: player, opponent: opponent)
        frame.weather = store.game.battle?.weather
        frame.weatherMotion = !reduceMotion
        return frame
    }

    private var isBattlePlaying: Bool {
        battleFrame != nil || entranceFrame != nil || store.battlePresentation != nil
    }

    private var battleMessage: String {
        if let gymLeaderFrame, !gymLeaderFrame.message.isEmpty { return gymLeaderFrame.message }
        if let frame = battleFrame ?? entranceFrame, !frame.message.isEmpty { return frame.message }
        if store.gameCommandInFlight { return "서버 응답을 기다리고 있습니다." }
        if let feedback = store.battleFeedback { return MoveDisplayName.localizeKnownNames(in: feedback) }
        if store.battleControlledElsewhere { return "다른 기기에서 배틀 중입니다." }
        if store.game.battle != nil { return MoveDisplayName.localizeKnownNames(in: store.game.battle?.log ?? "다음 행동을 선택해 주세요.") }
        return "야생 포켓몬이 나타났다!"
    }

    private func battleControls(_ pet: GamePokemon) -> some View {
        let waiting = isBattlePlaying || store.gameCommandInFlight
        let mode: HGSSBattleCommandScreen.Mode = waiting ? .waiting :
            store.battleControlledElsewhere ? .takeover :
            store.game.pendingEncounter != nil ? .pendingEncounter : battleMenu == "moves" ? .moves : .main
        return HGSSBattleCommandScreen(
            mode: mode, moves: pet.moves,
            struggleAvailable: isGymBattle ? GymMoveEligibility.canUseStruggle(pet.moves) : nil, trainerBattle: isGymBattle, selectedIndex: selectedBattleSlot(pet),
            partyCount: store.game.pokemon.count, opponentPartyCount: store.game.battle?.gym?.remainingCount,
            canAct: !waiting, canFight: pet.hp > 0 && store.game.battle?.gym?.awaitingSwitch != true,
            canRun: isGymBattle || store.game.activitySyncVersion == 1 || store.game.pendingEncounter != nil,
            runDisabledReason: "이 저장본은 배틀 도주를 지원하지 않습니다.",
            runTitle: isGymBattle ? "포기" : "도망",
            partyHelp: isGymBattle ? "포켓몬을 교대합니다. 자발 교대는 상대 턴을 소비합니다." : "포켓몬 정보를 확인합니다.",
            unavailableMoveReason: isGymBattle ? "이 기술은 현재 관장전에서 사용할 수 없습니다." : nil,
            message: isBattlePlaying ? "잠시 기다려 주세요" : nil,
            onFight: { battleMenu = "moves"; battleCursor = 0 },
            onBag: { battleMenu = "bag" },
            onRun: { if isGymBattle { showsGymForfeitConfirmation = true } else { store.runAway() } },
            onParty: { if isGymBattle { battleMenu = "party"; battleCursor = 0 } else { destination = .party } },
            onStart: { battleMenu = "main"; store.startBattle() }, onTakeControl: { store.takeBattleControl() },
            onMove: { store.useMove(at: $0) },
            onCancel: {
                if battleMenu == "moves" { battleMenu = "main"; battleCursor = 0 }
                else { showsMainMenu = true }
            })
    }

    private var isGymBattle: Bool { store.game.battle?.gym != nil || store.battlePresentation?.gymId != nil }

    private var gymPartyPicker: some View {
        HGSSGymPartyPicker(pokemon: store.game.pokemon, activeID: store.game.activeID,
            selectedIndex: battleCursor, forced: store.game.battle?.gym?.awaitingSwitch == true,
            busy: store.gameCommandInFlight, sprite: sprite,
            onSwitch: { id in store.switchGym(to: id); battleMenu = "main"; battleCursor = 0 },
            onCancel: { battleMenu = "main"; battleCursor = 0 },
            onForfeit: { showsGymForfeitConfirmation = true })
    }

    private var battleInventory: some View {
        HGSSItemBrowser(categories: InventoryCategory.allCases, category: $bagCategory,
            entries: store.game.inventory.items(in: bagCategory).map { item in
                .init(item: item, detail: "×\(store.game.inventory.quantity(of: item))",
                    explanation: isGymBattle && item.category == .balls ? "관장 포켓몬은 포획할 수 없습니다." : item.effectDescription,
                    actionTitle: "사용한다", canAct: item != .ppUp && !(isGymBattle && item.category == .balls))
            }, money: nil, notice: nil, emptyMessage: "이 포켓에는 도구가 없습니다.", emptyAction: nil,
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

    private var accountContent: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 10) {
            Button("업데이트 확인") { onCheckUpdates(true) }
            Text(store.notificationStatus).font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("알림 허용") { Task { await store.refreshNotificationPermission(request: true) } }
                Button("알림 설정") { store.openNotificationSettings() }
                if store.isSignedIn {
                    Button("배틀 신청") { showsBattleInvitations = true; Task { await store.refreshBattleInvitations(force: true) } }
                }
            }
            if let message = store.notificationMessage { Text(message).font(HGSS.font(14)) }
            Text(store.isSignedIn ? "계정 연결됨" : "계정 연결")
                .font(HGSS.font(18, bold: true))
            Text(store.isSignedIn ? "GitHub · 포켓몬과 저장 데이터를 동기화합니다." : "로그인하고 다른 기기에서도 모험을 이어가세요.")
                .font(HGSS.font(14)).foregroundStyle(HGSS.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !store.isSignedIn {
                ProviderLoginButton(providerName: "GitHub", isLoading: isSigningIn, action: {
                    isSigningIn = true
                    Task {
                        await store.signInAndSync()
                        isSigningIn = false
                    }
                }, icon: { PixelGitHubIcon() })
            } else {
                HStack(spacing: 8) {
                    PixelGitHubIcon().frame(width: 24, height: 24)
                    Text("GitHub 연결됨").font(HGSS.font(14))
                }
                .padding(8).background(HGSS.darkGreen).foregroundStyle(.white)
            }
            if let syncStatus = store.syncStatus { Text(syncStatus).font(HGSS.font(14)).foregroundStyle(.secondary) }
            if let message = store.accountMessage { Text(message).font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true) }
            if store.hasSyncConflict {
                Text("다른 기기에서 저장이 변경되었습니다").font(.caption.weight(.semibold))
                HStack { Button("이 기기 저장 사용") { store.resolveSyncConflict(useServer: false) }; Button("서버 저장 사용") { store.resolveSyncConflict(useServer: true) } }
            }
            if store.isSignedIn {
                HStack {
                    Button("로그아웃") { accountConfirmation = false }
                    Button("회원탈퇴", role: .destructive) { accountConfirmation = true }
                }
                .disabled(store.accountOperationInFlight || store.gameCommandInFlight)
                if store.accountOperationInFlight { ProgressView("처리 중…") }
                Button(showsDeviceSessions ? "기기 목록 닫기" : "연결된 기기 관리") {
                    showsDeviceSessions.toggle()
                    if showsDeviceSessions { Task { await store.refreshDeviceSessions() } }
                }
                if showsDeviceSessions {
                    ForEach(store.deviceSessions) { device in
                        HStack { Text(device.deviceName).font(HGSS.font(14)); Spacer(); Button("해제") { Task { await store.revokeDeviceSession(device.id) } }.font(HGSS.font(14)) }
                    }
                }
            }
        }
        }
        .confirmationDialog(accountConfirmation == true ? "회원탈퇴하시겠습니까?" : "로그아웃하시겠습니까?",
            isPresented: Binding(get: { accountConfirmation != nil }, set: { if !$0 { accountConfirmation = nil } }),
            titleVisibility: .visible) {
                Button(accountConfirmation == true ? "계정과 저장 데이터 삭제" : "로그아웃", role: .destructive) {
                    let deleting = accountConfirmation == true
                    accountConfirmation = nil
                    Task { await store.endAccountSession(deletingAccount: deleting) }
                }
                Button("취소", role: .cancel) { accountConfirmation = nil }
            } message: {
                Text(accountConfirmation == true
                    ? "서버 계정·저장·모든 기기 인증이 삭제됩니다. 이 Mac의 펫도 초기화됩니다. 다른 기기의 로컬 파일은 남을 수 있습니다. GitHub 계정은 삭제되지 않습니다."
                    : "이 기기의 동기화를 해제합니다. 펫과 진행 상태는 이 Mac에 남습니다.")
            }
    }

    private var rosterReleaseDialogTitle: String {
        guard let id = rosterReleaseChoice else { return "포켓몬 놓아주기" }
        if let pending = store.game.pendingCapturedPokemon, id == pending.id {
            return "새로 잡은 \(pending.name)을 놓아줄까요?"
        }
        let name = store.game.pokemon.first(where: { $0.id == id })?.name ?? "포켓몬"
        return "\(name)을 놓아줄까요?"
    }

    private var rosterReleaseActionTitle: String {
        guard let id = rosterReleaseChoice else { return "놓아주기" }
        if let pending = store.game.pendingCapturedPokemon, id == pending.id { return "새 포켓몬 놓아주기" }
        if let pending = store.game.pendingCapturedPokemon { return "기존 포켓몬 놓아주고 \(pending.name) 등록" }
        return "포켓몬 놓아주기"
    }

    private var badgeCaseContent: some View {
        HGSSGymChallengeView(game: store.game, signedIn: store.isSignedIn,
            busy: store.gameCommandInFlight || store.hasSyncConflict || store.pvpBattle?.isActive == true,
            feedback: store.battleFeedback) { badge in
                battleMenu = "main"; battleCursor = 0
                destination = .battle
                store.startGym(badge)
            }
    }

    private var storeContent: some View {
        let offers = store.serverStoreOffers.filter { $0.item != .ether && $0.item != .maxEther }
        let level = store.game.active?.progression.profile.level ?? 0
        return HGSSItemBrowser(
            categories: InventoryCategory.allCases, category: $storeCategory,
            entries: offers.map { offer in
                let unlocked = offer.isUnlocked(badgeTier: store.game.verifiedGymBadgeTier, petLevel: level)
                return .init(item: offer.item, detail: "¥\(offer.price)",
                    explanation: "보유 ×\(store.game.inventory.quantity(of: offer.item)) · 배지 \(offer.requiredBadgeTier) / Lv.\(offer.requiredPetLevel)",
                    actionTitle: unlocked ? "1개 구입" : "잠김", canAct: unlocked && !store.gameCommandInFlight)
            },
            money: store.game.money, notice: shopNotice,
            emptyMessage: "상품이 없습니다. 서버 연결과 상품 정보를 확인해 주세요.",
            emptyAction: nil, onCancel: { showsMainMenu = true }
        ) { item in
            guard let offer = offers.first(where: { $0.item == item }) else { return }
            if store.game.money < offer.price {
                shopNotice = "잔액이 부족합니다. 필요한 금액: ¥\(offer.price)"
            } else {
                store.purchase(item)
                shopNotice = "\(item.displayName) 구매를 요청했습니다."
            }
        }
        .onChange(of: storeCategory) { _, _ in shopNotice = nil }
        .accessibilityLabel("프렌들리숍, 보유 금액 \(store.game.money)엔")
    }

    private var bagContent: some View {
        let categories = InventoryCategory.allCases.filter { !bagRecoveryOnly || $0 != .balls }
        let category = bagRecoveryOnly && bagCategory == .balls ? InventoryCategory.medicine : bagCategory
        return VStack(spacing: 4) {
            HGSSItemBrowser(
                categories: categories,
                category: Binding(get: { category }, set: { bagCategory = $0 }),
                entries: store.game.inventory.items(in: category).map { item in
                    .init(item: item, detail: "×\(store.game.inventory.quantity(of: item))",
                        explanation: item.effectDescription,
                        actionTitle: item.category == .balls ? "배틀용" : "사용한다",
                        canAct: item.category != .balls)
                },
                money: nil, notice: nil,
                emptyMessage: "이 포켓에는 도구가 없습니다. 프렌들리숍에서 구입할 수 있습니다.",
                emptyAction: { destination = .store; storeCategory = category },
                onCancel: { showsMainMenu = true }
            ) { selectedRecoveryItem = $0 }
        }
    }

    private var battleBagContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("가방 · 사용하면 상대 턴이 진행됩니다")
                .font(HGSS.font(14, bold: true))
            ForEach(store.game.inventory.items(in: .balls)) { ball in
                Button("\(ball.displayName) ×\(store.game.inventory.quantity(of: ball))") { store.throwBall(ball) }
            }
            ForEach(store.game.inventory.items(in: .medicine)) { item in
                Button("\(item.displayName) ×\(store.game.inventory.quantity(of: item))") { selectedRecoveryItem = item }
            }
            ForEach(store.game.inventory.items(in: .pp)) { item in
                if item != .ppUp {
                    Button("\(item.displayName) ×\(store.game.inventory.quantity(of: item))") { selectedRecoveryItem = item }
                }
            }
        }
    }

    private func recoverySelection(_ item: InventoryItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.displayName).fontWeight(.bold)
                Text("×\(store.game.inventory.quantity(of: item))").monospacedDigit()
                Spacer()
                Button("돌아가기") { selectedRecoveryItem = nil }
            }
            Text("어느 포켓몬에게 사용할까요?").fontWeight(.semibold)
            if store.game.battle != nil {
                Text("사용하면 상대의 턴이 진행됩니다.").font(HGSS.font(14))
            }
            if store.isLoadingRecoveryOptions {
                ProgressView("사용할 수 있는 대상을 확인하고 있습니다")
            }
            if let options = store.recoveryOptions, options.item == item.rawValue {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(store.game.pokemon) { pokemon in
                        if let option = options.targets.first(where: { $0.pokemonId == pokemon.id }) {
                            Button { selectedPartyID = pokemon.id } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        spriteView(pokemon.name, size: 28, maxWidth: 32)
                                        Text(PokemonDisplayName.name(for: pokemon.name)).fontWeight(.bold).lineLimit(1)
                                    }
                                    Text("HP \(pokemon.hp)/\(pokemon.maxHP) · \(pokemon.hp == 0 ? "기절" : pokemon.status?.displayName ?? "정상")")
                                        .monospacedDigit()
                                    Text(RecoveryReason.description(option.reason))
                                        .font(.system(size: 10)).fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                                .padding(6)
                                .foregroundStyle(Color.black)
                                .background(selectedPartyID == pokemon.id && option.canUse
                                    ? Color(red: 0.80, green: 0.93, blue: 0.81)
                                    : Color(red: 0.96, green: 0.96, blue: 0.86))
                                .overlay { Rectangle().stroke(selectedPartyID == pokemon.id && option.canUse ? Color.green : Color.black, lineWidth: 2) }
                            }
                            .buttonStyle(.plain)
                            .disabled(!option.canUse)
                            .help(RecoveryReason.description(option.reason))
                            .accessibilityLabel("\(pokemon.name), \(RecoveryReason.description(option.reason))")
                        }
                    }
                }
                if let target = options.targets.first(where: { $0.pokemonId == selectedPartyID }), target.canUse,
                   let pokemon = store.game.pokemon.first(where: { $0.id == target.pokemonId }) {
                    if target.moves.isEmpty {
                        Button("\(pokemon.name)에게 \(item.displayName) 사용") {
                            useRecovery(item, pokemonID: target.pokemonId, moveSlot: nil)
                        }
                    } else {
                        Text("\(pokemon.name)의 기술을 선택하세요").fontWeight(.bold)
                        ForEach(target.moves, id: \.slot) { move in
                            HStack {
                                    Text("\(MoveDisplayName.name(for: move.name)) · PP \(move.pp)/\(move.maxPP)").monospacedDigit()
                                Spacer()
                                if !move.canUse { Text(RecoveryReason.description(move.reason)).font(HGSS.font(14)) }
                                Button("사용") { useRecovery(item, pokemonID: target.pokemonId, moveSlot: move.slot) }
                                    .disabled(!move.canUse)
                                    .accessibilityLabel("\(pokemon.name)의 \(MoveDisplayName.name(for: move.name))에 \(item.displayName) 사용")
                            }
                        }
                    }
                }
                if !options.targets.contains(where: \.canUse) {
                    Text("이 도구를 사용할 수 있는 포켓몬이 없습니다.")
                        .font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("사용 가능 여부 다시 확인") {
                Task { await store.loadRecoveryOptions(for: item) }
            }
            .disabled(store.isLoadingRecoveryOptions)
        }
        .font(.system(size: 11, design: .monospaced))
        .padding(8)
        .foregroundStyle(.black)
        .background(Color(red: 0.96, green: 0.96, blue: 0.86))
        .overlay { Rectangle().stroke(.black, lineWidth: 2) }
        .task(id: item.rawValue) { await store.loadRecoveryOptions(for: item) }
    }

    private func evolutionScene(_ evolution: PendingEvolution) -> some View {
        VStack(spacing: 12) {
            Text("오잉..? \(evolution.sourceSpeciesName)의 상태가...!")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.black)
            ZStack {
                Color(red: 0.94, green: 0.98, blue: 0.94)
                if usesWhiteSilhouette {
                    RadialGradient(
                        colors: [.white.opacity(0.9), .white.opacity(0)],
                        center: .center,
                        startRadius: 12,
                        endRadius: 100
                    )
                    EvolutionSpiral()
                        .allowsHitTesting(false)
                    Color.white.mask {
                        spriteView(showsEvolvedSprite ? evolution.targetSpeciesName : evolution.sourceSpeciesName, size: 140, maxWidth: 180)
                    }
                } else {
                    spriteView(showsEvolvedSprite ? evolution.targetSpeciesName : evolution.sourceSpeciesName, size: 140, maxWidth: 180)
                }
                if flashesWhite { Color.white }
            }
            .frame(height: 155)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            Button("진화 취소  ⌘C") { cancelEvolution() }
                .keyboardShortcut("c", modifiers: .command)
        }
        .padding(10)
        .background(.white)
        .frame(width: 235)
        .accessibilityIdentifier("evolution-scene")
    }

    private func evolutionCompletionScene(_ name: String) -> some View {
        VStack(spacing: 12) {
            Text("축하합니다!")
                .font(.system(size: 14, weight: .black, design: .monospaced))
                .foregroundStyle(.black)
            ZStack {
                RadialGradient(
                    colors: [.white, Color(red: 0.78, green: 0.95, blue: 0.83)],
                    center: .center,
                    startRadius: 12,
                    endRadius: 120
                )
                completionRing(delay: 0)
                completionRing(delay: 0.18)
                spriteView(name, size: 140, maxWidth: 180)
                ForEach(0..<4) { index in
                    Text("✦")
                        .font(.system(size: 20, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                        .offset(
                            x: index.isMultiple(of: 2) ? -78 : 78,
                            y: index < 2 ? -56 : 56
                        )
                        .opacity(completionBurst ? 1 : 0)
                }
            }
            .frame(height: 155)
            .clipShape(RoundedRectangle(cornerRadius: 3))
            Text("\(PokemonDisplayName.name(for: name))으로 진화했습니다!")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.black)
            Button("확인") {
                completedEvolutionName = nil
                showsPetCompletionEffect = false
                showsStatus = false
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(10)
        .background(.white)
        .frame(width: 235)
        .accessibilityIdentifier("evolution-complete")
    }

    private func completionRing(delay: Double) -> some View {
        Circle()
            .stroke(.white.opacity(0.85), lineWidth: 5)
            .frame(width: 70, height: 70)
            .scaleEffect(completionBurst ? 2.8 : 0.25)
            .opacity(completionBurst ? 0 : 1)
            .animation(.easeOut(duration: 1.0).delay(delay), value: completionBurst)
    }

    private func startEvolution() {
        guard !isEvolving,
              let targetName = store.game.active?.progression.pendingEvolution?.targetSpeciesName else { return }
        isEvolving = true
        completedEvolutionName = nil
        evolutionKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.contains(.command),
                  event.charactersIgnoringModifiers?.lowercased() == "c" else { return event }
            Task { @MainActor in cancelEvolution() }
            return nil
        }
        showsEvolvedSprite = false
        usesWhiteSilhouette = false
        flashesWhite = false
        evolutionTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.0))
            guard !Task.isCancelled else { return }
            usesWhiteSilhouette = true
            for step in 0..<14 {
                guard !Task.isCancelled else { return }
                showsEvolvedSprite = step.isMultiple(of: 2) == false
                try? await Task.sleep(for: .milliseconds(max(85, 240 - step * 11)))
            }
            guard !Task.isCancelled else { return }
            showsEvolvedSprite = true
            flashesWhite = true
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled else { return }
            usesWhiteSilhouette = false
            flashesWhite = false
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            store.acceptPendingEvolution()
            removeEvolutionKeyMonitor()
            isEvolving = false
            if store.game.active?.name == targetName {
                completedEvolutionName = targetName
                completionBurst = false
                showsPetCompletionEffect = true
                try? await Task.sleep(for: .milliseconds(50))
                withAnimation(.easeOut(duration: 1.0)) { completionBurst = true }
            }
            evolutionTask = nil
        }
    }

    private func cancelEvolution() {
        guard isEvolving else { return }
        evolutionTask?.cancel()
        evolutionTask = nil
        removeEvolutionKeyMonitor()
        isEvolving = false
        showsEvolvedSprite = false
        usesWhiteSilhouette = false
        flashesWhite = false
        store.cancelPendingEvolution()
    }

    private func removeEvolutionKeyMonitor() {
        if let evolutionKeyMonitor { NSEvent.removeMonitor(evolutionKeyMonitor) }
        evolutionKeyMonitor = nil
    }
}

enum EvolutionSpriteSizing {
    static func scale(
        for speciesName: String,
        canvas: CGSize,
        metrics: (String) -> SpriteDisplayMetrics?
    ) -> CGFloat {
        guard let species = KantoSpecies.species(named: speciesName),
              let evolution = species.evolution,
              let evolved = KantoSpecies.species(dexNumber: evolution.targetDexNumber),
              let source = metrics(speciesName),
              let target = metrics(evolved.name),
              let sourceAreas = fittedAreas(source, in: canvas),
              let targetAreas = fittedAreas(target, in: canvas) else { return 1 }

        let evolvedScale = scale(for: evolved.name, canvas: canvas, metrics: metrics)
        let targetFactor = evolvedScale * evolvedScale / 1.10
        return min(
            1,
            sqrt(targetAreas.frame * targetFactor / sourceAreas.frame),
            sqrt(targetAreas.opaque * targetFactor / sourceAreas.opaque)
        )
    }

    private static func fittedAreas(_ metrics: SpriteDisplayMetrics, in canvas: CGSize) -> (frame: CGFloat, opaque: CGFloat)? {
        let size = metrics.size
        guard size.width > 0, size.height > 0, metrics.opaquePixels > 0 else { return nil }
        let fit = min(canvas.width / size.width, canvas.height / size.height)
        return (size.width * size.height * fit * fit, CGFloat(metrics.opaquePixels) * fit * fit)
    }
}

private struct EvolutionSpiral: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let rotation = timeline.date.timeIntervalSinceReferenceDate * 4.5

                for arm in 0..<3 {
                    var spiral = Path()
                    for step in 0...32 {
                        let angle = rotation + Double(arm) * .pi * 2 / 3 + Double(step) * 0.15
                        let radius = 13 + Double(step) * 2.1
                        let point = CGPoint(
                            x: center.x + cos(angle) * radius,
                            y: center.y + sin(angle) * radius * 0.64
                        )
                        if step == 0 {
                            spiral.move(to: point)
                        } else {
                            spiral.addLine(to: point)
                        }
                    }
                    context.stroke(spiral, with: .color(.mint.opacity(0.16)), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                    context.stroke(spiral, with: .color(.white.opacity(0.64)), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                }
            }
        }
        .blur(radius: 2.5)
    }
}
