import Foundation
import PetDomain
import PetPresentation

extension OnlineGameSession {
    func endAccountSession(deletingAccount: Bool) async {
        guard !accountOperationInFlight, !store.gameCommandInFlight else { return }
        accountOperationInFlight = true
        defer { accountOperationInFlight = false }
        do {
            try activityOutbox?.suspendCollection()
            try await syncClient.endAccountSession(deletingAccount: deletingAccount)
            if deletingAccount {
                store.game = TrainerGame()
                sharedAuthoritativeGame = nil
                store.defaults.removeObject(forKey: TokenUsageStore.gameKey)
                store.defaults.removeObject(forKey: "tokenGrowthPolicyV2")
                hasEstablishedTokenBaseline = false
                battlePresentation = nil
            }
            deviceSessions = []
            store.accountMessage = deletingAccount ? L10n.t("회원탈퇴가 완료되었습니다.") : L10n.t("로그아웃했습니다. 펫은 이 Mac에 남아 있습니다.")
            refreshSyncPresentation()
        } catch {
            store.accountMessage = L10n.t("처리하지 못했습니다. 서버 연결을 확인하고 다시 시도해 주세요.")
            refreshSyncPresentation()
        }
    }

    func resolveSyncConflict(useServer: Bool) {
        guard !accountOperationInFlight, !store.gameCommandInFlight, !store.appUpdateBlocked,
              useServer || !store.game.pokemon.isEmpty else { return }
        if let data = syncClient.resolveConflict(useServer: useServer),
           let remoteGame = try? JSONDecoder().decode(TrainerGame.self, from: data) {
            store.game = remoteGame
            sharedAuthoritativeGame = remoteGame.activitySyncVersion == 1 ? remoteGame : nil
            persistLocally()
            if let canonical = try? JSONEncoder().encode(remoteGame) {
                syncClient.markSynced(state: canonical)
            }
        }
        if !useServer { save() }
        refreshSyncPresentation()
        Task { await refreshSharedActivity() }
    }

    func signInAndSync() async {
        guard !accountOperationInFlight, !store.gameCommandInFlight, !store.appUpdateBlocked, !store.preparingAppUpdate else { return }
        accountOperationInFlight = true
        connectionPhase = .checking
        store.connectionIssue = nil
        defer { accountOperationInFlight = false; refreshSyncPresentation() }
        do {
            await refreshGamePolicy()
            let localData = try JSONEncoder().encode(store.game)
            if let serverData = try await syncClient.signIn(localState: localData) {
                if let serverGame = try? JSONDecoder().decode(TrainerGame.self, from: serverData) {
                    store.game = serverGame
                    sharedAuthoritativeGame = serverGame.activitySyncVersion == 1 ? serverGame : nil
                    persistLocally()
                }
            } else if !syncClient.hasPendingConflict, !store.game.pokemon.isEmpty {
                let local = try JSONEncoder().encode(store.game)
                await syncClient.sync(state: local)
            }
            refreshSyncPresentation()
            await refreshSharedActivity()
        } catch {
            syncClient.reportSignInFailure()
            refreshSyncPresentation()
            store.connectionIssue = store.syncStatus
        }
    }

    func restoreAdventure() async {
        guard !accountOperationInFlight, !store.gameCommandInFlight, !store.appUpdateBlocked, !store.preparingAppUpdate else { return }
        accountOperationInFlight = true
        connectionPhase = .checking
        store.connectionIssue = nil
        defer { accountOperationInFlight = false; refreshSyncPresentation() }
        do {
            if syncClient.isSignedIn { _ = try await syncClient.inspectExistingSave() }
            else { _ = try await syncClient.signIn(localState: JSONEncoder().encode(store.game)) }
        } catch {
            syncClient.reportSignInFailure()
            store.connectionIssue = syncClient.syncMessage
        }
    }

