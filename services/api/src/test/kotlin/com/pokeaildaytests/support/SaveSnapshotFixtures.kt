package com.pokeaildaytests.support

import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SavePokemon
import com.pokeailday.gamesync.domain.snapshot.SnapshotValue
import com.pokeailday.gamesync.infrastructure.serialization.GameSnapshotJsonModule
import tools.jackson.databind.JsonNode
import tools.jackson.databind.json.JsonMapper
import tools.jackson.module.kotlin.KotlinModule

private val snapshotMapper =
    JsonMapper
        .builder()
        .addModule(KotlinModule.Builder().build())
        .addModule(GameSnapshotJsonModule())
        .build()

/** These conversions deliberately exercise the JSON wire contract; production rules are typed. */
fun SnapshotValue.toWireJson(): JsonNode = snapshotMapper.readTree(snapshotMapper.writeValueAsString(this))

fun snapshot(node: JsonNode): GameSaveState = snapshotMapper.readValue(node.toString(), GameSaveState::class.java)

fun pokemonSnapshot(node: JsonNode): SavePokemon = snapshotMapper.readValue(node.toString(), SavePokemon::class.java)

fun saveRequest(
    version: Long,
    schema: Int,
    node: JsonNode,
): SaveWriteRequest = SaveWriteRequest(version, schema, snapshot(node))
