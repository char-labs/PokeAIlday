import AppKit
import PetDomain
import SwiftUI

extension PetView {
    var menuAttention: MainMenuAttention {
        MainMenuAttention(game: store.game, steps: store.localBattleSteps,
            hasRemoteBattle: store.online?.pvpBattle != nil || store.online?.battlePresentation != nil,
            canPresentMoveLearning: store.canPresentMoveLearning)
    }

    var pendingCommunication: CommunicationMode? {
        if store.tradeCenter?.session?.phase == .incoming { return .trade }
        if store.linkBattleCenter?.session?.phase == .incoming { return .battle }
        return nil
    }

    var pendingRequestLabel: String? {
        switch pendingCommunication {
        case .trade: return L10n.t("교환 신청")
        case .battle: return L10n.t("대전 신청")
        default: return nil
        }
    }

    var pendingTrainerName: String? {
        switch pendingCommunication {
        case .trade: return store.tradeCenter?.session?.peer.name
        case .battle: return store.linkBattleCenter?.session?.peer.name
        default: return nil
        }
    }

    private func menuNotices(_ item: PopoverDestination) -> [String] {
        switch item {
        case .trade, .lounge: return pendingRequestLabel.map { [$0] } ?? []
        case .battle: return menuAttention.battleBadge.map { [$0] } ?? []
        case .party: return menuAttention.pokemonBadges
        case .badges: return store.game.hasNewSpecialTrainer ? [L10n.t("새 보스")] : []
        case .pet: return petPageSeen || store.game.active == nil ? [] : [L10n.t("새로")]
        default: return []
        }
    }

    private var popoverPrompt: String {
        // On the 펫 entry the message box teaches the other way in, where it is used (spec 2026-12-17 item 3).
        if showsMainMenu { return PopoverDestination.menuOrder[menuCursor] == .pet
            ? L10n.t("바탕화면의 펫을 우클릭해도 열 수 있어요.") : menuAttention.prompt }
        if selectedRecoveryItem != nil { return store.recoveryMessage
            ?? (store.game.battle != nil ? L10n.t("어느 포켓몬에게 쓰겠습니까?") : L10n.t("어느 포켓몬에게 사용할까요?")) }
        switch destination {
        case .party:
            if showsPartySummary { return L10n.t("포켓몬의 상태를 확인해 주세요.") }
            if partySwapSourceID != nil { return L10n.t("어디로 이동할까요?") }
            if let partyNotice { return partyNotice }
            if let notice = menuAttention.learningAfterBattle { return notice }
            if let id = partyMenuID, let pokemon = store.game.pokemon.first(where: { $0.id == id }) {
                return L10n.t("{pokemon|을/를} 어떻게 할까요?", ["pokemon": PokemonDisplayName.name(of: pokemon)])
            }
            return L10n.t("포켓몬을 선택해 주세요.")
        case .store: return L10n.t("어떤 도구를 구입할까요?")
        case .exchange: return L10n.t("어떤 상품으로 교환할까요?")
        case .lounge: return ""
        case .bag: return L10n.t("사용할 도구를 선택해 주세요.")
        case .battle: return L10n.t("다음 행동을 선택해 주세요.")
        case .badges: return L10n.t("배지를 모아 보세요.")
        case .account: return store.online == nil ? "" : L10n.t("연결 상태를 확인해 주세요.")
        case .storage: return store.online == nil ? L10n.t("포켓몬을 선택해 주세요.") : L10n.t("PC 보관함은 로컬 모험에서 쓸 수 있어요.")
        case .trade: return L10n.t("교환은 로컬 모험에서 쓸 수 있어요.")
        case .pet: return showsGitHubPet ? L10n.t("GitHub 프로필 README에 대표 펫을 올려요.")
            : L10n.t("바탕화면의 펫을 우클릭해도 바꿀 수 있어요.")
        case .trainerCard: return store.online == nil ? L10n.t("카드를 클릭하면 뒤집혀요.") : L10n.t("트레이너 카드는 로컬 모험에서 쓸 수 있어요.")
        }
    }

