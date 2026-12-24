import AppKit
import PetDomain
import SwiftUI

extension PetView {
    var starterSelection: some View {
        StarterBriefcaseView(initialState: starterCandidate,
            onCandidateChange: { starterCandidate.remember($0) }) { species in
            guard store.canChooseStarter, store.game.pokemon.isEmpty, !store.gameCommandInFlight,
                  !(store.online?.accountOperationInFlight == true), !updateState.blocksGameplay else { return false }
            Task { await store.prepareStarter(species) }
            return true
        }
    }

    /// After beating Red, until claimed or put off for this panel opening (spec 2026-12-18-starter-briefcase-redesign).
    /// The reward takes over only the home state (the main menu, which a panel opens on, or the party) with nothing else
    /// waiting on the player. It replaces `statusContent`, so the menu is neither drawn nor given keys meanwhile, and
    /// 나중에 받기 or a closed result returns to it unchanged.
    var redRewardRegion: StarterRegion? {
        let away = !Self.isRewardHome(destination: destination, showsMainMenu: showsMainMenu) || localEncounterOffer != nil || battleGame.pendingEncounter != nil
            || store.tradeCenter?.isOpen == true || store.linkBattleCenter?.isOpen == true
        let blocked = away || store.online != nil || panelIsDualScreen || isBattleInProgress || evolutionPlayback != nil
            || promptsTrainerSetup || namingPokemonID != nil || store.game.nicknameOfferID != nil || awardedBadge != nil
            || selectedRecoveryItem != nil || presentsStatusModal // the modal hangs on statusContent, which the reward replaces
        return redRewardSession.region(pending: store.game.pendingRedReward(), blocked: blocked)
    }

    /// The menu screen shows no destination behind it, so with the menu open any last destination counts as home.
    static func isRewardHome(destination: PopoverDestination, showsMainMenu: Bool) -> Bool {
        showsMainMenu || destination == .party
    }

    func redRewardScreen(_ region: StarterRegion) -> some View {
        RedRewardView(initialState: RedRewardState(region: region),
            onClaim: { species in
                guard !store.gameCommandInFlight else { return nil }
                redRewardSession.claiming(region)
                // Saved before the message shows; nil means the save did not write and nothing was received.
                guard let claim = store.claimRedReward(species) else { return .failed }
                var box: String?
                if case .box(let index) = claim, store.game.storage.boxes.indices.contains(index) { box = store.game.storage.name(of: index) }
                return .received(species: species, claim: claim, boxName: box)
            },
            onLater: { redRewardSession.later() },
            onClose: { _ in redRewardSession.later() })
        .id(region)
    }

    /// The save file is there but cannot be read. Nothing is offered that would write over it.
    var unreadableSavePanel: some View {
        AdventureChoicePanel(title: L10n.t("저장한 모험을 불러오지 못했어요"),
            message: L10n.t("저장 파일은 그대로 보존했어요.\n저장 폴더와 접근 권한을 확인한 뒤 다시 확인해 주세요."),
            actions: [.init(id: "retry", title: L10n.t("다시 확인")) { store.retryLocalSave() },
                      .init(id: "dismiss", title: L10n.t("나중에")) { showsStatus = false }])
    }

    @ViewBuilder var adventureEntry: some View {
        if store.online == nil {
            AdventureChoicePanel(title: L10n.t("모험을 시작할까요?"), message: L10n.t("함께 모험할 첫 포켓몬을 골라 주세요."),
                actions: [.init(id: "new", title: L10n.t("새 모험"), enabled: store.canChooseStarter) { startsNewAdventure = true },
                          // Manual backup UI is reserved for a later release.
                          // .init(id: "backup", title: "백업 불러오기") { confirmationCursor = 0; showsRestoreConfirmation = true },
                          .init(id: "dismiss", title: L10n.t("나중에")) { showsStatus = false }])
        } else {
        // Online onboarding is retained but hidden in local v0.1.0.
        AdventureChoicePanel(title: L10n.t("모험을 시작할까요?"),
            message: L10n.t("처음이라면 새 모험을 시작하세요.\n다른 Mac의 모험은 GitHub 계정으로 불러올 수 있어요."),
            detail: restoreAttempted || (store.online?.connectionPhase ?? .local).needsAttention ? store.syncStatus : nil,
            busy: (store.online?.accountOperationInFlight == true),
            actions: [
                .init(id: "new", title: L10n.t("새 모험"), enabled: store.canChooseStarter) { startsNewAdventure = true },
                .init(id: "restore", title: L10n.t("기존 모험 불러오기")) {
                    if (store.online?.hasSyncConflict == true) { navigate(to: .account); return }
                    Task {
                        await store.online?.restoreAdventure()
                        restoreAttempted = true
                        if (store.online?.hasSyncConflict == true) { navigate(to: .account) }
                    }
                },
                .init(id: "dismiss", title: L10n.t("나중에")) { showsStatus = false }
            ])
        }
    }