    func retryConnection() async {
        guard !connectionRetryInFlight, !accountOperationInFlight, !store.gameCommandInFlight, !store.appUpdateBlocked, !store.preparingAppUpdate else { return }
        connectionRetryInFlight = true
        defer { connectionRetryInFlight = false }
        store.connectionIssue = nil
        if !isSignedIn { await signInAndSync(); return }
        if syncClient.requiresSaveReview || store.game.pokemon.isEmpty { await restoreAdventure(); return }
        guard !hasSyncConflict else { return }
        connectionPhase = .checking
        await retryGameSaveSync()
        refreshSyncPresentation()
    }

    func refreshGamePolicy() async {
        if let catalog = try? await syncClient.fetchWildCatalog() {
            encounterPolicy = (catalog.rules.encounterXP, TimeInterval(catalog.rules.encounterCooldownSeconds ?? catalog.rules.cooldownSeconds))
            store.serverStoreOffers = (catalog.rules.balls + catalog.rules.items).compactMap { offer in
                guard let item = InventoryItem(rawValue: offer.id) else { return nil }
                return StoreOffer(item: item, price: offer.price, requiredBadgeTier: offer.requiredBadges, requiredPetLevel: offer.requiredLevel)
            }
        }
        guard let policy = try? await syncClient.fetchGamePolicy(),
              (1...TrainerGame.maximumPokemonCount).contains(policy.roster.maximumPokemonCount) else { return }
        store.rosterMaximumPokemonCount = policy.roster.maximumPokemonCount
    }

    func refreshDeviceSessions() async {
        do {
            deviceSessions = try await syncClient.fetchDeviceSessions().map {
                DeviceSessionSummary(id: $0.deviceId, deviceName: $0.deviceName, lastSeenAt: $0.lastSeenAt)
            }
        } catch {
            syncClient.reportDeviceSessionFailure()
        }
        refreshSyncPresentation()
    }

    func revokeDeviceSession(_ id: UUID) async {
        do {
            if id == syncClient.currentDeviceIdentifier { try activityOutbox?.suspendCollection() }
            try await syncClient.revokeDeviceSession(id)
            deviceSessions.removeAll { $0.id == id }
        } catch {
            syncClient.reportDeviceSessionFailure()
        }
        refreshSyncPresentation()
    }

    func retryGameSaveSync() async {
        guard !store.appUpdateBlocked, !store.preparingAppUpdate, !store.game.pokemon.isEmpty, !syncClient.requiresSaveReview else { return }
        if store.game.activitySyncVersion == 1 { await refreshSharedActivity(); return }
        guard !accountOperationInFlight, !store.gameCommandInFlight, !syncClient.hasPendingGameCommand, syncClient.isSignedIn, !syncClient.hasPendingConflict,
              let data = try? JSONEncoder().encode(store.game) else { return }
        await syncClient.sync(state: data)
        refreshSyncPresentation()
    }

    func refreshSyncPresentation() {
        isSignedIn = syncClient.isSignedIn
        store.gameNotifications.switchAccount(isSignedIn ? syncClient.accountIdentifier : nil)
        if !isSignedIn || invitationOwnerID != syncClient.accountIdentifier {
            battleInvitations = []; invitationOwnerID = nil; store.notificationRoute = nil; sendRequests = [:]
            pvpBattle = nil; pvpMessage = nil; dismissedPvpID = nil
        }
        hasSyncConflict = syncClient.hasPendingConflict
        connectionPhase = activityQueueFailure ? .pending : hasSyncConflict ? .conflict :
            (syncClient.requiresSaveReview ? .needsReview : (!isSignedIn ? .local : syncClient.connectionPhase))
        if AdventureOnboardingPolicy.guideID(storedID: store.guidePokemonID?.uuidString, ownedIDs: store.game.pokemon.map(\.id)) == nil {
            store.dismissFirstPokemonGuide()
        }
        store.syncStatus = activityQueueFailure ? L10n.t("활동 전송 큐를 저장하지 못했습니다. 저장 공간과 접근 권한을 확인해 주세요") : syncClient.syncMessage
    }