    private func menuTitle(_ destination: PopoverDestination) -> String {
        if store.online == nil && destination == .account { return L10n.t("설정") }
        if destination == .badges {
            return PopoverDestination.badgesTitle(bossesRevealed: !HGSSGymChallengeView.bosses(for: store.game).isEmpty)
        }
        // HGSS lists the Trainer Card under the player's name.
        if destination == .trainerCard, store.online == nil, let name = store.game.trainer?.name { return name }
        return destination.title
    }

    private func menuIcon(_ destination: PopoverDestination) -> String {
        guard destination == .badges else { return destination.icon }
        let game = store.game
        return PopoverDestination.badgeIcon(badges: game.gymBadgeTier, johtoBadges: game.johtoBadgeTier, beatGreenAndRed: game.hasDefeated(.green) && game.hasDefeated(.red),
                                            beatLance: game.hasDefeated(JohtoBoss.lance))
    }

    var statusContent: some View {
        VStack(spacing: usesItemCanvas || usesBattleSurface || usesStarterCanvas || usesTrainerCanvas || usesStorageCanvas || usesLoungeCanvas ? 0 : 4) {
            if let evolutionPlayback {
                evolutionScene(evolutionPlayback)
            } else {
            if selectedRecoveryItem == nil && !usesItemCanvas && !usesPartyCanvas && !usesSummaryCanvas && !usesBattleSurface && !usesStarterCanvas && !usesTrainerCanvas && !usesStorageCanvas && !usesLoungeCanvas {
            HStack {
                let heading = showsMainMenu ? PopoverDestination.menuOrder[menuCursor] : destination
                HGSSMenuHeading(title: menuTitle(heading), icon: menuIcon(heading), image: heading == .pet ? petMenuImage : nil)
                Spacer()
                // No 메뉴 button: the prompt bar's 돌아가기 below already returns to the menu.
            }
            .padding(.horizontal, 6)
            }
            if promptsTrainerSetup {
                trainerCardContent
            } else if showsMainMenu {
              LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: HGSS.Metrics.inset) {
                ForEach(PopoverDestination.menuOrder) { item in
                    Button {
                        bagRecoveryOnly = false
                        navigate(to: item)
                    } label: {
                        HGSSMenuButtonLabel(title: menuTitle(item), icon: menuIcon(item), image: item == .pet ? petMenuImage : nil,
                                            notices: menuNotices(item))
                        .pixelPanel(fill: PopoverDestination.menuOrder[menuCursor] == item ? HGSS.darkGreen : HGSS.menuGreen, lineWidth: 1)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white)
                    .onHover { hovering in
                        if hovering { menuCursor = PopoverDestination.menuOrder.firstIndex(of: item) ?? 0 }
                    }
                }
              }
              .padding(EdgeInsets(top: HGSS.Metrics.inset, leading: 12, bottom: HGSS.Metrics.inset, trailing: 12))
              Spacer(minLength: 0)
            } else if let item = selectedRecoveryItem, !usesBattleCanvas {
                if givingItem == item {
                    HeldItemPanel(item: item, party: store.game.pokemon, recipientID: heldItemRecipientID,
                        icon: { AnyView(menuIconView($0.appearanceName)) }, onBack: closeHeldItemPanel,
                        onGive: { id in store.changeHeldItem { $0.giveItem(item, to: id) } })
                } else if item.category == .technicalMachines {
                    MachineTeachingPanel(item: item, party: store.game.pokemon,
                        canUse: store.game.inventory.quantity(of: item) > 0 && store.game.battle == nil && store.canPresentMoveLearning,
                        icon: { AnyView(menuIconView($0.appearanceName)) }, onBack: { selectedRecoveryItem = nil },
                        onTeach: { store.teachMachine(item, pokemonID: $0, replacing: $1) })
                } else {
                    recoverySelection(item).frame(width: 512, height: usesRelearnerCanvas ? 768 : 384)
                }
            } else if usesTrainerCanvas {
                trainerCardContent.id(screenEntry)
            } else if usesLoungeCanvas {
                loungeContent
            } else if usesStorageCanvas {
                storageContent.id(screenEntry)
            } else if usesSummaryCanvas {
                partyContent
            } else if usesStarterCanvas {
                starterSelection
            } else if usesItemCanvas || usesBattleSurface {
                Group {
                    if usesBattleSurface { battleContent } else { itemCanvasContent(for: destination) }
                }
                // The bag and shop leave through their own 돌아가기 button.
            } else {
            ScrollViewReader { list in
            ScrollView {
                Group {
                    if let item = selectedRecoveryItem {
                        recoverySelection(item)
                    } else {
                        switch destination {
                        case .party: partyContent
                        case .battle: battleContent
                        case .bag, .store, .exchange: itemCanvasContent(for: destination)
                        case .badges: badgeCaseContent.onDisappear { badgeSelection = nil; badgeFocus = .badges }
                        case .storage: Text(popoverPrompt).padding(12)
                        case .trainerCard, .trade, .lounge: Text(popoverPrompt).padding(12)
                        case .pet: petPage
                        case .account:
                            if showsBattleInvitations {
                                BattleInvitationPanel(owner: store.online?.invitationOwnerID, invitations: (store.online?.battleInvitations ?? []),
                                    busy: (store.online?.invitationBusy == true), message: store.online?.invitationMessage,
                                    onSend: { id in Task { await store.online?.sendBattleInvitation(to: id) } },
                                    onRespond: { id, status in Task { await store.online?.respondBattleInvitation(id, status: status) } },
                                    onRefresh: { Task { await store.online?.refreshBattleInvitations(force: true) } },
                                    onBack: { showsBattleInvitations = false })
                                if store.online?.pvpBattle != nil {
                                    Button(L10n.t("통신대전으로")) { destination = .battle; showsBattleInvitations = false }
                                }
                            } else { accountContent }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            // The settings below the panel's edge come into view with the arrow-key cursor.
            .onChange(of: settingsCursor) { if let row = focusedSettingsRow { list.scrollTo(row.line) } }
            }
            }
            if selectedRecoveryItem == nil && !usesItemCanvas && !usesSummaryCanvas && !usesBattleSurface && !usesStarterCanvas && !usesTrainerCanvas && !usesStorageCanvas && !usesLoungeCanvas {
            HGSSPromptBar(text: popoverPrompt, backSelected: (usesPartyCanvas && partyBackSelected) ||
                (!showsMainMenu && destination == .badges && badgeFocus == .back) ||
                (!showsMainMenu && destination == .pet && petPageCursor == petPageBackIndex),
                buttonHeight: showsMainMenu ? HGSS.Metrics.menuButtonHeight : HGSS.Metrics.buttonHeight,
                onBack: showsMainMenu ? nil : {
                    if selectedRecoveryItem != nil { selectedRecoveryItem = nil }
                    else if showsPartySummary { showsPartySummary = false }
                    else if isPartyFlowOpen { closePartyFlow() }
                    else if destination == .badges { openMainMenu() }
                    else if destination == .pet, showsGitHubPet { closeGitHubPet() }
                    else { showsMainMenu = true }
            })
            .padding(4)
            }
            }
        }
        .padding(evolutionPlayback != nil || selectedRecoveryItem != nil || usesItemCanvas || usesPartyCanvas || usesSummaryCanvas || usesBattleSurface || usesStarterCanvas || usesTrainerCanvas || usesStorageCanvas || usesLoungeCanvas ? 0 : 4)
        .background(HGSS.aqua, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.slate, lineWidth: 2) }
        .font(HGSS.font(16))
        .buttonStyle(HGSSButtonStyle())
        .environment(\.colorScheme, .light)
        .gameKeyboard(handle: handleGameKey)
        .onExitCommand { _ = handleGameKey(.cancel) }
        .overlay(alignment: .topLeading) { hatchOverlay }
        .onChange(of: dueHatch, initial: true) { _, due in if due { startHatch() } }
        .onChange(of: destination) { _, next in
            menuCursor = PopoverDestination.menuOrder.firstIndex(of: next) ?? 0
            selectedRecoveryItem = nil
            if next != .bag { heldItemRecipientID = nil }
            showsPartySummary = false
            battleCursor = 0
            if next == .party, selectedPartyID == nil { selectedPartyID = store.game.activeID }
        }
        .panelModal(isPresented: presentsStatusModal) { statusModalContent }
        .onChange(of: presentsStatusModal) { _, presented in
            if presented { closePartyFlow() }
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

    var presentsStatusModal: Bool {
        gameConfirmation != nil || showsRestoreConfirmation || routeMessage != nil ||
            !learnedMoveNotice.isEmpty || learningPanelPokemon != nil
    }

    /// Asks before a gym/trainer battle starts; a forfeit asks twice, the second time showing the defeat penalty
    /// (spec 2026-11-28-gym-challenge-confirmation). Each question starts on its cancel button.
    private func gameConfirmationPanel(_ confirmation: GameConfirmation) -> some View {
        let close = { gameConfirmation = nil }
        switch confirmation {
        case let .challenge(title, start):
            return HGSSConfirmationPanel(title: title, cancelTitle: L10n.t("그만둔다"), confirmTitle: L10n.t("도전한다"),
                cursor: $confirmationCursor, onCancel: close) { close(); start() }
        case .forfeit:
            return HGSSConfirmationPanel(title: L10n.t("관장전을 포기하시겠습니까?"), details: [L10n.t("배지는 지급되지 않습니다.")],
                cancelTitle: L10n.t("계속 싸운다"), confirmTitle: L10n.t("포기한다"), cursor: $confirmationCursor, onCancel: close) {
                    confirmationCursor = 0
                    // Server gyms keep their own forfeit rule and skip the local penalty notice.
                    if store.game.localForfeitMoneyLoss == nil {
                        close(); store.forfeitGym(); battleMenu = "main"; destination = .badges
                    } else { gameConfirmation = .forfeitPenalty }
                }
        case .forfeitPenalty:
            let loss = store.game.localForfeitMoneyLoss ?? 0
            return HGSSConfirmationPanel(title: L10n.t("포기하면 패배로 처리돼요."),
                details: [loss > 0 ? L10n.t("소지금 일부를 잃어요.") : L10n.t("잃는 소지금은 없어요."),
                          L10n.t("포켓몬은 회복되지 않아요.")]
                    + (JohtoBoss.league.contains { $0.rawValue == store.game.battle?.gym?.gymId } ? [L10n.t("사천왕 도전은 처음부터 다시 시작해요.")] : []),
                cancelTitle: L10n.t("계속 싸운다"), confirmTitle: L10n.t("패배를 받아들인다"), cursor: $confirmationCursor, onCancel: close) {
                    // The defeat pages play on the battle screen, then the panel returns to the menu as after a blackout.
                    close(); battleMenu = "main"; store.forfeitGym()
                }
        case .resetData:
            return HGSSConfirmationPanel(title: L10n.t("데이터를 초기화할까요?"),
                details: [L10n.t("포켓몬·아이템·배지와 앱 설정을 모두 지우고 앱을 다시 시작해요.")],
                cancelTitle: L10n.t("그만둔다"), confirmTitle: L10n.t("초기화한다"), cursor: $confirmationCursor, onCancel: close) {
                    confirmationCursor = 0; gameConfirmation = .resetDataFinal
                }
        case .resetDataFinal:
            return HGSSConfirmationPanel(title: L10n.t("정말 처음부터 다시 시작할까요?"), details: [L10n.t("게임 안에서는 되돌릴 수 없어요.")],
                cancelTitle: L10n.t("그만둔다"), confirmTitle: L10n.t("초기화한다"), cursor: $confirmationCursor, onCancel: close) {
                    close(); store.resetLocalAdventure()
                }
        }
    }

    private func advanceLearnedMoveNotice(_ displayed: String) {
        guard learnedMoveNotice.first == displayed else { return }
        learnedMoveNotice.removeFirst()
    }

    @ViewBuilder private var statusModalContent: some View {
        if let confirmation = gameConfirmation {
            // The battle canvas is two screens tall: keep the message box at the bottom of the lower screen.
            gameConfirmationPanel(confirmation).frame(maxHeight: .infinity, alignment: .bottom)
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
                    handleConfirmationKey(key)
                }
        } else if let message = routeMessage {
            VStack(spacing: 12) {
                HGSSDialogueText(text: message, lines: nil).fixedSize(horizontal: false, vertical: true)
                Button(L10n.t("확인")) { routeMessage = nil }
            }
                .padding(20).frame(width: 440).background(HGSS.paper)
                .gameKeyboard(priority: 80) { key in
                    if key == .confirm || key == .cancel || key == .back { routeMessage = nil }
                    return true
                }
        } else if let message = learnedMoveNotice.first {
            Button { advanceLearnedMoveNotice(message) } label: {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    HGSSDialogueWindow(text: message, showsContinue: true).frame(width: 512, height: 96)
                }.frame(width: 512, height: 384).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .gameKeyboard(priority: 80) { key in
                if key == .confirm || key == .cancel || key == .back { advanceLearnedMoveNotice(message) }
                return true
            }
        } else if let pet = learningPanelPokemon, let move = pet.learning?.pending.first {
            MoveLearningPanel(pokemon: pet, move: move,
                onLearn: { id, slot in store.chooseLearnedMove(pokemonID: pet.id, moveID: id, replacing: slot) },
                onLater: {
                    deferredLearningID = move.moveId
                    postEvolutionLearnerID = nil
                }, feedback: store.online == nil ? nil : store.battleFeedback, busy: store.gameCommandInFlight)
            .id("\(pet.id)-\(move.moveId ?? 0)")
            .onAppear { recordLearningShown(pokemonID: pet.id, move: move, surface: .party) }
        }
    }

    func recordLearningShown(pokemonID: UUID, move: GameMove, surface: AnalyticsSurface) {
        guard let moveID = move.moveId else { return }
        store.recordDisplay(.moveLearning(pokemonID: pokemonID, moveID: moveID, surface: surface))
    }

    func toggleStatusByUser() {
        if !showsStatus {
            statusOpenedByUser = true
            showsMainMenu = true
            showsPartySummary = false
            selectedRecoveryItem = nil
            partyBackSelected = false
            bagRecoveryOnly = false
            if store.game.pokemon.isEmpty { openStarterSelection() }
            else if let pendingCommunication {
                if pendingCommunication == .trade, store.linkBattleCenter?.blocksNewRequest == false { store.linkBattleCenter?.close() }
                if pendingCommunication == .battle, store.tradeCenter?.blocksNewRequest == false { store.tradeCenter?.close() }
                destination = .trade
                communicationMode = pendingCommunication
                showsMainMenu = false
            }
            else if store.tradeCenter?.isOpen == true {
                // The nearby trade went on while the panel was hidden: come back to it, not to the menu.
                destination = .trade
                communicationMode = .trade
                showsMainMenu = false
            }
            else if store.linkBattleCenter?.isOpen == true {
                destination = linkBattleDestination
                communicationMode = .battle
                showsMainMenu = false
            }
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
    func openStarterSelection() {
        showsMainMenu = false
        destination = .party
        if store.online == nil { startsNewAdventure = true }
    }

    func showLearnedMoveNotice(previous: [GameMove]?, current: [GameMove]?, pokemonName: String? = nil) {
        // The relearner and TM panels show their own result for any party member.
        guard store.localBattleSteps.isEmpty, !usesRelearnerCanvas,
              selectedRecoveryItem?.category != .technicalMachines else { return }
        guard let previous, let current,
              let name = pokemonName ?? store.game.active.map({ PokemonDisplayName.name(of: $0) }) else { return }
        let pages = MoveLearningReceipt.messages(pokemon: name, previous: previous, current: current)
        guard !pages.isEmpty else { return }
        learnedMoveNotice.append(contentsOf: pages)
        showsStatus = true
    }
}
