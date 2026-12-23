package com.pokeailday.gamesync.infrastructure.serialization

import com.pokeailday.gamesync.api.request.CloudSaveRequest
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Component
import org.springframework.web.server.ResponseStatusException
import tools.jackson.databind.JsonNode
import tools.jackson.databind.ObjectMapper
import java.util.UUID

/** Schema 1 mirrors CloudSnapshot in macOS, not the legacy server-authoritative save. */
@Component
class CloudSaveValidator(
    private val mapper: ObjectMapper,
) {
    fun validate(request: CloudSaveRequest) {
        val state = mapper.valueToTree<JsonNode>(request.state)
        checkState(request.expectedVersion >= 0 && request.schemaVersion == 1 && state.isObject)
        checkState(state.properties().all { it.key in GAME_FIELDS })
        checkPrivacy(state, 0)
        if (mapper.writeValueAsBytes(state).size > 2 * 1024 * 1024) {
            throw ResponseStatusException(HttpStatus.CONTENT_TOO_LARGE)
        }
        checkState(state.path("money").within(0..999999))
        checkState(state.path("encounterXP").within(0..Int.MAX_VALUE))
        if (state.has("leagueWins")) checkState(state.path("leagueWins").within(0..Int.MAX_VALUE))
        if (state.has("rematchWins")) checkState(state.path("rematchWins").isObject)
        val party = state.path("pokemon")
        checkState(party.isArray && party.size() <= 6)
        val ids = mutableSetOf<UUID>()
        party.forEach { checkPet(it, ids) }
        if (state.has("activeID")) checkState(uuid(state.path("activeID")) in ids)
        if (state.has("storage")) {
            val boxes = state.path("storage").path("boxes")
            checkState(boxes.isArray && boxes.size() == 18)
            for (box in boxes) {
                val slots = box.path("slots")
                checkState(slots.isArray && slots.size() == 30)
                for (pet in slots) if (!pet.isNull) checkPet(pet, ids)
            }
        }
        if (state.has("pendingCapturedPokemon")) checkPet(state.path("pendingCapturedPokemon"), ids)
    }

    private fun checkPet(
        pet: JsonNode,
        ids: MutableSet<UUID>,
    ) {
        checkState(ids.add(uuid(pet.path("id"))))
        val profile = pet.path("progression").path("profile")
        checkState(profile.path("level").within(1..100))
        checkState(profile.path("speciesName").isString && profile.path("speciesName").asString().isNotBlank())
        checkState(pet.path("moves").isArray && pet.path("moves").size() <= 4 && pet.path("hp").within(0..Int.MAX_VALUE))
    }

    private fun uuid(node: JsonNode): UUID =
        try {
            UUID.fromString(node.asString(""))
        } catch (_: IllegalArgumentException) {
            throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid game identifier")
        }

    private fun JsonNode.within(range: IntRange): Boolean = isIntegralNumber && canConvertToInt() && asInt() in range

    private fun checkPrivacy(
        value: JsonNode,
        depth: Int,
    ) {
        checkState(depth < 64)
        when {
            value.isObject -> {
                value.properties().forEach { (key, child) ->
                    checkState(!key.startsWith("analytics") && key !in PRIVATE_FIELDS)
                    checkState(key != "remainingTokens" || !value.has("profile"))
                    checkPrivacy(child, depth + 1)
                }
            }

            value.isArray -> {
                value.forEach { checkPrivacy(it, depth + 1) }
            }

            value.isString -> {
                checkState('\u0000' !in value.asString())
            }
        }
    }

    private fun checkState(valid: Boolean) {
        if (!valid) throw ResponseStatusException(HttpStatus.BAD_REQUEST, "Unsupported cloud save")
    }

    private companion object {
        val PRIVATE_FIELDS =
            setOf(
                "processedTokens",
                "processedTokenCount",
                "dailyTokenGrowth",
                "tokenGrowthWindows",
                "encounterDesktopUnits",
                "prompt",
                "response",
                "rawLog",
                "messages",
                "accessToken",
                "refreshToken",
                "linkBattleRecords",
            )
        val GAME_FIELDS =
            setOf(
                "pokemon",
                "pendingCapturedPokemon",
                "storage",
                "nicknameOfferID",
                "trainer",
                "adventureStartedAt",
                "activeID",
                "money",
                "inventory",
                "hasAnnouncedEvolutionStones",
                "hasReceivedExpShare",
                "hasReceivedJohtoGymMachines",
                "starterRegion",
                "hasReceivedRedReward",
                "metSpecialTrainers",
                "defeatedSpecialTrainers",
                "earnedGymBadges",
                "earnedJohtoBadges",
                "rematchWins",
                "leagueWins",
                "redReturned",
                "lastSilverBattleAt",
                "bossTrainerItems",
                "gymProgress",
                "caughtSpecies",
                "wildCaughtUniqueSpecies",
                "legendaryEncounterCount",
                "localWildEncountersSinceTrainer",
                "recentWildSpecies",
                "roamingLegends",
                "egg",
                "unownForms",
                "lastFreeRestAt",
                "centerHealTokens",
                "battlePoints",
                "encounterXP",
                "encounterProgressRemainder",
                "encounterProgressVersion",
                "pendingEncounter",
                "battle",
                "lastResolvedAt",
                "starterPokemonID",
            )
    }
}