    func refreshSharedActivity() async {
        guard !store.appUpdateBlocked, !store.preparingAppUpdate, !store.game.pokemon.isEmpty, !syncClient.requiresSaveReview else { return }
        guard pvpBattle?.isActive != true else { return }
        guard activityOutbox != nil else { activityQueueFailure = true; refreshSyncPresentation(); return }
        guard !activitySyncInFlight, !accountOperationInFlight, !store.gameCommandInFlight,
              syncClient.isSignedIn, !syncClient.hasPendingConflict else { return }
        activitySyncInFlight = true
        defer { activitySyncInFlight = false; refreshSyncPresentation() }
        do {
            if !syncClient.activitySyncEnabled || store.game.activitySyncVersion != 1 {
                let state = try await syncClient.activateActivitySync(state: JSONEncoder().encode(store.game))
                try adoptSharedState(state)
                if let accountId = syncClient.accountIdentifier, !latestActivitySources.isEmpty {
                    _ = try activityOutbox?.observe(accountId: accountId, sources: latestActivitySources, epochId: store.game.encounterEpochId)
                }
            }
            guard let accountId = syncClient.accountIdentifier else { return }
            for batch in activityOutbox?.pendingBatches(accountId: accountId) ?? [] {
                guard !store.gameCommandInFlight, !accountOperationInFlight else { return }
                let state = try await syncClient.uploadActivities(batch)
                try adoptSharedState(state)
                try activityOutbox?.acknowledge(accountId: accountId, batchId: batch.batchId)
                updateActivityPreview(accountId: accountId)
            }
            if let state = try await syncClient.pollGameSave(), !store.gameCommandInFlight {
                try adoptSharedState(state)
            }
            if store.gameNotifications.permission == .allowed, store.game.pendingEncounter != nil, !store.game.encounterNotificationClaimed, !store.gameCommandInFlight {
                performGameCommand("claimEncounterNotification")
            }
        } catch {
            syncClient.reportActivitySyncFailure()
        }
    }

    func adoptSharedState(_ state: Data) throws {
        let previousEncounterID = store.game.pendingEncounter?.pokemon.id
        store.game = try JSONDecoder().decode(TrainerGame.self, from: state)
        if confirmedEncounterEpoch != store.game.encounterEpochId {
            confirmedEncounterEpoch = store.game.encounterEpochId
            epochBoundaryPending = true
        }
        sharedAuthoritativeGame = store.game.activitySyncVersion == 1 ? store.game : nil
        persistLocally()
        syncClient.markSynced(state: try JSONEncoder().encode(store.game))
        if battleControlledElsewhere { battlePresentation = nil }
        observeGrowthNotifications(store.game)
        if store.game.activitySyncVersion != 1, let id = store.game.pendingEncounter?.pokemon.id, previousEncounterID != id {
            showEncounterNotification(id: id)
        }
    }

    func updateActivityPreview(accountId: UUID) {
        guard let canonical = sharedAuthoritativeGame else { return }
        let pending = activityOutbox?.pendingBatches(accountId: accountId) ?? []
        let credits = pending.flatMap(\.activities).reduce(Int64(0)) { total, range in
            let (sum, overflow) = total.addingReportingOverflow(range.endCredit - range.startCredit)
            return overflow ? Int64.max : sum
        }
        store.game = canonical.activityPreview(credits: credits)
    }

    func refreshBattleInvitations(force: Bool = false) async {
        guard syncClient.isSignedIn, !accountOperationInFlight, !store.preparingAppUpdate, !invitationPollInFlight,
              force || Date() >= nextInvitationPoll, let owner = syncClient.accountIdentifier else { return }
        invitationPollInFlight = true
        defer { invitationPollInFlight = false }
        do {
            let inbox = try await syncClient.fetchBattleInvitations()
            guard owner == syncClient.accountIdentifier, inbox.userId == owner, syncClient.isSignedIn else { return }
            battleInvitations = inbox.invitations; invitationOwnerID = inbox.userId
            await refreshPvpBattle()
            nextInvitationPoll = Date().addingTimeInterval(5)
            await store.gameNotifications.invitations(inbox.invitations, accountId: owner)
            await store.refreshNotificationPermission()
        } catch {
            nextInvitationPoll = Date().addingTimeInterval(30)
            if force { invitationMessage = L10n.t("배틀 신청을 불러오지 못했습니다. 다시 시도해 주세요.") }
        }
    }

