import Foundation

extension TrainerGame {
    private enum CodingKeys: String, CodingKey {
        case localDesktopSeconds, localDesktopDay, localDesktopXP
        case serverAuthority
        case activitySyncVersion, encounterEpochId, activityRemainder, battleControlDeviceId, battleControlGeneration, encounterNotificationClaimed
        case pokemon, pendingCapturedPokemon, activeID, money, inventory, balls, potions, ethers, earnedGymBadges, lastFreeRestAt, centerHealTokens, battlePoints
        case gymProgress, caughtSpecies, wildCaughtUniqueSpecies, legendaryEncounterCount, localWildEncountersSinceTrainer, recentWildSpecies
        case roamingLegends, egg, unownForms
        case encounterProgressRemainder, encounterProgressVersion
        case processedTokens, encounterXP, pendingEncounter, battle, lastResolvedAt, message
        case analyticsProfile, analyticsMilestones, starterPokemonID, encounterDesktopUnits, dailyTokenGrowth, tokenGrowthWindows
        case storage
        case nicknameOfferID
        case hasAnnouncedEvolutionStones, hasReceivedExpShare, hasReceivedJohtoGymMachines
        case starterRegion, hasReceivedRedReward
        case metSpecialTrainers, defeatedSpecialTrainers, earnedJohtoBadges, rematchWins, leagueWins, redReturned, lastSilverBattleAt, bossTrainerItems
        case trainer, adventureStartedAt
        case unsettledTrade, recentTradeIDs, blockedTraders, blockedTrainerNames
        case linkBattleRecords, unconfirmedLinkBattles, recentLinkBattleIDs
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        localDesktopSeconds = try values.decodeIfPresent(Int.self, forKey: .localDesktopSeconds) ?? 0
        localDesktopDay = try values.decodeIfPresent(String.self, forKey: .localDesktopDay)
        localDesktopXP = try values.decodeIfPresent(Int.self, forKey: .localDesktopXP) ?? 0
        serverAuthority = try values.decodeIfPresent(Bool.self, forKey: .serverAuthority) ?? false
        activitySyncVersion = try values.decodeIfPresent(Int.self, forKey: .activitySyncVersion) ?? 0
        encounterEpochId = try values.decodeIfPresent(String.self, forKey: .encounterEpochId)
        activityRemainder = try values.decodeIfPresent(Int64.self, forKey: .activityRemainder) ?? 0
        battleControlDeviceId = try values.decodeIfPresent(String.self, forKey: .battleControlDeviceId)
        battleControlGeneration = try values.decodeIfPresent(Int64.self, forKey: .battleControlGeneration) ?? 0
        encounterNotificationClaimed = try values.decodeIfPresent(Bool.self, forKey: .encounterNotificationClaimed) ?? false
        pokemon = try values.decode([GamePokemon].self, forKey: .pokemon)
        pendingCapturedPokemon = try values.decodeIfPresent(GamePokemon.self, forKey: .pendingCapturedPokemon)
        storage = try values.decodeIfPresent(PokemonStorage.self, forKey: .storage) ?? PokemonStorage()
        nicknameOfferID = try values.decodeIfPresent(UUID.self, forKey: .nicknameOfferID)
        trainer = try values.decodeIfPresent(TrainerProfile.self, forKey: .trainer)
        adventureStartedAt = try values.decodeIfPresent(Date.self, forKey: .adventureStartedAt)
        unsettledTrade = try values.decodeIfPresent(TradeRecord.self, forKey: .unsettledTrade)
        recentTradeIDs = try values.decodeIfPresent([UUID].self, forKey: .recentTradeIDs) ?? []
        linkBattleRecords = try values.decodeIfPresent([UUID: LinkBattleRecord].self, forKey: .linkBattleRecords) ?? [:]
        unconfirmedLinkBattles = try values.decodeIfPresent([UnconfirmedLinkBattle].self, forKey: .unconfirmedLinkBattles) ?? []
        recentLinkBattleIDs = try values.decodeIfPresent([UUID].self, forKey: .recentLinkBattleIDs) ?? []
        blockedTraders = try values.decodeIfPresent([UUID].self, forKey: .blockedTraders) ?? []
        let names = try values.decodeIfPresent([UUID: String].self, forKey: .blockedTrainerNames) ?? [:]
        for id in blockedTraders {
            if let name = names[id] { blockedTrainerNames[id] = TrainerProfile.normalizedName(name) }
        }
        activeID = try values.decodeIfPresent(UUID.self, forKey: .activeID)
        let savedMoney = try values.decode(Int.self, forKey: .money)
        money = serverAuthority || activitySyncVersion != 0 ? savedMoney : min(savedMoney, Self.maximumMoney)
        let legacyBalls = try values.decodeIfPresent(Int.self, forKey: .balls) ?? 5
        let legacyPotions = try values.decodeIfPresent(Int.self, forKey: .potions) ?? 2
        let legacyEthers = try values.decodeIfPresent(Int.self, forKey: .ethers) ?? 1
        inventory = try values.decodeIfPresent(Inventory.self, forKey: .inventory) ?? Inventory(stacks: [
            .pokeBall: legacyBalls,
            .potion: legacyPotions,
            .ether: legacyEthers,
        ])
        hasAnnouncedEvolutionStones = try values.decodeIfPresent(Bool.self, forKey: .hasAnnouncedEvolutionStones) ?? false
        metSpecialTrainers = try values.decodeIfPresent([String].self, forKey: .metSpecialTrainers) ?? []
        defeatedSpecialTrainers = try values.decodeIfPresent([String].self, forKey: .defeatedSpecialTrainers) ?? []
        earnedGymBadges = try values.decodeIfPresent([EarnedGymBadge].self, forKey: .earnedGymBadges) ?? []
        earnedJohtoBadges = try values.decodeIfPresent([EarnedJohtoBadge].self, forKey: .earnedJohtoBadges) ?? []
        // Saves from before every Johto leader gave a TM (2026-12-20) lack the key: pay those TMs once.
        if try values.decodeIfPresent(Bool.self, forKey: .hasReceivedJohtoGymMachines) != true {
            for earned in earnedJohtoBadges where JohtoGym.machinesAddedLater.contains(earned.badge) {
                inventory.add(JohtoGym.technicalMachine(for: earned.badge))
            }
        }
        rematchWins = try values.decodeIfPresent([String: Date].self, forKey: .rematchWins) ?? [:]
        leagueWins = try values.decodeIfPresent(Int.self, forKey: .leagueWins)
        redReturned = try values.decodeIfPresent(Bool.self, forKey: .redReturned) ?? false
        lastSilverBattleAt = try values.decodeIfPresent(Date.self, forKey: .lastSilverBattleAt)
        bossTrainerItems = try values.decodeIfPresent([Bool].self, forKey: .bossTrainerItems)
        hasReceivedExpShare = try values.decodeIfPresent(Bool.self, forKey: .hasReceivedExpShare) ?? false
        // An unknown region (a later app's) reads as none rather than refusing the save.
        starterRegion = try values.decodeIfPresent(String.self, forKey: .starterRegion).flatMap(StarterRegion.init(rawValue:))
        hasReceivedRedReward = try values.decodeIfPresent(Bool.self, forKey: .hasReceivedRedReward) ?? false
        // Local saves that beat Lt. Surge before Exp. Share existed get theirs once, on the first load.
        if activitySyncVersion == 0, gymBadgeTier >= 3 { receiveExpShare() }
        gymProgress = try values.decodeIfPresent(GymProgress.self, forKey: .gymProgress)
        caughtSpecies = try values.decodeIfPresent([Int].self, forKey: .caughtSpecies) ?? []
        legendaryEncounterCount = try values.decodeIfPresent(Int.self, forKey: .legendaryEncounterCount) ?? 0
        localWildEncountersSinceTrainer = max(0, try values.decodeIfPresent(Int.self, forKey: .localWildEncountersSinceTrainer) ?? 0)
        recentWildSpecies = Array((try values.decodeIfPresent([Int].self, forKey: .recentWildSpecies) ?? [])
            .filter { KantoSpecies.species(dexNumber: $0) != nil }.suffix(Self.recentWildSpeciesLimit))
        roamingLegends = try values.decodeIfPresent([GamePokemon].self, forKey: .roamingLegends) ?? []
        egg = try values.decodeIfPresent(GameEgg.self, forKey: .egg)
        unownForms = try values.decodeIfPresent([String].self, forKey: .unownForms) ?? []
        lastFreeRestAt = try values.decodeIfPresent(Date.self, forKey: .lastFreeRestAt)
        centerHealTokens = try values.decodeIfPresent(Int.self, forKey: .centerHealTokens)
        battlePoints = min(max(0, try values.decodeIfPresent(Int.self, forKey: .battlePoints) ?? 0), Self.maximumBattlePoints)
        processedTokens = try values.decode(Int.self, forKey: .processedTokens)
        encounterXP = try values.decode(Int.self, forKey: .encounterXP)
        encounterProgressRemainder = try values.decodeIfPresent(Int.self, forKey: .encounterProgressRemainder) ?? 0
        encounterProgressVersion = try values.decodeIfPresent(String.self, forKey: .encounterProgressVersion)
        pendingEncounter = try values.decodeIfPresent(WildEncounter.self, forKey: .pendingEncounter)
        battle = try values.decodeIfPresent(BattleState.self, forKey: .battle)
        lastResolvedAt = try values.decodeIfPresent(Date.self, forKey: .lastResolvedAt)
        message = try values.decode(String.self, forKey: .message)
        analyticsProfile = try values.decodeIfPresent(AnalyticsProfile.self, forKey: .analyticsProfile)
        dailyTokenGrowth = try values.decodeIfPresent(DailyTokenGrowth.self, forKey: .dailyTokenGrowth)
        tokenGrowthWindows = try values.decodeIfPresent(TokenGrowthWindows.self, forKey: .tokenGrowthWindows)
        starterPokemonID = try values.decodeIfPresent(UUID.self, forKey: .starterPokemonID)
        analyticsMilestones = try values.decodeIfPresent([AnalyticsMilestone].self, forKey: .analyticsMilestones) ?? []
        encounterXP = pendingEncounter != nil || battle != nil || pendingCapturedPokemon != nil
            ? 0 : min(max(75, Self.localEncounterCredits), max(0, encounterXP))
        if let desktopUnits = try values.decodeIfPresent(Int.self, forKey: .encounterDesktopUnits),
           pendingEncounter == nil, battle == nil, pendingCapturedPokemon == nil,
           desktopUnits >= 0, desktopUnits <= localEncounterGaugeUnits {
            encounterDesktopUnits = desktopUnits
        }
        // Saves from before the first-slot lead: keep the chosen healthy representative by moving it to the front once.
        if battle == nil, !serverAuthority, let index = pokemon.firstIndex(where: { $0.id == activeID && $0.hp > 0 }),
           let first = pokemon.firstIndex(where: { $0.hp > 0 }), index != first {
            pokemon.swapAt(first, index)
        }
        if let history = try values.decodeIfPresent(Set<Int>.self, forKey: .wildCaughtUniqueSpecies) {
            wildCaughtUniqueSpecies = history
        } else if !serverAuthority {
            // Both traded and caught Pokémon carry a ball. Only unfinished capture prompts prove local origin.
            if let pendingCapturedPokemon { recordUniqueWildCapture(pendingCapturedPokemon) }
            if let nicknameOfferID, let caught = pokemon.first(where: { $0.id == nicknameOfferID })
                ?? storage.allPokemon.first(where: { $0.id == nicknameOfferID }) {
                recordUniqueWildCapture(caught)
            }
        }
        settleLead()
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(localDesktopSeconds, forKey: .localDesktopSeconds)
        try values.encodeIfPresent(localDesktopDay, forKey: .localDesktopDay)
        try values.encode(localDesktopXP, forKey: .localDesktopXP)
        try values.encode(serverAuthority, forKey: .serverAuthority)
        try values.encode(activitySyncVersion, forKey: .activitySyncVersion)
        try values.encodeIfPresent(encounterEpochId, forKey: .encounterEpochId)
        try values.encode(activityRemainder, forKey: .activityRemainder)
        try values.encodeIfPresent(battleControlDeviceId, forKey: .battleControlDeviceId)
        try values.encode(battleControlGeneration, forKey: .battleControlGeneration)
        try values.encode(encounterNotificationClaimed, forKey: .encounterNotificationClaimed)
        try values.encode(pokemon, forKey: .pokemon)
        try values.encodeIfPresent(pendingCapturedPokemon, forKey: .pendingCapturedPokemon)
        // Empty storage stays off the wire so server and older JSON shapes are unchanged.
        if storage != PokemonStorage() { try values.encode(storage, forKey: .storage) }
        try values.encodeIfPresent(nicknameOfferID, forKey: .nicknameOfferID)
        try values.encodeIfPresent(trainer, forKey: .trainer)
        try values.encodeIfPresent(adventureStartedAt, forKey: .adventureStartedAt)
        try values.encodeIfPresent(unsettledTrade, forKey: .unsettledTrade)
        if !recentTradeIDs.isEmpty { try values.encode(recentTradeIDs, forKey: .recentTradeIDs) }
        if !linkBattleRecords.isEmpty { try values.encode(linkBattleRecords, forKey: .linkBattleRecords) }
        if !unconfirmedLinkBattles.isEmpty { try values.encode(unconfirmedLinkBattles, forKey: .unconfirmedLinkBattles) }
        if !recentLinkBattleIDs.isEmpty { try values.encode(recentLinkBattleIDs, forKey: .recentLinkBattleIDs) }
        if !blockedTrainerNames.isEmpty { try values.encode(blockedTrainerNames, forKey: .blockedTrainerNames) }
        if !blockedTraders.isEmpty { try values.encode(blockedTraders, forKey: .blockedTraders) }
        try values.encodeIfPresent(activeID, forKey: .activeID)
        try values.encode(money, forKey: .money)
        try values.encode(inventory, forKey: .inventory)
        if hasAnnouncedEvolutionStones { try values.encode(true, forKey: .hasAnnouncedEvolutionStones) }
        if hasReceivedExpShare { try values.encode(true, forKey: .hasReceivedExpShare) }
        if !earnedJohtoBadges.isEmpty { try values.encode(true, forKey: .hasReceivedJohtoGymMachines) }
        try values.encodeIfPresent(starterRegion, forKey: .starterRegion)
        if hasReceivedRedReward { try values.encode(true, forKey: .hasReceivedRedReward) }
        if !metSpecialTrainers.isEmpty { try values.encode(metSpecialTrainers, forKey: .metSpecialTrainers) }
        if !defeatedSpecialTrainers.isEmpty { try values.encode(defeatedSpecialTrainers, forKey: .defeatedSpecialTrainers) }
        try values.encode(earnedGymBadges, forKey: .earnedGymBadges)
        if !earnedJohtoBadges.isEmpty { try values.encode(earnedJohtoBadges, forKey: .earnedJohtoBadges) }
        if !rematchWins.isEmpty { try values.encode(rematchWins, forKey: .rematchWins) }
        try values.encodeIfPresent(leagueWins, forKey: .leagueWins)
        if redReturned { try values.encode(true, forKey: .redReturned) }
        try values.encodeIfPresent(lastSilverBattleAt, forKey: .lastSilverBattleAt)
        try values.encodeIfPresent(bossTrainerItems, forKey: .bossTrainerItems)
        try values.encodeIfPresent(gymProgress, forKey: .gymProgress)
        try values.encode(caughtSpecies, forKey: .caughtSpecies)
        if !wildCaughtUniqueSpecies.isEmpty {
            try values.encode(wildCaughtUniqueSpecies.sorted(), forKey: .wildCaughtUniqueSpecies)
        }
        try values.encode(legendaryEncounterCount, forKey: .legendaryEncounterCount)
        if localWildEncountersSinceTrainer > 0 { try values.encode(localWildEncountersSinceTrainer, forKey: .localWildEncountersSinceTrainer) }
        if !recentWildSpecies.isEmpty { try values.encode(recentWildSpecies, forKey: .recentWildSpecies) }
        if !roamingLegends.isEmpty { try values.encode(roamingLegends, forKey: .roamingLegends) }
        try values.encodeIfPresent(egg, forKey: .egg)
        if !unownForms.isEmpty { try values.encode(unownForms, forKey: .unownForms) }
        try values.encodeIfPresent(lastFreeRestAt, forKey: .lastFreeRestAt)
        try values.encodeIfPresent(centerHealTokens, forKey: .centerHealTokens)
        if battlePoints > 0 { try values.encode(battlePoints, forKey: .battlePoints) }
        try values.encode(processedTokens, forKey: .processedTokens)
        try values.encode(encounterXP, forKey: .encounterXP)
        try values.encode(encounterProgressRemainder, forKey: .encounterProgressRemainder)
        try values.encodeIfPresent(encounterProgressVersion, forKey: .encounterProgressVersion)
        try values.encodeIfPresent(pendingEncounter, forKey: .pendingEncounter)
        try values.encodeIfPresent(battle, forKey: .battle)
        try values.encodeIfPresent(lastResolvedAt, forKey: .lastResolvedAt)
        try values.encode(message, forKey: .message)
        try values.encodeIfPresent(analyticsProfile, forKey: .analyticsProfile)
        try values.encodeIfPresent(dailyTokenGrowth, forKey: .dailyTokenGrowth)
        try values.encodeIfPresent(tokenGrowthWindows, forKey: .tokenGrowthWindows)
        try values.encodeIfPresent(starterPokemonID, forKey: .starterPokemonID)
        try values.encodeIfPresent(encounterDesktopUnits, forKey: .encounterDesktopUnits)
        if !analyticsMilestones.isEmpty { try values.encode(analyticsMilestones, forKey: .analyticsMilestones) }
    }
}
