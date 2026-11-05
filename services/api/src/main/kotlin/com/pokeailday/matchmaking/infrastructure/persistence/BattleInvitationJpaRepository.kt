package com.pokeailday.matchmaking.infrastructure.persistence
import org.springframework.data.jpa.repository.JpaRepository
import java.util.UUID

interface BattleInvitationJpaRepository : JpaRepository<BattleInvitationEntity, UUID>
