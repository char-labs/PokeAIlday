package com.pokeailday.gamesync.infrastructure.serialization

import com.pokeailday.gamesync.domain.snapshot.SaveInventory
import org.springframework.stereotype.Component
import tools.jackson.databind.module.SimpleModule

@Component
class GameSnapshotJsonModule : SimpleModule("game-snapshot") {
    init {
        addSerializer(SaveInventory::class.java, SaveInventorySerializer())
        addDeserializer(SaveInventory::class.java, SaveInventoryDeserializer())
    }
}