    @ViewBuilder func firstPokemonGuide(_ species: String) -> some View {
        if store.online == nil {
            AdventureChoicePanel(title: L10n.t("{pokemon|을/를} 선택했어요!", ["pokemon": PokemonDisplayName.name(for: species)]),
                message: L10n.t("Claude Code·Codex의 로컬 토큰으로 성장해요. 웹·클라우드 작업은 기록이 없어 세지 않아요.\nClaude·ChatGPT 앱 활동도 성장에 반영해요. 대화 내용이나 앱의 토큰은 수집하지 않아요."),
                pokemon: species, actions: [.init(id: "start", title: L10n.t("모험 시작")) { store.dismissFirstPokemonGuide() }])
        } else {
        AdventureChoicePanel(title: L10n.t("{pokemon|을/를} 선택했어요!", ["pokemon": PokemonDisplayName.name(for: species)]),
            message: L10n.t("Claude Code나 Codex 작업이 확인되면 펫이 춤춰요.\n그 작업에서 사용한 토큰으로 경험치가 쌓여요."),
            detail: (store.online?.connectionPhase ?? .local).title + ((store.online?.isSignedIn == true) ? L10n.t(" · AI 작업을 시작해 보세요.") : L10n.t(" · 로그인하면 온라인 모험을 이어갈 수 있어요.")),
            pokemon: species, busy: (store.online?.accountOperationInFlight == true),
            actions: [
                .init(id: "connect", title: (store.online?.isSignedIn == true) ? L10n.t("연결 상태 확인") : L10n.t("GitHub 연결하기")) {
                    if (store.online?.isSignedIn == true) { showsConnectionPanel = true }
                    else { Task { await store.online?.signInAndSync() } }
                },
                .init(id: "dismiss", title: (store.online?.isSignedIn == true) ? L10n.t("모험 시작") : L10n.t("나중에")) { store.dismissFirstPokemonGuide() }
            ])
        }
    }

    @ViewBuilder var connectionPanel: some View {
        if store.online == nil {
            AdventureChoicePanel(title: L10n.t("로컬 저장"), message: store.connectionIssue ?? L10n.t("이 Mac에 모험을 저장합니다."),
                actions: [
                    .init(id: "retry", title: L10n.t("저장 다시 확인")) { store.retryLocalSave() },
                    .init(id: "close", title: L10n.t("닫기")) { showsConnectionPanel = false; store.dismissConnectionIssue() }
                ])
        } else {
        AdventureChoicePanel(title: (store.online?.connectionPhase ?? .local).title,
            message: store.connectionIssue ?? store.syncStatus ?? L10n.t("연결과 저장 상태를 확인할 수 있어요."),
            detail: L10n.t("다시 확인은 저장 상태만 확인해요. 구매나 배틀 행동을 새로 실행하지 않아요."),
            busy: (store.online?.accountOperationInFlight == true) || (store.online?.connectionPhase ?? .local) == .checking,
            actions: [
                .init(id: "account", title: (store.online?.hasSyncConflict == true) ? L10n.t("저장본 선택하기") : L10n.t("계정 화면")) {
                    showsConnectionPanel = false; store.dismissConnectionIssue(); navigate(to: .account)
                },
                .init(id: "retry", title: L10n.t("다시 확인"), enabled: !(store.online?.hasSyncConflict == true)) { Task { await store.online?.retryConnection() } },
                .init(id: "dismiss", title: L10n.t("닫기")) { showsConnectionPanel = false; store.dismissConnectionIssue() }
            ])
        }
    }

