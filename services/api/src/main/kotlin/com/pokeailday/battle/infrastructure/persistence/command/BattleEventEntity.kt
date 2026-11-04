package com.pokeailday.battle.infrastructure.persistence.command

import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.GeneratedValue
import jakarta.persistence.GenerationType
import jakarta.persistence.Id
import jakarta.persistence.Table
import org.hibernate.annotations.JdbcTypeCode
import org.hibernate.type.SqlTypes
import java.util.UUID

@Entity
@Table(name = "battle_events")
class BattleEventEntity(
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    var id: Long? = null,
    @Column(name = "battle_id", nullable = false)
    var battleId: UUID = UUID.randomUUID(),
    @Column(nullable = false)
    var sequence: Long = 0,
    @Column(name = "event_type", nullable = false)
    var eventType: String = "",
    @JdbcTypeCode(SqlTypes.JSON)
    @Column(nullable = false)
    var payload: String = "{}",
)
