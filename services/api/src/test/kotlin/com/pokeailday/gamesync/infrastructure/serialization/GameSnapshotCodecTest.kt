package com.pokeailday.gamesync.infrastructure.serialization

import com.pokeailday.gamesync.api.request.GameCommandRequest
import com.pokeailday.gamesync.api.request.SaveWriteRequest
import com.pokeailday.gamesync.domain.snapshot.GameSaveState
import com.pokeailday.gamesync.domain.snapshot.SaveBattle
import com.pokeailday.gamesync.domain.snapshot.SaveWeather
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import tools.jackson.core.JacksonException
import tools.jackson.databind.json.JsonMapper
import tools.jackson.module.kotlin.KotlinModule
import java.util.UUID

class GameSnapshotCodecTest {
    private val mapper =
        JsonMapper
            .builder()
            .addModule(KotlinModule.Builder().build())
            .addModule(GameSnapshotJsonModule())
            .build()
    private val codec = GameSnapshotCodec(mapper)
    private val id = UUID.randomUUID().toString()

    @Test fun `opponent policy survives copies missing legacy stays missing and unknown values fail`() {
        val state = codec.decode(fixture())
        state.battle = SaveBattle(wild = codec.copy(state.pokemon.first()))
        assertEquals(null, codec.decode(codec.encode(state)).battle?.opponentPolicy)
        state.battle!!.opponentPolicy = "expected-damage-v1"
        val copy = codec.decode(codec.encode(state))
        assertEquals(state, copy)
        copy.battle!!.opponentPolicy = "legacy-random-v1"
        assertTrue(copy != state)
        state.battle!!.opponentPolicy = "future-unknown"
        assertThrows(IllegalArgumentException::class.java) { codec.validate(state) }
    }

    @Test fun `weather survives deep copies while old battles remain clear and malformed durations fail`() {
        val state = codec.decode(fixture())
        state.battle = SaveBattle(wild = codec.copy(state.pokemon.first()))
        assertEquals(null, codec.decode(codec.encode(state)).battle?.weather)
        state.battle!!.weather = SaveWeather("hail", 4)
        val copy = codec.decode(codec.encode(state))
        assertEquals(state, copy)
        copy.battle!!.weather!!.remainingTurns = 3
        assertEquals(4, state.battle!!.weather!!.remainingTurns)
        for (turns in listOf(-1, 0, 6)) {
            state.battle!!.weather = SaveWeather("hail", turns)
            assertThrows(IllegalArgumentException::class.java) { codec.decode(codec.encode(state)) }
        }
        state.battle!!.weather = SaveWeather("snow", 5)
        assertThrows(IllegalArgumentException::class.java) { codec.decode(codec.encode(state)) }
    }

    private fun fixture(
        stacks: String = "[\"potion\",2]",
        hp: String = "30",
    ): String =
        """
        {"activeID":"$id","pokemon":[{"id":"$id","hp":$hp,
        "progression":{"profile":{"speciesName":"Bulbasaur","level":10,"experience":1000},"futureProgression":{"v":2}},
        "moves":[{"name":"Tackle","power":35,"pp":35,"maxPP":35,"futureMove":true}],"futurePokemon":"keep"}],
        "money":3000,"inventory":{"stacks":$stacks,"futureInventory":[1,2]},"futureSave":{"nested":["keep",42]},"futureNull":null}
        """.trimIndent()

    @Test fun `typed copies preserve unknown fields at every modeled boundary`() {
        val original = codec.decode(fixture())
        val copy = codec.copy(original)
        assertEquals(original, copy)
        copy.pokemon[0].hp -= 5
        assertEquals(30, original.pokemon[0].hp)
        val json = mapper.readTree(codec.encode(copy))
        assertEquals(42, json.path("futureSave").path("nested")[1].asInt())
        assertEquals("keep", json.path("pokemon")[0].path("futurePokemon").asString())
        assertTrue(
            json
                .path("pokemon")[0]
                .path("moves")[0]
                .path("futureMove")
                .asBoolean(),
        )
        assertEquals(
            2,
            json
                .path("pokemon")[0]
                .path("progression")
                .path("futureProgression")
                .path("v")
                .asInt(),
        )
        assertEquals(2, json.path("inventory").path("futureInventory")[1].asInt())
        assertTrue(json.path("battle").isMissingNode)
        assertTrue(json.has("futureNull"))
        assertTrue(json.path("futureNull").isNull)
        assertFalse(json.has("fields"))
    }

    @Test fun `both legacy inventory shapes encode as the Swift alternating array`() {
        val array = codec.decode(fixture())
        val objectForm = codec.decode(fixture("{\"potion\":2}"))
        assertEquals(array, objectForm)
        assertEquals(2, objectForm.inventory.stacks["potion"])
        assertTrue(
            mapper
                .readTree(codec.encode(objectForm))
                .path("inventory")
                .path("stacks")
                .isArray,
        )
    }

    @Test fun `malformed stacks and Pokemon values are rejected`() {
        for (stacks in listOf("[\"potion\"]", "[\"potion\",\"2\"]", "[\"potion\",-1]", "[\"potion\",1,\"potion\",2]")) {
            assertThrows(Exception::class.java) { codec.decode(fixture(stacks)) }
        }
        assertThrows(Exception::class.java) { codec.decode(fixture(hp = "\"invalid\"")) }
        assertThrows(Exception::class.java) { codec.decode(fixture(hp = "null")) }
        assertThrows(IllegalArgumentException::class.java) { codec.decode(fixture(hp = "-1")) }
        assertThrows(Exception::class.java) { codec.decode("[]") }
    }

    @Test
    fun `null elements in typed collections are rejected at decoding`() {
        val malformed = fixture().replace("\"pokemon\":[{", "\"pokemon\":[null,{")
        assertThrows(JacksonException::class.java) { codec.decode(malformed) }
    }

    @Test fun `old receipts compare requests by meaning rather than JSON field order`() {
        val command = UUID.randomUUID()
        val request = GameCommandRequest(command, 1, "purchase", "pokeBall")
        val old = """{"action":"purchase","item":"pokeBall","expectedVersion":1,"commandId":"$command"}"""
        assertTrue(codec.matchesRequest(old, request))
        assertFalse(codec.matchesRequest(old, request.copy(item = "potion")))
    }

    @Test fun `request state is typed and round trips without changing schema version`() {
        val request = mapper.readValue("""{"expectedVersion":3,"schemaVersion":1,"state":${fixture()}}""", SaveWriteRequest::class.java)
        assertEquals(3, request.expectedVersion)
        assertEquals(1, request.schemaVersion)
        assertEquals(GameSaveState::class.java, request.state.javaClass)
        assertEquals(30, request.state.pokemon[0].hp)
        assertEquals(request, mapper.readValue(mapper.writeValueAsString(request), SaveWriteRequest::class.java))
    }
}
