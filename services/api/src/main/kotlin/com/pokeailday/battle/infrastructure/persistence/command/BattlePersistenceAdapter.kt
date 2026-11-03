package com.pokeailday.battle.infrastructure.persistence.command

import com.pokeailday.battle.domain.Battle
import com.pokeailday.battle.domain.BattleRepository
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional
import tools.jackson.databind.ObjectMapper

@Repository
class BattlePersistenceAdapter(
    private val battles: BattleJpaRepository,
    private val cipher: BattleSeedCipher,
    private val objectMapper: ObjectMapper,
) : BattleRepository {
    @Transactional
    override fun save(battle: Battle): Battle {
        val id = battle.snapshot().id
        val existing = battles.findById(id).orElse(null)
        if (existing == null) {
            battles.save(BattleEntity.from(battle, cipher, objectMapper))
        } else {
            existing.apply(battle, cipher, objectMapper)
        }
        return battle
    }
}
