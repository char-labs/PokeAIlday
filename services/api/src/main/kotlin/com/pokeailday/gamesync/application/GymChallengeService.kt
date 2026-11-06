package com.pokeailday.gamesync.application

import com.pokeailday.battle.api.OpponentMovePolicy
import com.pokeailday.catalog.api.BattleCatalog
import com.pokeailday.catalog.api.PublishedBattleCatalog
import com.pokeailday.catalog.api.WildCatalog
import com.pokeailday.gamesync.api.response.BattleVisualEvent
import com.pokeailday.gamesync.domain.GymPokemonDefinition
import com.pokeailday.gamesync.domain.GymProgressPolicy
import com.pokeailday.gamesync.domain.KantoGymCatalog
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBadge
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveGymChallenge
import com.pokeailday.gamesync.domain.snapshot.SaveGymProgress
import com.pokeailday.gamesync.domain.snapshot.SaveIndividualStats
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SaveProfile
import com.pokeailday.gamesync.domain.snapshot.SaveProgression
import org.springframework.http.HttpStatus
import org.springframework.stereotype.Service
import org.springframework.web.server.ResponseStatusException
import java.time.Instant
import java.util.UUID
import java.util.random.RandomGenerator

/** Mutations run inside the caller's locked save/receipt transaction. No independent writes or rewards. */
@Service
class GymChallengeService(
    private val battleCatalog: BattleCatalog,
    private val wildCatalog: WildCatalog,
    private val learning: MoveLearningService,
    private val turns: BattleTurnService,
) {
    fun start(
        state: GameSaveState,
        gymId: String?,
        rng: RandomGenerator,
    ) {
        if (state.battle != null || state.pendingEncounter != null || state.pendingCapturedPokemon != null) {
            fail("Finish the current encounter before challenging a gym")
        }
        if (state.pokemon.size !in 1..6) fail("Choose a party of one to six Pokémon")
        val active = state.activePokemon() ?: fail("Choose an active Pokémon")
        if (active.hp <= 0) fail("Recover or choose a living Pokémon first")
        val next = KantoGymCatalog.gyms.getOrNull(GymProgressPolicy.tier(state)) ?: fail("All eight gyms are cleared")
        if (gymId != null && next.id != gymId) fail("Only the next gym can be challenged")
        val rules = battleCatalog.active()
        val team = next.team.map { opponent(it, rules, rng) }
        state.battle =
            SaveBattle(
                wild = team.first(),
                log = "${next.city} 체육관의 ${next.leader}에게 도전했다!",
                rulesVersion = rules.version,
                opponentPolicy = OpponentMovePolicy.EXPECTED_DAMAGE,
                gym =
                    SaveGymChallenge(
                        gymId = next.id,
                        remainingOpponents = team.drop(1).toMutableList(),
                        opponentCount = team.size,
                    ),
            )
        state.encounterXP = 0
        state.encounterProgressRemainder = 0
        state.encounterEpochId = null
        state.message = state.battle!!.log
    }

    fun strike(
        state: GameSaveState,
        slot: Int,
        rng: RandomGenerator,
    ): List<BattleVisualEvent> {
        val challenge = challenge(state)
        if (challenge.awaitingSwitch) fail("Choose a living Pokémon to continue the gym battle")
        return afterTurn(state, turns.turn(state, slot, rng, resolveBattle = false))
    }

    fun switchPokemon(
        state: GameSaveState,
        pokemonId: String,
        rng: RandomGenerator,
    ): List<BattleVisualEvent> {
        val challenge = challenge(state)
        val battle = state.battle!!
        val selected = state.pokemon.firstOrNull { it.id.equals(pokemonId, true) } ?: fail("Pokémon not owned")
        if (selected.id.equals(state.activeID, true)) fail("That Pokémon is already active")
        if (selected.hp <= 0) fail("Choose a living Pokémon")
        val outgoing = state.activePokemon() ?: fail("Choose an active Pokémon")
        val statusConditions =
            battle.playerConditions
                .orEmpty()
                .filterKeys { it == "sleep" || it == "toxic" }
                .toMutableMap()
        if ("toxic" in statusConditions) statusConditions["toxic"] = 1
        challenge.playerStatusConditions[outgoing.id] = statusConditions
        val forced = challenge.awaitingSwitch
        state.activeID = selected.id
        state.activityRemainder = selected.progression.remainingTokens ?: 0
        battle.playerStages = mutableMapOf()
        battle.playerConditions = challenge.playerStatusConditions[selected.id].orEmpty().toMutableMap()
        challenge.awaitingSwitch = false
        battle.log = "${selected.progression.profile.speciesName}, 나와라!"
        state.message = battle.log
        return if (forced) emptyList() else afterTurn(state, turns.turn(state, null, rng, resolveBattle = false))
    }

    fun afterTurn(
        state: GameSaveState,
        events: List<BattleVisualEvent>,
    ): List<BattleVisualEvent> {
        val challenge = challenge(state)
        val battle = state.battle!!
        val gym = KantoGymCatalog.get(challenge.gymId)
        if (state.pokemon.none { it.hp > 0 }) {
            finish(state, "${gym.leader}과의 체육관 대결에서 패배했다. 회복 후 다시 도전할 수 있다.")
            return events
        }
        if (battle.wild.hp <= 0) {
            if (challenge.remainingOpponents.isEmpty()) {
                val tier = GymProgressPolicy.tier(state)
                if (KantoGymCatalog.gyms.getOrNull(tier)?.id != gym.id) fail("Gym victory does not match the next badge")
                val progress = state.gymProgress ?: SaveGymProgress().also { state.gymProgress = it }
                progress.clearedBadges.add(gym.id)
                if (state.earnedGymBadges.none { it.badge == gym.id }) state.earnedGymBadges.add(SaveBadge(gym.id, now()))
                finish(state, "${gym.leader}에게 승리했다! ${tier + 1}번째 배지를 획득했다.")
                return events
            }
            battle.wild = challenge.remainingOpponents.removeAt(0)
            battle.opponentStages = mutableMapOf()
            battle.opponentConditions = mutableMapOf()
            battle.log = "${gym.leader}은 ${battle.wild.progression.profile.speciesName}을 내보냈다!"
            state.message = battle.log
        }
        if (state.activePokemon()?.hp == 0) {
            challenge.awaitingSwitch = true
            battle.log = "대표 포켓몬이 쓰러졌다. 다음 포켓몬을 선택해 주세요."
            state.message = battle.log
        }
        return events
    }

    fun forfeit(state: GameSaveState) {
        val gym = KantoGymCatalog.get(challenge(state).gymId)
        finish(state, "${gym.leader}과의 체육관 대결을 포기했다. 회복 후 다시 도전할 수 있다.")
    }

    private fun challenge(state: GameSaveState): SaveGymChallenge {
        val result = state.battle?.gym ?: fail("No gym battle")
        if (result.rulesVersion != KantoGymCatalog.VERSION) fail("Unsupported gym battle version")
        if (KantoGymCatalog.gyms.getOrNull(GymProgressPolicy.tier(state))?.id != result.gymId) fail("Invalid gym progression")
        return result
    }

    private fun opponent(
        definition: GymPokemonDefinition,
        battle: PublishedBattleCatalog,
        rng: RandomGenerator,
    ): SavePokemon {
        val wild = wildCatalog.active()
        val species = wild.rules.species.first { it.dexNumber == definition.dexNumber }
        val nature = wild.rules.natures.first { it.increasedStat == it.decreasedStat }
        val ivs = MutableList(6) { 15 }
        val stats = PokemonStats.calculate(species.baseStats, ivs, definition.level, nature)
        val member =
            SavePokemon(
                id = UUID.randomUUID().toString().uppercase(),
                hp = stats[0],
                progression = SaveProgression(profile = SaveProfile(species.name, definition.level)),
                serverStats =
                    SaveIndividualStats(
                        wild.version,
                        species.dexNumber,
                        ivs,
                        nature.name,
                        stats.toMutableList(),
                        species.captureRate,
                    ),
            )
        learning.adopt(member, battle, rng)
        val eligible =
            battle.rules
                .species(species.dexNumber)
                .learnset
                .filter { it.level <= definition.level }
                .map { battle.rules.move(it.moveId) }
                .filter { it.supported && it.handler != "escape" }
                .distinctBy { it.id }
        var selected = eligible.takeLast(4)
        if (selected.none { it.damageClass != "status" }) {
            eligible.lastOrNull { it.damageClass != "status" }?.let { selected = selected.takeLast(3) + it }
        }
        check(selected.isNotEmpty() && selected.any { it.damageClass != "status" }) { "Gym opponent requires a legal supported attack" }
        member.moves = selected.map { learning.learnedMove(it) }.toMutableList()
        return member
    }

    private fun finish(
        state: GameSaveState,
        message: String,
    ) {
        state.battle = null
        state.lastResolvedAt = now()
        state.encounterXP = 0
        state.encounterProgressRemainder = 0
        state.message = message
    }

    private fun now(): Double = (Instant.now().epochSecond - 978307200L).toDouble()

    private fun fail(reason: String): Nothing = throw ResponseStatusException(HttpStatus.UNPROCESSABLE_CONTENT, reason)
}
