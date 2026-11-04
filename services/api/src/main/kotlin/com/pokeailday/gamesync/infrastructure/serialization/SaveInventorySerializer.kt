package com.pokeailday.gamesync.infrastructure.serialization

import com.pokeailday.gamesync.domain.snapshot.SaveInventory
import tools.jackson.core.JsonGenerator
import tools.jackson.databind.SerializationContext
import tools.jackson.databind.ser.std.StdSerializer

class SaveInventorySerializer : StdSerializer<SaveInventory>(SaveInventory::class.java) {
    override fun serialize(
        value: SaveInventory,
        generator: JsonGenerator,
        context: SerializationContext,
    ) {
        generator.writeStartObject()
        generator.writeName("stacks")
        generator.writeStartArray()
        value.stacks.forEach { (item, count) ->
            generator.writeString(item)
            generator.writeNumber(count)
        }
        generator.writeEndArray()
        value.extraProperties().forEach { (name, field) ->
            generator.writeName(name)
            context.writeValue(generator, field)
        }
        generator.writeEndObject()
    }
}
