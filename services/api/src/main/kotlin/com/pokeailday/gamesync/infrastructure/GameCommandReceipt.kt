package com.pokeailday.gamesync.infrastructure

import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.Id
import jakarta.persistence.Table
import jakarta.persistence.UniqueConstraint
import org.hibernate.annotations.JdbcTypeCode
import org.hibernate.type.SqlTypes
import java.util.UUID

@Entity
@Table(name = "game_command_receipts", uniqueConstraints = [UniqueConstraint(columnNames = ["owner_id", "command_id"])])
class GameCommandReceipt(
    @Id var id: UUID = UUID.randomUUID(),
    @Column(name = "owner_id", nullable = false) var ownerId: UUID = UUID.randomUUID(),
    @Column(name = "command_id", nullable = false) var commandId: UUID = UUID.randomUUID(),
    @Column(nullable = false) var request: String = "",
    @JdbcTypeCode(SqlTypes.JSON) @Column(nullable = false) var response: String = "{}",
)
