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
@Table(name = "battle_command_receipts")
class BattleCommandReceiptEntity(
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    var id: Long? = null,
    @Column(name = "battle_id", nullable = false)
    var battleId: UUID = UUID.randomUUID(),
    @Column(name = "command_id", nullable = false)
    var commandId: UUID = UUID.randomUUID(),
    @Column(name = "command_type", nullable = false)
    var commandType: String = "",
    @Column(name = "resulting_state_version", nullable = false)
    var resultingStateVersion: Long = 0,
    @JdbcTypeCode(SqlTypes.JSON)
    @Column(nullable = false)
    var result: String = "{}",
)
