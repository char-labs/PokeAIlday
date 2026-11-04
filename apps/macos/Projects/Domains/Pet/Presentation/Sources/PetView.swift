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
    var game: TrainerGame { get }
    var isSignedIn: Bool { get }
    var hasSyncConflict: Bool { get }
    var syncStatus: String? { get }
    var deviceSessions: [DeviceSessionSummary] { get }
    var rosterMaximumPokemonCount: Int { get }
    var isAgentActive: Bool { get }
    var serverStoreOffers: [StoreOffer] { get }
    var gameCommandInFlight: Bool { get }
    var recoveryOptions: RecoveryItemOptions? { get }
    var isLoadingRecoveryOptions: Bool { get }
    var recoveryMessage: String? { get }
    func signInAndSync() async
    func refreshDeviceSessions() async
    func revokeDeviceSession(_ id: UUID) async
    func resolveSyncConflict(useServer: Bool)
    func resolveRosterRelease(releasing id: UUID)
    func chooseStarter(_ species: String)
    func chooseActive(_ id: UUID)
    func startBattle()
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
        case .party: "파티"
        case .battle: "배틀"
        case .bag: "가방"
        case .store: "프렌들리숍"
        case .badges: "배지"
        case .account: "계정"
        }
    }
    var symbol: String {
        switch self {
        case .party: "person.3.fill"
        case .battle: "bolt.fill"
        case .bag: "bag.fill"
        case .store: "storefront.fill"
        case .badges: "medal.fill"
        case .account: "person.crop.circle"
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
    private let movePet: (CGSize) -> Void
    private let sprite: (String) -> NSImage?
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
    @State private var rosterReleaseChoice: UUID?
    @State private var storeCategory: InventoryCategory = .balls
    @State private var shopNotice: String?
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
        spriteMetrics: @escaping (String) -> SpriteDisplayMetrics? = { _ in nil }
    ) {
        _store = ObservedObject(wrappedValue: tokenUsageStore)
        self.movePet = movePet
        self.sprite = sprite
        self.spriteMetrics = spriteMetrics
    }

    public var body: some View {
        Button {
            showsStatus.toggle()
        } label: {
            ZStack(alignment: .topTrailing) {
                if let pet = store.game.active {
                    if showsPetCompletionEffect {
                        Circle()
                            .fill(.white.opacity(0.85))
                            .frame(width: 102, height: 102)
                            .blur(radius: 10)
                        Circle()
                            .stroke(.white, lineWidth: 4)
                            .frame(width: 82, height: 82)
                            .scaleEffect(completionBurst ? 1.5 : 0.4)
                            .opacity(completionBurst ? 0 : 1)
                    }
                    desktopPetSprite(pet.name)
                    if store.isAgentActive {
                        agentActivityEffect
                    }
                    if showsPetCompletionEffect {
                        Image(systemName: "sparkles")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .mint, radius: 4)
                            .offset(x: 9, y: -13)
                    }
                } else {
                    Image(systemName: "questionmark.circle.fill")
                        .font(.system(size: 45))
                        .foregroundStyle(.yellow)
                        .frame(width: 88, height: 88)
                }
                if store.game.active?.progression.pendingEvolution != nil {
                    evolutionAlert
                        .offset(x: 3, y: -5)
                } else if store.game.pendingEncounter != nil {
                    encounterAlert
                        .offset(x: 4, y: -4)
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
        .popover(isPresented: $showsStatus, arrowEdge: .trailing) {
            statusContent
                .frame(width: 512, height: 384)
                .disabled(store.gameCommandInFlight)
        }
        .onAppear {
            if store.game.active == nil { showsStatus = true }
        }
        .onChange(of: store.game.active?.id) { _, id in
            if id != nil {
                selectedPartyID = id
            }
        }
        .onChange(of: showsStatus) { _, visible in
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
        return store.isAgentActive ? "AI 에이전트 작업 중인 \(petName)" : petName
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
        return spriteView(name, size: 88, maxWidth: 112)
            .offset(y: isDancing ? -6 : 0)
            .rotationEffect(.degrees(isDancing ? 4 : 0))
            .animation(
                isDancing
                    ? .easeInOut(duration: 0.18).repeatForever(autoreverses: true)
                    : .easeOut(duration: 0.16),
                value: isDancing
            )
    }

    private var agentActivityEffect: some View {
        HStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(index == 1 ? Color.yellow : Color.mint)
                    .frame(width: 6, height: 6)
                    .offset(y: reduceMotion ? 0 : (index == 1 ? -3 : 3))
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 0.32)
                                .repeatForever(autoreverses: true)
                                .delay(Double(index) * 0.08),
                        value: store.isAgentActive
                    )
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 4))
        .overlay { RoundedRectangle(cornerRadius: 4).stroke(.white.opacity(0.9), lineWidth: 1) }
        .shadow(color: .black.opacity(0.45), radius: 0, x: 2, y: 2)
        .offset(x: 5, y: 39)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var popoverPrompt: String {
        if showsMainMenu { return "무엇을 할까요?" }
        if selectedRecoveryItem != nil { return "어느 포켓몬에게 사용할까요?" }
        switch destination {
        case .party: return showsPartySummary ? "포켓몬의 상태를 확인해 주세요." : "포켓몬을 선택해 주세요."
        case .store: return "어떤 도구를 구입할까요?"
        case .bag: return "사용할 도구를 선택해 주세요."
        case .battle: return "다음 행동을 선택해 주세요."
        case .badges: return "모은 배지를 확인해 주세요."
        case .account: return "연결 상태를 확인해 주세요."
        }
    }

    private var statusContent: some View {
        VStack(spacing: 4) {
            HStack {
                Label(destination.title, systemImage: destination.symbol)
                    .font(HGSS.font(16, bold: true))
                Spacer()
                Button(showsMainMenu ? "화면으로" : "메뉴") { showsMainMenu.toggle() }
                Button("닫기") { showsStatus = false }
                    .keyboardShortcut(.escape, modifiers: [])
            }
            .padding(.horizontal, 6)
            if showsMainMenu {
              LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(PopoverDestination.allCases) { item in
                    Button {
                        bagRecoveryOnly = false
                        destination = item
                        showsMainMenu = false
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.symbol)
                                .frame(width: 30, height: 22)
                                .background(Color(red: 0.85, green: 0.96, blue: 0.87))
                                .foregroundStyle(Color(red: 0.07, green: 0.29, blue: 0.21))
                            Text(item.title).font(HGSS.font(16, bold: true))
                        }
                        .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white)
                    .pixelPanel(fill: destination == item ? Color(red: 0.04, green: 0.48, blue: 0.29) : Color(red: 0.08, green: 0.68, blue: 0.39), lineWidth: 1)
                }
              }
              .padding(12)
              Spacer(minLength: 0)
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
                        case .account: accountContent
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            }
            HStack(spacing: 8) {
                Text(popoverPrompt)
                    .font(HGSS.font(16))
                    .foregroundStyle(HGSS.ink)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .padding(.horizontal, 8)
                    .background(.white)
                    .overlay { HGSSFrame().stroke(Color(red: 0.91, green: 0.64, blue: 0.03), lineWidth: 4) }
                Button("돌아가기") {
                    if selectedRecoveryItem != nil { selectedRecoveryItem = nil }
                    else if showsPartySummary { showsPartySummary = false }
                    else { showsMainMenu = true }
                }
            }
            .padding(4)
        }
        .padding(4)
        .background(HGSS.aqua)
        .overlay { Rectangle().stroke(HGSS.slate, lineWidth: 2) }
        .font(HGSS.font(16))
        .buttonStyle(HGSSButtonStyle())
        .environment(\.colorScheme, .light)
        .onChange(of: destination) { _, next in
            selectedRecoveryItem = nil
            showsPartySummary = false
            if next == .party, selectedPartyID == nil { selectedPartyID = store.game.activeID }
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

    private var partyContent: some View {
      Group {
        if showsPartySummary, let selected = store.game.pokemon.first(where: { $0.id == selectedPartyID }) {
            PartyPokemonSummaryView(pokemon: selected, sprite: sprite(selected.name),
                isActive: selected.id == store.game.activeID,
                onBack: { showsPartySummary = false },
                onHeal: { bagRecoveryOnly = true; destination = .bag },
                onChooseActive: { store.chooseActive(selected.id) },
                canChooseActive: store.game.battle == nil)
        } else {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(0..<2, id: \.self) { column in
                    VStack(spacing: 10) {
                        ForEach(Array(stride(from: column, to: store.rosterMaximumPokemonCount, by: 2)), id: \.self) { index in
                            partySlot(at: index)
                        }
                    }
                    .padding(.top, column == 1 ? 14 : 0)
                    .frame(maxWidth: .infinity)
                }
            }
            if store.game.pokemon.isEmpty {
                starterSelection
            }
            rosterResolutionContent
        }
        .padding(.horizontal, 3)
        .padding(.top, 8)
        .padding(.bottom, 3)
        }
      }
    }

    @ViewBuilder
    private func partySlot(at index: Int) -> some View {
        if store.game.pokemon.indices.contains(index) {
            let pokemon = store.game.pokemon[index]
            Button { selectedPartyID = pokemon.id; showsPartySummary = true } label: {
                partyCard(pokemon, isSelected: selectedPartyID == pokemon.id)
            }
            .buttonStyle(.plain)
        } else {
            Text("비어 있음").font(HGSS.font(14))
                .foregroundStyle(HGSS.darkGreen)
                .frame(maxWidth: .infinity, minHeight: 76)
                .background(HGSSFrame().fill(HGSS.aqua.opacity(0.6)))
                .overlay { HGSSFrame().stroke(HGSS.slate, lineWidth: 2) }
        }
    }

    private func partyCard(_ pokemon: GamePokemon, isSelected: Bool) -> some View {
        HStack(spacing: 4) {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    HGSSBallMark().offset(x: -4, y: -6)
                    spriteView(pokemon.name, size: 40, maxWidth: 48)
                }
                Text("Lv.\(pokemon.progression.profile.level)")
                    .font(HGSS.font(14, bold: true))
            }
            .frame(width: 50)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Text(pokemon.name).font(HGSS.font(20)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if pokemon.id == store.game.activeID { Text("대표").font(HGSS.font(12)).foregroundStyle(.yellow) }
                }
                HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP)
                HStack {
                    if pokemon.hp == 0 || pokemon.status != nil {
                        Text(pokemon.hp == 0 ? "기절" : pokemon.status?.displayName ?? "")
                            .font(HGSS.font(12)).foregroundStyle(.yellow)
                    }
                    Spacer(minLength: 0)
                    Text("\(pokemon.hp) / \(pokemon.maxHP)").font(HGSS.font(18, bold: true))
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 76)
        .foregroundStyle(.white)
        .background {
            HGSSFrame().fill(isSelected ? HGSS.selectedGreen : HGSS.green)
                .overlay(alignment: .top) { Rectangle().fill(HGSS.darkGreen).frame(height: 24).padding(4) }
        }
        .overlay { HGSSFrame().stroke(isSelected ? HGSS.coral : HGSS.darkGreen, lineWidth: isSelected ? 4 : 2) }
        .overlay { HGSSFrame().stroke(Color(red: 0.65, green: 0.91, blue: 0.58), lineWidth: 2).padding(4) }
    }

    private var starterSelection: some View {
        HStack {
            Text("스타팅 포켓몬을 선택하세요").font(HGSS.font(14, bold: true))
            Spacer()
            ForEach(["Bulbasaur", "Charmander", "Squirtle"], id: \.self) { name in
                Button(name) { store.chooseStarter(name) }
                    .font(HGSS.font(14))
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

    private var battleContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let pet = store.game.active {
                Text("\(pet.name) · Lv.\(pet.progression.profile.level)").font(HGSS.font(18, bold: true))
                if let completedEvolutionName { evolutionCompletionScene(completedEvolutionName) }
                else if isEvolving, let evolution = pet.progression.pendingEvolution { evolutionScene(evolution) }
                else if let encounter = store.game.pendingEncounter {
                    HStack { spriteView(encounter.pokemon.name, size: 52); Text("야생 \(encounter.pokemon.name) 등장!") }
                    Text("Lv.\(encounter.pokemon.progression.profile.level) · HP \(encounter.pokemon.hp)/\(encounter.pokemon.maxHP)")
                        .font(HGSS.font(14))
                    HStack { Button("배틀") { destination = .battle; store.startBattle() }; Button("도망치다") { store.runAway() } }
                } else if let battle = store.game.battle {
                    spriteView(battle.wild.name, size: 60)
                    Text("\(battle.wild.name) HP \(battle.wild.hp)/\(battle.wild.maxHP)")
                    Text(battle.log).font(HGSS.font(14))
                    if battle.wild.hp == 0 { Button("전투 종료") { store.resolveVictory(capture: false) } }
                    else {
                        ForEach(pet.moves.indices, id: \.self) { slot in
                            Button("\(pet.moves[slot].name) · PP \(pet.moves[slot].pp)") { store.useMove(at: slot) }
                                .disabled(pet.moves[slot].pp == 0)
                        }
                        battleBagContent
                    }
                } else { Text("야생 포켓몬을 기다리고 있습니다.").font(HGSS.font(14)).foregroundStyle(.secondary) }
            }
        }
    }

    private var accountContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.isSignedIn ? "GitHub 동기화 연결됨" : "GitHub 계정 연결") .font(HGSS.font(18, bold: true))
            if !store.isSignedIn { Button("GitHub 로그인 및 동기화") { Task { await store.signInAndSync() } } }
            if let syncStatus = store.syncStatus { Text(syncStatus).font(HGSS.font(14)).foregroundStyle(.secondary) }
            if store.hasSyncConflict {
                Text("다른 기기에서 저장이 변경되었습니다").font(.caption.weight(.semibold))
                HStack { Button("이 기기 저장 사용") { store.resolveSyncConflict(useServer: false) }; Button("서버 저장 사용") { store.resolveSyncConflict(useServer: true) } }
            }
            if store.isSignedIn {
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
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("배지 케이스", systemImage: "medal.fill")
                    .font(HGSS.font(18, bold: true))
                Spacer()
                Text("\(store.game.gymBadgeTier)/\(GymBadge.allCases.count)")
                    .font(HGSS.font(14))
                    .foregroundStyle(.secondary)
            }
            Text(badgeCaseHint)
                .font(HGSS.font(14))
                .foregroundStyle(.secondary)
            Text("상점 해금 기준: 배지 \(store.game.gymBadgeTier) · 활성 펫 Lv.\(store.game.active?.progression.profile.level ?? 0)")
                .font(HGSS.font(14))
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(GymBadge.allCases) { badge in
                    badgeCard(badge)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("배지 케이스, \(store.game.gymBadgeTier)개 획득")
    }

    private var badgeCaseHint: String {
        guard let next = GymBadge.next(after: store.game.gymBadgeTier) else {
            return "모든 관장 배지를 획득했습니다."
        }
        return "다음 목표: \(next.leaderName) 관장 승리"
    }

    private func badgeCard(_ badge: GymBadge) -> some View {
        let earned = store.game.earnedGymBadges.first { $0.badge == badge }
        return VStack(spacing: 6) {
            Image(systemName: earned == nil ? "lock.fill" : badge.symbolName)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(earned == nil ? Color.secondary : Color.yellow)
                .frame(height: 28)
            Text(badge.displayName)
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .lineLimit(1)
            Text(earned.map { "획득 \($0.earnedAt.formatted(date: .abbreviated, time: .omitted))" } ?? "미획득")
                .font(HGSS.font(14))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 88)
        .padding(8)
        .background(earned == nil ? Color.secondary.opacity(0.08) : Color.yellow.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(earned == nil ? "\(badge.displayName), 미획득" : "\(badge.displayName), 획득")
    }

    private var storeContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("프렌들리숍", systemImage: "storefront.fill")
                    .font(HGSS.font(18, bold: true))
                Spacer()
                Text("¥\(store.game.money)")
                    .font(HGSS.font(18))
            }
            HGSSChoiceTabs(values: InventoryCategory.allCases, selection: $storeCategory, title: { $0.displayName })
            if store.serverStoreOffers.isEmpty {
                Text("상품 정보를 불러오려면 서버 연결을 확인해 주세요.").font(HGSS.font(14))
            }
            ForEach(store.serverStoreOffers.filter { $0.item.category == storeCategory && $0.item != .ether && $0.item != .maxEther }) { offer in
                storeOfferRow(offer)
            }
            if let shopNotice {
                Text(shopNotice)
                    .font(HGSS.font(14, bold: true))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("상점, 보유 금액 \(store.game.money)엔")
    }

    private func storeOfferRow(_ offer: StoreOffer) -> some View {
        let level = store.game.active?.progression.profile.level ?? 0
        let unlocked = offer.isUnlocked(badgeTier: store.game.gymBadgeTier, petLevel: level)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(offer.item.displayName).font(HGSS.font(16, bold: true))
                Text("배지 \(offer.requiredBadgeTier) · Lv.\(offer.requiredPetLevel) · ¥\(offer.price)")
                    .font(HGSS.font(14))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(unlocked ? "구매" : "잠김") {
                if store.game.money < offer.price {
                    shopNotice = "잔액이 부족합니다. 필요한 금액: ¥\(offer.price)"
                } else {
                    store.purchase(offer.item)
                    shopNotice = "\(offer.item.displayName) 구매를 요청했습니다."
                }
            }
                .disabled(!unlocked)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 8)
        .background(HGSS.paper)
        .overlay(alignment: .bottom) { Rectangle().fill(HGSS.slate).frame(height: 2) }
    }

    private var bagContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(bagRecoveryOnly ? "회복 도구" : "가방", systemImage: "bag.fill").font(HGSS.font(18, bold: true))
                Spacer()
                if bagRecoveryOnly { Button("전체 도구") { bagRecoveryOnly = false } }
            }
            if bagRecoveryOnly && store.game.inventory.items(in: .medicine).isEmpty && store.game.inventory.items(in: .pp).isEmpty {
                Text("보유한 회복 도구가 없습니다. 프렌들리숍에서 구입할 수 있습니다.")
                    .font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true)
                Button("프렌들리숍으로") { destination = .store; storeCategory = .medicine }
            }
            ForEach(InventoryCategory.allCases.filter { !bagRecoveryOnly || $0 != .balls }) { category in
                let items = store.game.inventory.items(in: category)
                if !items.isEmpty {
                    Text(category.displayName).font(HGSS.font(14, bold: true)).foregroundStyle(.secondary)
                    ForEach(items) { item in
                        HStack {
                            Text("▶").font(HGSS.font(14)).foregroundStyle(HGSS.coral)
                            Text(item.displayName)
                            Spacer()
                            Text("×\(store.game.inventory.quantity(of: item))")
                                .font(HGSS.font(14))
                            if item.category != .balls {
                                Button("대상 선택") { selectedRecoveryItem = item }
                            }
                        }
                        .padding(8)
                        .background(HGSS.paper)
                        .overlay(alignment: .bottom) { Rectangle().fill(HGSS.slate).frame(height: 2) }
                    }
                }
            }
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
            if let message = store.recoveryMessage {
                Text(message).font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true)
            }
            if let options = store.recoveryOptions, options.item == item.rawValue {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(store.game.pokemon) { pokemon in
                        if let option = options.targets.first(where: { $0.pokemonId == pokemon.id }) {
                            Button { selectedPartyID = pokemon.id } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        spriteView(pokemon.name, size: 28, maxWidth: 32)
                                        Text(pokemon.name).fontWeight(.bold).lineLimit(1)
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
                            store.useItem(item, on: target.pokemonId, moveSlot: nil)
                        }
                    } else {
                        Text("\(pokemon.name)의 기술을 선택하세요").fontWeight(.bold)
                        ForEach(target.moves, id: \.slot) { move in
                            HStack {
                                Text("\(move.name) · PP \(move.pp)/\(move.maxPP)").monospacedDigit()
                                Spacer()
                                if !move.canUse { Text(RecoveryReason.description(move.reason)).font(HGSS.font(14)) }
                                Button("사용") { store.useItem(item, on: target.pokemonId, moveSlot: move.slot) }
                                    .disabled(!move.canUse)
                                    .accessibilityLabel("\(pokemon.name)의 \(move.name)에 \(item.displayName) 사용")
                            }
                        }
                    }
                }
                if !options.targets.contains(where: \.canUse) {
                    Text("현재 파티에는 이 도구를 사용할 수 있는 대상이 없습니다.")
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
            Text("\(name)으로 진화했습니다!")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.black)
            Button("확인") {
                completedEvolutionName = nil
                showsPetCompletionEffect = false
                showsStatus = false
            }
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