    @ViewBuilder
    var rosterResolutionContent: some View {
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

    var learningPanelPokemon: GamePokemon? {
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

    /// Saves the Lounge on/off choice and records it (spec 2026-12-03-lounge-setting).
    func selectLounge(_ on: Bool) {
        guard on != loungeEnabled else { return }
        loungeEnabled = on
        // The menu gains or loses entries; an old cursor (settings is 8 of 9 with it off) would index past the end.
        menuCursor = PopoverDestination.menuOrder.firstIndex(of: destination) ?? 0
        store.recordLoungeChoice(enabled: on)
    }

    /// Arrow keys walk the local settings in screen order; Enter presses the focused control.
    func handleSettingsKey(_ key: GameKey) -> Bool {
        if case .nearby(let option) = focusedSettingsRow, key == .left || key == .right,
           let preferences = store.tradeCenter?.preferences {
            option.set(preferences, key == .right)
            return true
        }
        switch key {
        case .left where focusedSettingsRow == .lounge, .right where focusedSettingsRow == .lounge:
            selectLounge(key == .right) // The switch: → is on, ← is off.
        case .up, .down, .left, .right:
            settingsCursor = GameListNavigation.move(key, index: settingsCursor, selectable: Array(LocalSettingsRow.all.indices))
        case .confirm:
            switch focusedSettingsRow {
            case .cloud: onOpenCloud()
            case .notifications: store.openNotificationSettings()
            case .language(let option): LanguageSettingRow.select(option)
            case .lounge: selectLounge(!loungeEnabled)
            case .nearby(let option):
                if let preferences = store.tradeCenter?.preferences { option.set(preferences, !option.value(preferences)) }
            case .update: onCheckUpdates(true)
            case .reset: askToResetData()
            case nil: break
            }
        default: return false
        }
        return true
    }

    func askToResetData() {
        confirmationCursor = 0
        gameConfirmation = .resetData
    }

    var focusedSettingsRow: LocalSettingsRow? {
        LocalSettingsRow.all.indices.contains(settingsCursor) ? LocalSettingsRow.all[settingsCursor] : nil
    }

    @ViewBuilder var accountContent: some View {
        if store.online == nil {
            VStack(alignment: .leading, spacing: 16) {
                // Returning to the first control scrolls the heading back into view.
                Text(L10n.t("이 Mac의 모험")).font(HGSS.font(18, bold: true)).id(LocalSettingsRow.cloud.line)
                Text(L10n.t("모험은 이 Mac에 자동으로 저장됩니다.")).font(HGSS.font(14))
                Button(L10n.t("로그인 및 클라우드 저장")) { settingsCursor = 0; onOpenCloud() }
                    .buttonStyle(HGSSButtonStyle(selected: focusedSettingsRow == .cloud))
                // Manual backup UI is reserved for a later release.
                // Button("백업 내보내기") { store.exportLocalSave() }
                // Button("백업 불러오기") { confirmationCursor = 0; showsRestoreConfirmation = true }
                Text(store.notificationStatus).font(HGSS.font(14))
                Button(L10n.t("알림 설정")) { settingsCursor = 1; store.openNotificationSettings() }
                    .buttonStyle(HGSSButtonStyle(selected: focusedSettingsRow == .notifications))
                    .id(LocalSettingsRow.notifications.line)
                if let message = store.accountMessage { Text(message).font(HGSS.font(14)) }
                LanguageSettingRow(focused: focusedSettingsRow?.language).id(LocalSettingsRow.language(.system).line)
                LoungeSettingRow(focused: focusedSettingsRow == .lounge, onSelect: selectLounge).id(LocalSettingsRow.lounge.line)
                if let preferences = store.tradeCenter?.preferences {
                    Text(L10n.t("카드를 숨기면 신청을 받지 않고 직접 신청만 할 수 있어요."))
                        .font(HGSS.font(14))
                    ForEach(NearbyOption.allCases, id: \.self) { option in
                        HGSSSwitchRow(title: option.title, isOn: option.value(preferences),
                                      isFocused: focusedSettingsRow == .nearby(option)) {
                            option.set(preferences, !option.value(preferences))
                        }
                        .id(LocalSettingsRow.nearby(option).line)
                    }
                }
                AppUpdateSettingsRow(isFocused: focusedSettingsRow == .update) { onCheckUpdates(true) }
                    .id(LocalSettingsRow.update.line)
                Button(L10n.t("데이터 초기화")) { settingsCursor = LocalSettingsRow.all.count - 1; askToResetData() }
                    .buttonStyle(HGSSButtonStyle(selected: focusedSettingsRow == .reset))
                    .id(LocalSettingsRow.reset.line)
            }
        } else {
        // GitHub, account deletion, device sessions and PvP stay hidden in local v0.1.0.
        AccountPanel(store: store, state: $accountPanel, onCheckUpdates: onCheckUpdates,
            onInvitations: { showsBattleInvitations = true })
    }

    }

    var rosterReleaseDialogTitle: String {
        guard let id = rosterReleaseChoice else { return L10n.t("포켓몬 놓아주기") }
        if let pending = store.game.pendingCapturedPokemon, id == pending.id {
            return L10n.t("새로 잡은 {pokemon|을/를} 놓아줄까요?", ["pokemon": PokemonDisplayName.name(of: pending)])
        }
        let name = store.game.pokemon.first(where: { $0.id == id }).map { PokemonDisplayName.name(of: $0) } ?? L10n.t("포켓몬")
        return L10n.t("{pokemon|을/를} 놓아줄까요?", ["pokemon": name])
    }

    var rosterReleaseActionTitle: String {
        guard let id = rosterReleaseChoice else { return L10n.t("놓아주기") }
        if let pending = store.game.pendingCapturedPokemon, id == pending.id { return L10n.t("새 포켓몬 놓아주기") }
        if let pending = store.game.pendingCapturedPokemon { return L10n.t("기존 포켓몬 놓아주고 {pokemon} 등록", ["pokemon": PokemonDisplayName.name(of: pending)]) }
        return L10n.t("포켓몬 놓아주기")
    }

    var storageContent: some View {
        HGSSPCStorageView(game: store.game, sprite: sprite, menuIcon: menuIcon,
            apply: { change in store.game.battle != nil ? .inBattle : store.changeStorage(change) },
            onClose: returnToLounge,
            onNickname: { namingPokemonID = $0 })
    }

    // MARK: Trainer Card (spec 2026-11-21-trainer-card)

    @ViewBuilder var trainerCardContent: some View {
        if destination == .trade, !promptsTrainerSetup, store.game.trainer != nil, let center = store.tradeCenter {
            switch CommunicationMode.resolved(communicationMode, tradeInProgress: center.isOpen,
                                              battleInProgress: store.linkBattleCenter?.isOpen == true) {
            case .menu:
                HGSSCommunicationMenu(pending: pendingCommunication, sender: pendingTrainerName,
                    onTrade: { communicationMode = .trade }, onBattle: { communicationMode = .battle },
                    onBack: returnToLounge)
            case .trade:
                HGSSTradeScreen(center: center, game: store.game, icon: { AnyView(menuIconView($0, size: $1)) },
                    sprite: { HGSSBattleSpriteStore.image(name: $0, back: false, bundle: environmentAssetBundle) },
                    isPanelVisible: { showsStatus },
                    onClose: returnToLounge)
            case .battle:
                if let battle = store.linkBattleCenter {
                    HGSSLinkBattleScreen(center: battle, game: store.game, isPanelVisible: { showsStatus },
                        menuIcon: menuIcon,
                        onClose: returnToLounge)
                }
            }
        } else if let trainer = store.game.trainer, !editsTrainer {
            HGSSTrainerCardScreen(game: store.game, trainer: trainer, onEdit: { editsTrainer = true },
                onClose: { menuCursor = PopoverDestination.menuOrder.firstIndex(of: destination) ?? 0; showsMainMenu = true })
        } else {
            HGSSTrainerSetupFlow(current: store.game.trainer, onCommit: { name, appearance in
                guard store.changeStorage({ $0.setTrainer(name: name, appearance: appearance) }) == nil else { return false }
                editsTrainer = false
                return true
            }, onCancel: {
                if promptsTrainerSetup { trainerSetupDismissed = true }
                else if store.game.trainer != nil { editsTrainer = false }
                else if destination == .trade { returnToLounge() }
                else if destination == .trainerCard { showsMainMenu = true }
                else { showsStatus = false }
            })
        }
    }

    // MARK: Nicknames (spec 2026-11-16-pokemon-nickname)

    private func pokemon(withID id: UUID) -> GamePokemon? {
        store.game.pokemon.first { $0.id == id }
            ?? store.game.storage.boxes.lazy.flatMap(\.slots).compactMap { $0 }.first { $0.id == id }
    }

    /// A just-caught Pokémon still waiting for "Give it a nickname?", once the battle dialogue is over.
    var nicknameOfferPokemon: GamePokemon? {
        guard namingPokemonID == nil, store.localBattleSteps.isEmpty, store.game.battle == nil,
              let id = store.game.nicknameOfferID else { return nil }
        return pokemon(withID: id)
    }

    var pokemonBeingNamed: GamePokemon? { namingPokemonID.flatMap { pokemon(withID: $0) } }

    @ViewBuilder var namingOverlay: some View {
        if let pokemon = pokemonBeingNamed {
            let id = pokemon.id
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
                menuIconView(pokemon.appearanceName)
            }
            .id(id)
        }
    }

    func nicknameQuestion(_ pokemon: GamePokemon) -> some View {
        HGSSNicknameQuestion(name: PokemonDisplayName.name(of: pokemon), cursor: $nicknameQuestionCursor,
                             onYes: { nicknameQuestionCursor = 0; namingPokemonID = pokemon.id },
                             onNo: { nicknameQuestionCursor = 0; store.dismissNicknameOffer() }) {
            frontSpriteView(pokemon)
        }
    }

    /// The badge case's challenge buttons ask first (spec 2026-11-28-gym-challenge-confirmation).
    private func askToChallenge(_ title: String, start: @escaping () -> Void) {
        confirmationCursor = 0
        gameConfirmation = .challenge(title: title) {
            battleMenu = "main"; battleCursor = 0
            destination = .battle
            start()
        }
    }

    var badgeCaseContent: HGSSGymChallengeView {
        HGSSGymChallengeView(game: store.game, signedIn: store.online == nil || (store.online?.isSignedIn == true),
            busy: store.gameCommandInFlight || (store.online?.hasSyncConflict == true) || store.online?.pvpBattle?.isActive == true,
            feedback: store.battleFeedback,
            selection: badgeSelection, focus: badgeFocus,
            onSelect: { badgeSelection = $0 }, onFocus: { badgeFocus = $0 }, onBack: openMainMenu,
            onStartTrainer: { trainer in
                // Unknown until the first battle starts, like its card (spec 2026-12-09-boss-page).
                let name = HGSSGymChallengeView.isKnown(trainer, game: store.game) ? trainer.name : "???"
                askToChallenge(L10n.t("{name}에게 도전할까요?", ["name": name])) { store.startTrainerBattle(trainer) }
            },
            onRematch: { badge in
                askToChallenge(L10n.t("{name}에게 재대결을 신청할까요?", ["name": badge.leaderName])) { store.rematchGym(badge) }
            },
            onJohto: { command, name in
                let question = if case .rematchJohtoGym = command {
                    L10n.t("{name}에게 재대결을 신청할까요?", ["name": name])
                } else {
                    L10n.t("{name}에게 도전할까요?", ["name": name])
                }
                askToChallenge(question) { store.startJohtoBattle(command) }
            }) { badge in
                askToChallenge(L10n.t("{name}에게 도전할까요?", ["name": badge.leaderName])) { store.startGym(badge) }
            }
    }

    var storeContent: some View {
        let offers = store.online == nil ? StoreCatalog.visibleOffers(in: store.game) : store.serverStoreOffers.filter { $0.item != .ether && $0.item != .maxEther }
        // A waiting wild encounter or unread battle dialogue blocks the local purchase; say so instead of failing silently.
        let inBattle = store.online == nil && (!store.game.canShop || !store.localBattleSteps.isEmpty)
        return HGSSItemBrowser(
            categories: InventoryCategory.shopPockets, category: $storeCategory,
            entries: offers.map { offer in
                let unlocked = offer.isUnlocked(in: store.game)
                let quantity = "\(store.game.inventory.quantity(of: offer.item))"
                let badges = "\(offer.requiredBadgeTier)", level = "\(offer.requiredPetLevel)"
                let requirement = offer.usesOwnedPokemonLevel
                    ? L10n.t("배지 {requiredBadgeTier}개 · 파티나 박스에 Lv.{requiredPetLevel} 이상 한 마리", ["requiredBadgeTier": badges, "requiredPetLevel": level])
                    : L10n.t("배지 {requiredBadgeTier}개 · 대표 포켓몬 Lv.{requiredPetLevel} 이상", ["requiredBadgeTier": badges, "requiredPetLevel": level])
                let explanation = offer.usesOwnedPokemonLevel
                    ? L10n.t("보유 ×{quantity} · 구입 조건: {requirement}", ["quantity": quantity, "requirement": requirement])
                    : L10n.t("보유 ×{quantity} · 구입 조건: 배지 {requiredBadgeTier}개, 대표 포켓몬 Lv.{requiredPetLevel} 이상", ["quantity": quantity, "requiredBadgeTier": badges, "requiredPetLevel": level])
                let isFull = store.online == nil && store.game.inventory.quantity(of: offer.item) >= Inventory.maximumQuantity
                return .init(item: offer.item, detail: HGSSCurrency.yen.amount(offer.price),
                    explanation: explanation,
                    actionTitle: !unlocked ? L10n.t("잠김") : isFull ? L10n.t("최대 보유") : L10n.t("1개 구입"), canAct: unlocked && !isFull && !inBattle && !store.gameCommandInFlight,
                    maximumQuantity: store.online == nil ? store.game.purchasableQuantity(of: offer.item) : nil, unitPrice: offer.price,
                    heldQuantity: store.game.inventory.quantity(of: offer.item),
                    refusal: inBattle ? L10n.t("배틀이 끝나면 살 수 있어요.") : !unlocked ? L10n.t("아직 살 수 없는 상품이에요.")
                        : isFull ? L10n.t("{item}은(는) 최대 {maximumQuantity}개까지 가질 수 있습니다.", ["item": offer.item.displayName, "maximumQuantity": "\(Inventory.maximumQuantity)"]) : nil,
                    requirement: unlocked ? nil : requirement)
            },
            money: store.game.money, notice: shopNotice,
            emptyMessage: L10n.t("상품을 불러오지 못했습니다. 다시 시도해 주세요."),
            emptyAction: nil, onCancel: returnToLounge
        ) { item in
            guard let offer = offers.first(where: { $0.item == item }) else { return }
            if store.online == nil && store.game.inventory.quantity(of: item) >= Inventory.maximumQuantity {
                shopNotice = L10n.t("{item}은(는) 최대 {maximumQuantity}개까지 가질 수 있습니다.", ["item": item.displayName, "maximumQuantity": "\(Inventory.maximumQuantity)"])
            } else if store.game.money < offer.price {
                shopNotice = L10n.t("잔액이 부족합니다. 필요한 금액: {price}원", ["price": "\(offer.price)"])
            } else {
                store.purchase(item, quantity: 1)
                shopNotice = store.online == nil ? (store.connectionIssue ?? store.game.message) : L10n.t("{item} 구매를 요청했습니다.", ["item": item.displayName])
            }
        } onPurchase: { item, quantity in
            store.purchase(item, quantity: quantity)
            shopNotice = store.connectionIssue ?? store.game.message
        }
        .onAppear { shopNotice = store.takeEvolutionStoneShopNotice() }
        .onChange(of: storeCategory) { _, _ in shopNotice = nil }
        .accessibilityLabel(L10n.t("프렌들리숍, 보유 금액 {money}원", ["money": "\(store.game.money)"]))
    }

    /// Battle Frontier exchange: the shop screen paid in BP (docs/specs/2026-11-30-lounge-frontier-bp.md).
    var exchangeContent: some View {
        let offers = exchangeCounter.offers
        let inBattle = !store.game.canShop || !store.localBattleSteps.isEmpty
        func fullNotice(_ item: InventoryItem) -> String {
            L10n.t("{item}은(는) 최대 {maximumQuantity}개까지 가질 수 있습니다.", ["item": item.displayName, "maximumQuantity": "\(Inventory.maximumQuantity)"])
        }
        return HGSSItemBrowser(
            categories: [.technicalMachines], category: .constant(.technicalMachines),
            entries: offers.map { offer in
                let held = store.game.inventory.quantity(of: offer.item)
                let isFull = held >= Inventory.maximumQuantity
                return .init(item: offer.item, detail: HGSSCurrency.battlePoints.amount(offer.price),
                    // The slot shows the TM by number as in the original, so the description names its move.
                    explanation: offer.item.technicalMachineMoveID.flatMap { id in
                        MoveInformation.catalog.first { $0.id == id }.map { L10n.t("{move}: {description}",
                            ["move": MoveDisplayName.name(for: "", moveId: id), "description": $0.localizedDescription]) }
                    } ?? offer.item.shopUsageDescription,
                    actionTitle: isFull ? L10n.t("최대 보유") : L10n.t("1개 교환"),
                    canAct: !isFull && !inBattle && !store.gameCommandInFlight,
                    maximumQuantity: store.game.exchangeableQuantity(of: offer.item), unitPrice: offer.price, heldQuantity: held,
                    refusal: inBattle ? L10n.t("배틀이 끝나면 교환할 수 있어요.") : isFull ? fullNotice(offer.item) : nil)
            },
            money: store.game.battlePoints, notice: shopNotice,
            emptyMessage: L10n.t("지금은 교환할 수 있는 상품이 없어요."), emptyAction: nil, onCancel: returnToLounge,
            action: { item in
                guard let offer = offers.first(where: { $0.item == item }) else { return }
                if store.game.inventory.quantity(of: item) >= Inventory.maximumQuantity {
                    shopNotice = fullNotice(item)
                } else if store.game.battlePoints < offer.price {
                    shopNotice = L10n.t("BP가 부족합니다. 필요한 BP: {price}", ["price": "\(offer.price)"])
                } else {
                    exchange(item, quantity: 1)
                }
            },
            onPurchase: { item, quantity in exchange(item, quantity: quantity) },
            currency: .battlePoints)
        .accessibilityLabel(L10n.t("BP 교환, 보유 {points} BP", ["points": "\(store.game.battlePoints)"]))
    }

    private func exchange(_ item: InventoryItem, quantity: Int) {
        shopNotice = store.exchangeBattlePoints(for: item, quantity: quantity)
            ? store.game.message : store.connectionIssue ?? L10n.t("교환하지 못했어요. BP와 가방은 그대로예요.")
    }

    var loungeContent: some View {
        HGSSLoungeView(walker: $loungeWalker,
            playerSheet: store.game.trainer?.appearance == .female ? "lounge-actor-heroine" : "lounge-actor-hero",
            playerName: store.game.trainer?.name ?? "",
            healProgress: { store.game.centerHealProgress(now: Date()) },
            onHeal: { store.healAtCenter() },
            money: { store.game.money },
            onVend: { store.vend($0) },
            onUse: openLoungeService,
            onLeave: openMainMenu,
            introPending: !loungeIntroSeen,
            onIntroShown: { loungeIntroSeen = true },
            partyCount: { store.game.pokemon.count },
            eggOffer: { store.game.eggOffer() },
            onEgg: { store.receiveEgg() },
            onFacility: { store.recordLoungeFacility($0.analyticsName) })
    }

    /// A counter opens its existing screen; closing it comes back through `returnToLounge`.
    func openLoungeService(_ service: LoungeService) {
        screenEntry += 1
        switch service {
        case .shop: storeCategory = .balls; shopNotice = nil; destination = .store
        case .pc: destination = .storage
        case .trade: communicationMode = .trade; destination = .trade
        case .battle: communicationMode = .battle; destination = .trade
        case .exchange(let counter): exchangeCounter = counter; shopNotice = nil; destination = .exchange
        // The vending machine sells and the TV shows its news in the field (HGSSLoungeView).
        case .heal, .drinks, .tv, .guide: break
        }
    }

    var bagContent: some View {
        let pockets = store.online == nil ? store.game.inventory.fieldBagPockets : InventoryCategory.battleBagPockets
        let categories = bagRecoveryOnly ? [.medicine] : pockets
        let category = categories.contains(bagCategory) ? bagCategory : .medicine
        let isMachinePocket = category == .technicalMachines
        let showsMachineSamples = isMachinePocket && previewsMachineTypes
        let items = showsMachineSamples ? InventoryItem.technicalMachineTypeSamples : store.game.inventory.bagItems(in: category)
        let gives = store.online == nil && store.game.battle == nil && !bagRecoveryOnly
        let givesOnly = heldItemRecipientID != nil
        return VStack(spacing: 4) {
            HGSSItemBrowser(
                categories: categories,
                category: Binding(get: { category }, set: { bagCategory = $0 }),
                entries: items.map { item in
                    .init(item: item, detail: "×\(showsMachineSamples ? 1 : store.game.inventory.quantity(of: item))",
                        explanation: item.technicalMachineMoveID.flatMap { id in
                            MoveInformation.catalog.first { $0.id == id }?.localizedDescription
                        } ?? item.effectDescription,
                        actionTitle: item.category == .balls ? L10n.t("배틀용") : L10n.t("사용한다"),
                        // Held items, berries and the Exp. Share are only held; vitamins work outside battle only.
                        canAct: !givesOnly && ([.medicine, .pp, .technicalMachines].contains(item.category)
                            || ([.items, .vitamins].contains(item.category) && item != .expShare && store.game.battle == nil)),
                        canGive: item.isHoldable, heldQuantity: store.game.inventory.quantity(of: item),
                        confirmation: isMachinePocket && !showsMachineSamples ? MachineTeachingPanel.bootMessages(item) : [])
                },
                money: nil, notice: nil,
                // An empty pocket shows only its empty slots, as in HGSS.
                emptyMessage: "", emptyAction: nil,
                onCancel: {
                    if bagReturnsToEncounter { bagReturnsToEncounter = false; destination = .battle }
                    else if givesOnly { destination = .party } else { showsMainMenu = true }
                },
                action: { givingItem = nil; selectedRecoveryItem = $0 }, showsBagInspector: !bagRecoveryOnly,
                onGive: gives ? { givingItem = $0; selectedRecoveryItem = $0 } : nil, givesDirectly: givesOnly,
                onToss: gives ? { item, count in _ = store.changeHeldItem { $0.tossItem(item, count: count) } } : nil,
                onMove: gives ? { item, index in _ = store.changeHeldItem { $0.moveBagItem(item, to: index) } } : nil)
        }
    }

    @ViewBuilder func recoverySelection(_ item: InventoryItem) -> some View {
        if item == .heartScale {
            MoveRelearnerPanel(party: store.game.pokemon, scales: store.game.inventory.quantity(of: item),
                relearnable: { store.game.relearnableMoves(for: $0) }, icon: { AnyView(menuIconView($0.appearanceName)) },
                portrait: { AnyView(frontSpriteView($0)) },
                onBack: { selectedRecoveryItem = nil },
                onRelearn: { store.relearnMove($0, pokemonID: $1, replacing: $2) })
        } else if item.category == .items {
            EvolutionStonePanel(item: item, party: store.game.pokemon,
                target: { store.game.evolutionStoneTarget(item, for: $0.id) },
                icon: { AnyView(menuIconView($0.appearanceName)) }, onBack: { id in
                selectedRecoveryItem = nil
                if let id {
                    postEvolutionLearnerID = id
                    deferredLearningID = nil
                }
            }, onUse: { id, target in
                guard store.useEvolutionStone(item, pokemonID: id, expecting: target) else { return nil }
                return store.game.pokemon.first { $0.id == id }
            })
        } else {
            RecoveryItemPanel(store: store, item: item, selectedPokemonID: $selectedPartyID,
                sprite: { menuIconView($0) },
                // HGSS returns from the battle party screen to the bag, not to the command menu.
                onBack: { selectedRecoveryItem = nil; battleRisingHP = nil; if store.game.battle != nil { battleMenu = "bag" } },
                onUse: { useRecovery(item, pokemonID: $0, moveSlot: $1) },
                onRisingHP: { id, hp in battleRisingHP = hp.map { (id, $0) } })
        }
    }
}
