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

public struct PetView<UsageStore: TokenUsageViewState>: View {
    @ObservedObject private var store: UsageStore
    private let movePet: (CGSize) -> Void
    private let sprite: (String) -> NSImage?
    private let spriteMetrics: (String) -> SpriteDisplayMetrics?
    @State private var dragTracker = PetDragTracker()
    @State private var showsStatus = false
    @State private var showsCollection = false
    @State private var showsBadgeCase = false
    @State private var showsStore = false
    @State private var showsDeviceSessions = false
    @State private var rosterReleaseChoice: UUID?
    @State private var showsBag = false
    @State private var storeCategory: InventoryCategory = .balls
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
                    spriteView(pet.name, size: 88, maxWidth: 112)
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
        .contextMenu {
            Button("앱 종료") { NSApp.terminate(nil) }
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 5)
                .onChanged { value in movePet(dragTracker.delta(for: value.translation)) }
                .onEnded { _ in dragTracker.reset() }
        )
        .popover(isPresented: $showsStatus, arrowEdge: .trailing) {
            statusContent
                .padding(12)
                .frame(width: 240)
        }
        .onAppear {
            if store.game.active == nil { showsStatus = true }
        }
        .onChange(of: store.game.active?.id) { _, id in
            if id != nil {
                showsStatus = false
                showsBadgeCase = false
                showsStore = false
                showsBag = false
            }
        }
        .onChange(of: showsStatus) { _, visible in
            if !visible {
                showsBadgeCase = false
                showsStore = false
                showsBag = false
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

    private var statusContent: some View {
        VStack(spacing: 8) {
            if let pet = store.game.active {
                if let completedEvolutionName {
                    evolutionCompletionScene(completedEvolutionName)
                } else if isEvolving, let evolution = pet.progression.pendingEvolution {
                    evolutionScene(evolution)
                } else {
                Text("\(pet.name) · Lv.\(pet.progression.profile.level)")
                    .font(.headline)
                ProgressView(value: Double(pet.progression.profile.experience % 100), total: 100)
                Text("XP \(pet.progression.profile.experience % 100)/100 · HP \(pet.hp)/\(pet.maxHP)")
                    .font(.caption)
                Text("상태 \(pet.status?.displayName ?? "정상")")
                    .font(.caption)
                    .foregroundStyle(pet.status == nil ? Color.secondary : Color.orange)
                Button(store.isSignedIn ? "GitHub 동기화 연결됨" : "GitHub 로그인 및 동기화") {
                    Task { await store.signInAndSync() }
                }
                .disabled(store.isSignedIn)
                if let syncStatus = store.syncStatus {
                    Text(syncStatus).font(.caption).foregroundStyle(.secondary)
                }
                if store.isSignedIn {
                    Button(showsDeviceSessions ? "기기 목록 닫기" : "연결된 기기 관리") {
                        showsDeviceSessions.toggle()
                        if showsDeviceSessions { Task { await store.refreshDeviceSessions() } }
                    }
                    if showsDeviceSessions {
                        if store.deviceSessions.isEmpty {
                            Text("연결된 기기가 없습니다").font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(store.deviceSessions) { device in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(device.deviceName).font(.caption.weight(.semibold))
                                    Text("최근 활동 \(device.lastSeenAt, style: .relative)").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("해제") { Task { await store.revokeDeviceSession(device.id) } }
                                    .font(.caption)
                            }
                        }
                    }
                }
                if store.hasSyncConflict {
                    Text("다른 기기에서 저장이 변경되었습니다")
                        .font(.caption.weight(.semibold))
                    HStack {
                        Button("이 기기 저장 사용") { store.resolveSyncConflict(useServer: false) }
                        Button("서버 저장 사용") { store.resolveSyncConflict(useServer: true) }
                    }
                }
                Text("¥\(store.game.money) · 볼 \(store.game.balls)")
                    .font(.caption)
                HStack {
                    Text("배지 \(store.game.gymBadgeTier)/\(GymBadge.allCases.count)")
                        .font(.caption)
                    Spacer()
                    Button("배지 케이스") { showsBadgeCase.toggle() }
                        .popover(isPresented: $showsBadgeCase, arrowEdge: .trailing) {
                            badgeCaseContent
                                .padding(16)
                                .frame(width: 340)
                        }
                }
                HStack {
                    Button("상점") { showsStore.toggle() }
                        .popover(isPresented: $showsStore, arrowEdge: .trailing) {
                            storeContent
                                .padding(16)
                                .frame(width: 360)
                        }
                    Spacer()
                    Button("가방") { showsBag.toggle() }
                        .popover(isPresented: $showsBag, arrowEdge: .trailing) {
                            bagContent
                                .padding(16)
                                .frame(width: 300)
                        }
                }
                if pet.progression.pendingEvolution != nil {
                    Text("오잉..? \(pet.name)의 상태가...!")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                    HStack {
                        Button("진화 시작") { startEvolution() }
                        Button("취소") { store.cancelPendingEvolution() }
                    }
                }
                if let encounter = store.game.pendingEncounter {
                    HStack {
                        spriteView(encounter.pokemon.name, size: 52)
                        Text("야생 \(encounter.pokemon.name) 등장!")
                    }
                    HStack {
                    Button("배틀") {
                        showsBadgeCase = false
                        showsStore = false
                        showsBag = false
                        store.startBattle()
                    }
                        Button("도망치다") { store.runAway() }
                    }
                }
                if let battle = store.game.battle {
                    spriteView(battle.wild.name, size: 60)
                    Text("\(battle.wild.name) HP \(battle.wild.hp)/\(battle.wild.maxHP)")
                    Text("상태 \(battle.wild.status?.displayName ?? "정상")")
                        .font(.caption)
                        .foregroundStyle(battle.wild.status == nil ? Color.secondary : Color.orange)
                    Text(battle.log).font(.caption)
                    if battle.wild.hp == 0 {
                        Button("전투 종료") { store.resolveVictory(capture: false) }
                    } else {
                        ForEach(pet.moves.indices, id: \.self) { slot in
                            Button("\(pet.moves[slot].name) · PP \(pet.moves[slot].pp)") {
                                store.useMove(at: slot)
                            }
                            .disabled(pet.moves[slot].pp == 0)
                        }
                        battleBagContent
                    }
                }
                Button("보관함 · \(store.game.pokemon.count)/\(store.rosterMaximumPokemonCount)마리") {
                    showsBadgeCase = false
                    showsCollection.toggle()
                }
                if showsCollection {
                    ForEach(store.game.pokemon) { pokemon in
                        Button("\(pokemon.name) Lv.\(pokemon.progression.profile.level)") {
                            store.chooseActive(pokemon.id)
                        }
                    }
                    Button("무료 휴식 · 20분") { store.freeRest() }
                }
                if !store.game.message.isEmpty { Text(store.game.message).font(.caption) }
                }
            } else {
                Text("스타팅 포켓몬을 선택하세요").font(.headline)
                HStack {
                    ForEach(["Bulbasaur", "Charmander", "Squirtle"], id: \.self) { name in
                        Button {
                            store.chooseStarter(name)
                        } label: {
                            VStack {
                                spriteView(name, size: 56)
                                Text(name).font(.system(size: 9))
                            }
                        }
                    }
                }
            }
            if store.game.requiresRosterCapacityResolution(maximumPokemonCount: store.rosterMaximumPokemonCount) {
                Divider()
                if let pending = store.game.pendingCapturedPokemon {
                    Text("포켓몬은 최대 \(store.rosterMaximumPokemonCount)마리까지 보유할 수 있어요")
                        .font(.caption.weight(.semibold))
                    HStack {
                        spriteView(pending.name, size: 44)
                        Text("새로 잡은 \(pending.name)을 보관하려면 한 마리를 놓아주세요")
                            .font(.caption)
                    }
                    ForEach(store.game.pokemon) { pokemon in
                        Button("\(pokemon.name)을 놓아주고 \(pending.name) 등록") {
                            rosterReleaseChoice = pokemon.id
                        }
                    }
                    Button("새로 잡은 \(pending.name) 놓아주기") {
                        rosterReleaseChoice = pending.id
                    }
                } else {
                    Text("저장된 포켓몬이 6마리를 넘습니다. 보관함을 정리해 주세요")
                        .font(.caption.weight(.semibold))
                    ForEach(store.game.pokemon) { pokemon in
                        Button("\(pokemon.name) Lv.\(pokemon.progression.profile.level) 놓아주기") {
                            rosterReleaseChoice = pokemon.id
                        }
                    }
                }
            }
            Button("앱 종료") { NSApp.terminate(nil) }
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
                Label("Poké Mart", systemImage: "storefront.fill")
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
            ForEach(StoreCatalog.offers.filter { $0.item.category == storeCategory }) { offer in
                storeOfferRow(offer)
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
            Button(unlocked ? "구매" : "잠김") { store.purchase(offer.item) }
                .disabled(!unlocked || store.game.money < offer.price)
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
