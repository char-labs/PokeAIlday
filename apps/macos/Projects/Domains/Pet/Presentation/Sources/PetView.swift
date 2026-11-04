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
            .background(fill)
            .overlay { Rectangle().stroke(.black, lineWidth: lineWidth) }
            .shadow(color: .black.opacity(0.45), radius: 0, x: 2, y: 2)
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
    @State private var destination: PopoverDestination = .party
    @State private var selectedPartyID: UUID?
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

    private var statusContent: some View {
        VStack(spacing: 12) {
            HStack {
                Label(destination.title, systemImage: destination.symbol)
                    .font(.system(size: 14, weight: .black, design: .monospaced))
                Spacer()
                Button("닫기") { showsStatus = false }
                    .keyboardShortcut(.escape, modifiers: [])
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 4) {
                ForEach(PopoverDestination.allCases) { item in
                    Button {
                        destination = item
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.symbol)
                                .frame(width: 30, height: 22)
                                .background(Color(red: 0.85, green: 0.96, blue: 0.87))
                                .foregroundStyle(Color(red: 0.07, green: 0.29, blue: 0.21))
                            Text(item.title).font(.system(size: 11, weight: .bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white)
                    .pixelPanel(fill: destination == item ? Color(red: 0.04, green: 0.48, blue: 0.29) : Color(red: 0.08, green: 0.68, blue: 0.39), lineWidth: 1)
                }
            }

            ScrollView {
            Group {
                switch destination {
                case .party: partyContent
                case .battle: battleContent
                case .bag: bagContent
                case .store: storeContent
                case .badges: badgeCaseContent
                case .account: accountContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(10)
        .background(Color(red: 0.68, green: 0.80, blue: 0.54))
        .overlay { Rectangle().stroke(.black, lineWidth: 3) }
        .onChange(of: destination) { _, next in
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
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("포켓몬을 선택하세요")
                    .font(.system(size: 13, weight: .black, design: .monospaced))
                Spacer()
                Text("\(store.game.pokemon.count)/\(store.rosterMaximumPokemonCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(0..<store.rosterMaximumPokemonCount, id: \.self) { index in
                    partySlot(at: index)
                }
            }
            if let selected = store.game.pokemon.first(where: { $0.id == selectedPartyID }) {
                partyActionArea(selected)
            } else if store.game.pokemon.isEmpty {
                starterSelection
            }
            rosterResolutionContent
        }
        .padding(12)
        .background(Color(red: 0.75, green: 0.88, blue: 0.68), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func partySlot(at index: Int) -> some View {
        if store.game.pokemon.indices.contains(index) {
            let pokemon = store.game.pokemon[index]
            Button { selectedPartyID = pokemon.id } label: {
                partyCard(pokemon, isSelected: selectedPartyID == pokemon.id)
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 4) {
                Image(systemName: "circle.circle")
                    .font(.system(size: 24, weight: .medium))
                Text("비어 있음").font(.caption2)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 76)
            .pixelPanel(fill: Color(red: 0.80, green: 0.88, blue: 0.66), lineWidth: 1)
        }
    }

    private func partyCard(_ pokemon: GamePokemon, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            spriteView(pokemon.name, size: 50, maxWidth: 60)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 3) {
                    Text(pokemon.name).font(.caption.weight(.bold)).lineLimit(1)
                    if pokemon.id == store.game.activeID { Image(systemName: "star.fill").foregroundStyle(.yellow) }
                }
                Text("Lv.\(pokemon.progression.profile.level)  HP \(pokemon.hp)/\(pokemon.maxHP)")
                    .font(.caption2.monospacedDigit())
                ProgressView(value: Double(pokemon.hp), total: Double(pokemon.maxHP))
                    .tint(pokemon.hp * 4 <= pokemon.maxHP ? Color.red : pokemon.hp * 2 <= pokemon.maxHP ? Color.orange : Color.green)
                Text(pokemon.status?.displayName ?? "정상")
                    .font(.caption2)
                    .foregroundStyle(pokemon.status == nil ? Color.secondary : Color.orange)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(isSelected ? Color(red: 0.20, green: 0.54, blue: 0.47) : Color(red: 0.94, green: 0.96, blue: 0.83))
        .foregroundStyle(isSelected ? .white : .primary)
        .overlay { Rectangle().stroke(isSelected ? .white : .black, lineWidth: isSelected ? 3 : 2) }
        .shadow(color: .black.opacity(0.35), radius: 0, x: 2, y: 2)
    }

    private func partyActionArea(_ pokemon: GamePokemon) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(pokemon.name)의 메뉴")
                .font(.system(size: 11, weight: .black, design: .monospaced))
            Button {
                store.chooseActive(pokemon.id)
            } label: {
                HStack {
                    Text(pokemon.id == store.game.activeID ? "● 현재 대표 펫" : "▶ 대표 펫으로 변경")
                    Spacer()
                    if pokemon.id == store.game.activeID { Image(systemName: "star.fill") }
                }
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(pokemon.id == store.game.activeID ? Color.yellow : Color.black)
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .background(pokemon.id == store.game.activeID ? Color(red: 0.18, green: 0.50, blue: 0.42) : Color(red: 0.96, green: 0.93, blue: 0.72))
                .overlay { Rectangle().stroke(.black, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .disabled(pokemon.id == store.game.activeID || store.game.battle != nil)
            Text(store.game.battle == nil ? "대표 펫은 데스크톱 펫과 다음 전투에 사용됩니다." : "배틀 중에는 대표 펫을 변경할 수 없습니다.")
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .pixelPanel(fill: Color(red: 0.94, green: 0.96, blue: 0.83))
    }

    private var starterSelection: some View {
        HStack {
            Text("스타팅 포켓몬을 선택하세요").font(.caption.weight(.bold))
            Spacer()
            ForEach(["Bulbasaur", "Charmander", "Squirtle"], id: \.self) { name in
                Button(name) { store.chooseStarter(name) }
                    .font(.caption)
            }
        }
    }

    @ViewBuilder
    private var rosterResolutionContent: some View {
        if store.game.requiresRosterCapacityResolution(maximumPokemonCount: store.rosterMaximumPokemonCount) {
            Divider()
            if let pending = store.game.pendingCapturedPokemon {
                Text("새로 잡은 \(pending.name)을 보관하려면 한 마리를 놓아주세요")
                    .font(.caption.weight(.bold))
                HStack {
                    Button("새 포켓몬 놓아주기", role: .destructive) { rosterReleaseChoice = pending.id }
                    ForEach(store.game.pokemon) { pokemon in
                        Button("\(pokemon.name) 교체") { rosterReleaseChoice = pokemon.id }
                            .font(.caption)
                    }
                }
            } else {
                Text("서버 정책 한도를 초과했습니다. 포켓몬을 선택해 정리해 주세요.")
                    .font(.caption.weight(.bold))
                ForEach(store.game.pokemon) { pokemon in
                    Button("\(pokemon.name) 놓아주기", role: .destructive) { rosterReleaseChoice = pokemon.id }
                        .font(.caption)
                }
            }
        }
    }

    private var battleContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let pet = store.game.active {
                Text("\(pet.name) · Lv.\(pet.progression.profile.level)").font(.headline)
                if let completedEvolutionName { evolutionCompletionScene(completedEvolutionName) }
                else if isEvolving, let evolution = pet.progression.pendingEvolution { evolutionScene(evolution) }
                else if let encounter = store.game.pendingEncounter {
                    HStack { spriteView(encounter.pokemon.name, size: 52); Text("야생 \(encounter.pokemon.name) 등장!") }
                    HStack { Button("배틀") { destination = .battle; store.startBattle() }; Button("도망치다") { store.runAway() } }
                } else if let battle = store.game.battle {
                    spriteView(battle.wild.name, size: 60)
                    Text("\(battle.wild.name) HP \(battle.wild.hp)/\(battle.wild.maxHP)")
                    Text(battle.log).font(.caption)
                    if battle.wild.hp == 0 { Button("전투 종료") { store.resolveVictory(capture: false) } }
                    else {
                        ForEach(pet.moves.indices, id: \.self) { slot in
                            Button("\(pet.moves[slot].name) · PP \(pet.moves[slot].pp)") { store.useMove(at: slot) }
                                .disabled(pet.moves[slot].pp == 0)
                        }
                        battleBagContent
                    }
                } else { Text("야생 포켓몬을 기다리고 있습니다.").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private var accountContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.isSignedIn ? "GitHub 동기화 연결됨" : "GitHub 계정 연결") .font(.headline)
            if !store.isSignedIn { Button("GitHub 로그인 및 동기화") { Task { await store.signInAndSync() } } }
            if let syncStatus = store.syncStatus { Text(syncStatus).font(.caption).foregroundStyle(.secondary) }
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
                        HStack { Text(device.deviceName).font(.caption); Spacer(); Button("해제") { Task { await store.revokeDeviceSession(device.id) } }.font(.caption) }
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
                    .font(.headline)
                Spacer()
                Text("\(store.game.gymBadgeTier)/\(GymBadge.allCases.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(badgeCaseHint)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("상점 해금 기준: 배지 \(store.game.gymBadgeTier) · 활성 펫 Lv.\(store.game.active?.progression.profile.level ?? 0)")
                .font(.caption2)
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
                .font(.caption2)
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
                    .font(.headline)
                Spacer()
                Text("¥\(store.game.money)")
                    .font(.subheadline.monospacedDigit())
            }
            Picker("상품 분류", selection: $storeCategory) {
                ForEach(InventoryCategory.allCases) { category in
                    Text(category.displayName).tag(category)
                }
            }
            .pickerStyle(.segmented)
            ForEach(StoreCatalog.offers.filter { $0.item.category == storeCategory && $0.item != .ether && $0.item != .maxEther }) { offer in
                storeOfferRow(offer)
            }
            if let shopNotice {
                Text(shopNotice)
                    .font(.caption.weight(.semibold))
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
                Text(offer.item.displayName).font(.subheadline.weight(.semibold))
                Text("배지 \(offer.requiredBadgeTier) · Lv.\(offer.requiredPetLevel) · ¥\(offer.price)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(unlocked ? "구매" : "잠김") {
                if store.game.money < offer.price {
                    shopNotice = "잔액이 부족합니다. 필요한 금액: ¥\(offer.price)"
                } else {
                    store.purchase(offer.item)
                    shopNotice = "\(offer.item.displayName)을 구매했습니다."
                }
            }
                .disabled(!unlocked)
        }
        .padding(.vertical, 3)
    }

    private var bagContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("가방", systemImage: "bag.fill")
                .font(.headline)
            ForEach(InventoryCategory.allCases) { category in
                let items = store.game.inventory.items(in: category)
                if !items.isEmpty {
                    Text(category.displayName).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    ForEach(items) { item in
                        HStack {
                            Text(item.displayName)
                            Spacer()
                            Text("×\(store.game.inventory.quantity(of: item))")
                                .font(.caption.monospacedDigit())
                            if item.category != .balls && item != .ppUp {
                                Button("사용") { store.useItem(item, moveSlot: nil) }
                            }
                        }
                    }
                }
            }
            if store.game.inventory.quantity(of: .ppUp) > 0, let active = store.game.active {
                Text("PP에이드 · 강화할 기술 선택")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                ForEach(active.moves.indices, id: \.self) { slot in
                    Button("\(active.moves[slot].name) · PP \(active.moves[slot].pp)/\(active.moves[slot].maxPP)") {
                        store.useItem(.ppUp, moveSlot: slot)
                    }
                    .disabled(active.moves[slot].ppUps >= 3)
                }
            }
        }
    }

    private var battleBagContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("가방 · 사용하면 상대 턴이 진행됩니다")
                .font(.caption.weight(.bold))
            ForEach(store.game.inventory.items(in: .balls)) { ball in
                Button("\(ball.displayName) ×\(store.game.inventory.quantity(of: ball))") { store.throwBall(ball) }
            }
            ForEach(store.game.inventory.items(in: .medicine)) { item in
                Button("\(item.displayName) ×\(store.game.inventory.quantity(of: item))") { store.useItem(item, moveSlot: nil) }
            }
            ForEach(store.game.inventory.items(in: .pp)) { item in
                if item != .ppUp {
                    Button("\(item.displayName) ×\(store.game.inventory.quantity(of: item))") { store.useItem(item, moveSlot: nil) }
                }
            }
        }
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