    func refreshPvpBattle() async {
        guard syncClient.isSignedIn, !accountOperationInFlight, !pvpPollInFlight, !pvpBusy,
              let owner = syncClient.accountIdentifier else { return }
        pvpPollInFlight = true; defer { pvpPollInFlight = false }
        do {
            let result = try await syncClient.fetchPvpBattle()
            guard syncClient.accountIdentifier == owner, syncClient.isSignedIn else { return }
            pvpBattle = result?.id == dismissedPvpID && result?.isActive == false ? nil : result
            invitationOwnerID = owner; pvpMessage = nil
            if result?.isActive == false { await refreshSharedActivity() }
        } catch {
            if syncClient.accountIdentifier == owner {
                pvpMessage = L10n.t("서버 연결을 확인하고 있습니다. 선택은 보존되며 다시 연결하면 복구합니다.")
            }
        }
    }

    func submitPvpAction(_ action: PvpAction) async {
        guard !store.appUpdateBlocked, !store.preparingAppUpdate, !accountOperationInFlight, !pvpBusy,
              let battle = pvpBattle, battle.isActive, let owner = syncClient.accountIdentifier else { return }
        pvpBusy = true
        do {
            let result = try await syncClient.submitPvpAction(action, battleID: battle.id)
            if owner == syncClient.accountIdentifier { pvpBattle = result; pvpMessage = nil }
        } catch {
            if owner == syncClient.accountIdentifier { pvpMessage = L10n.t("선택을 확인하지 못했습니다. 같은 요청으로 다시 확인합니다.") }
        }
        pvpBusy = false
        await refreshPvpBattle()
    }

    func dismissPvpBattle() {
        guard let battle = pvpBattle, !battle.isActive else { return }
        dismissedPvpID = battle.id; pvpBattle = nil
    }

    func sendBattleInvitation(to recipient: UUID) async {
        guard !store.appUpdateBlocked, !store.preparingAppUpdate, !invitationBusy, !accountOperationInFlight, syncClient.isSignedIn,
              let owner = syncClient.accountIdentifier else { return }
        invitationBusy = true; defer { invitationBusy = false }
        let requestID = sendRequests[recipient] ?? UUID(); sendRequests[recipient] = requestID
        do {
            _ = try await syncClient.sendBattleInvitation(to: recipient, requestID: requestID)
            guard syncClient.accountIdentifier == owner else { return }
            sendRequests.removeValue(forKey: recipient); invitationMessage = L10n.t("도전장을 보냈어요! 답장을 기다려 볼까요?")
            await refreshBattleInvitations(force: true)
        } catch {
            if syncClient.accountIdentifier == owner { invitationMessage = L10n.t("신청하지 못했습니다. 상대 ID, 중복 신청 또는 이용 제한을 확인해 주세요. 재시도 시 같은 요청을 사용합니다.") }
        }
    }

    func respondBattleInvitation(_ id: UUID, status: BattleInvitation.Status) async {
        guard !store.appUpdateBlocked, !store.preparingAppUpdate, !invitationBusy, !accountOperationInFlight, syncClient.isSignedIn,
              let owner = syncClient.accountIdentifier else { return }
        invitationBusy = true; defer { invitationBusy = false }
        do {
            _ = try await syncClient.respondBattleInvitation(id, status: status)
            guard syncClient.accountIdentifier == owner else { return }
            invitationMessage = status == .accepted ? L10n.t("대전이 시작되었습니다. 통신대전에서 기술을 선택해 주세요.") : L10n.t("도전장을 정리했어요.")
            await refreshBattleInvitations(force: true)
        } catch {
            if syncClient.accountIdentifier == owner { invitationMessage = L10n.t("이미 처리되었거나 만료된 신청입니다. 목록을 다시 확인해 주세요.") }
            await refreshBattleInvitations(force: true)
        }
    }
}
