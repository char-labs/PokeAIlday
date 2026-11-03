package com.pokeailday.battle.infrastructure.persistence.command

import org.springframework.data.jpa.repository.JpaRepository
import java.util.UUID

interface BattleJpaRepository : JpaRepository<BattleEntity, UUID>
