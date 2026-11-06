package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonInclude
import com.fasterxml.jackson.annotation.JsonSetter
import com.fasterxml.jackson.annotation.Nulls

@JsonInclude(JsonInclude.Include.NON_NULL)
class GameSaveState(
    var activeID: String? = null,
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var pokemon: MutableList<SavePokemon> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var money: Int = 0,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var inventory: SaveInventory = SaveInventory(),
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var earnedGymBadges: MutableList<SaveBadge> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var processedTokens: Long = 0,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var encounterXP: Int = 0,
    var encounterProgressRemainder: Int = 0,
    var encounterProgressVersion: String? = null,
    var pendingEncounter: SaveEncounter? = null,
    var battle: SaveBattle? = null,
    var pendingCapturedPokemon: SavePokemon? = null,
    var lastResolvedAt: Double? = null,
    var lastFreeRestAt: Double? = null,
    @set:JsonSetter(nulls = Nulls.FAIL)
    var message: String = "",
    @set:JsonSetter(nulls = Nulls.FAIL)
    var serverAuthority: Boolean = false,
    var activitySyncVersion: Int = 0,
    var encounterEpochId: String? = null,
    var activityRemainder: Long = 0,
    var battleControlDeviceId: String? = null,
    var battleControlGeneration: Long = 0,
    var encounterNotificationClaimed: Boolean = false,
    var gymProgress: SaveGymProgress? = null,
    @set:JsonSetter(nulls = Nulls.FAIL, contentNulls = Nulls.FAIL)
    var caughtSpecies: MutableList<Int> = mutableListOf(),
    @set:JsonSetter(nulls = Nulls.FAIL)
    var legendaryEncounterCount: Int = 0,
) : SnapshotValue() {
    override fun fields(): List<Any?> =
        listOf(
            activeID,
            pokemon,
            money,
            inventory,
            earnedGymBadges,
            processedTokens,
            encounterXP,
            encounterProgressRemainder,
            encounterProgressVersion,
            pendingEncounter,
            battle,
            pendingCapturedPokemon,
            lastResolvedAt,
            lastFreeRestAt,
            message,
            serverAuthority,
            activitySyncVersion,
            encounterEpochId,
            activityRemainder,
            battleControlDeviceId,
            battleControlGeneration,
            encounterNotificationClaimed,
            gymProgress,
            caughtSpecies,
            legendaryEncounterCount,
        )

    fun activePokemon(): SavePokemon? = pokemon.firstOrNull { it.id.equals(activeID, true) }
}
