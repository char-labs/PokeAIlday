package com.pokeailday.gamesync.infrastructure.serialization

import com.pokeailday.gamesync.domain.snapshot.SaveInventory
import tools.jackson.core.JsonParser
import tools.jackson.databind.DeserializationContext
import tools.jackson.databind.deser.std.StdDeserializer

class SaveInventoryDeserializer : StdDeserializer<SaveInventory>(SaveInventory::class.java) {
    override fun deserialize(
        parser: JsonParser,
        context: DeserializationContext,
    ): SaveInventory {
        val node = context.readTree(parser)
        require(node.isObject) { "Inventory must be an object" }
        val result = SaveInventory()
        val stacks = node.path("stacks")

        fun add(
            key: String,
            value: Int,
        ) {
            require(key.isNotBlank() && value >= 0 && key !in result.stacks) { "Invalid or duplicate inventory entry" }
            result.stacks[key] = value
        }
        when {
            stacks.isMissingNode -> {
                Unit
            }

            stacks.isObject -> {
                stacks.properties().forEach {
                    require(it.value.isIntegralNumber && it.value.canConvertToInt()) { "Inventory quantity must be an integer" }
                    add(it.key, it.value.asInt())
                }
            }

            stacks.isArray -> {
                require(stacks.size() % 2 == 0) { "Inventory array must contain key/quantity pairs" }
                stacks.toList().chunked(2).forEach {
                    require(it[0].isString && it[1].isIntegralNumber && it[1].canConvertToInt()) { "Invalid inventory pair" }
                    add(it[0].asString(), it[1].asInt())
                }
            }

            else -> {
                error("Inventory stacks must be an object or alternating array")
            }
        }
        node.properties().filter { it.key != "stacks" }.forEach {
            result.preserveProperty(it.key, context.readTreeAsValue(it.value, Any::class.java))
        }
        return result
    }
}
