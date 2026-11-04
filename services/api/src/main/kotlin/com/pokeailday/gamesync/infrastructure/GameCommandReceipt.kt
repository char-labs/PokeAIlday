package com.pokeailday.gamesync.infrastructure

import jakarta.persistence.*
import org.hibernate.annotations.JdbcTypeCode
import org.hibernate.type.SqlTypes
import org.springframework.data.jpa.repository.JpaRepository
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
interface GameCommandReceiptRepository : JpaRepository<GameCommandReceipt, UUID>

@org.springframework.stereotype.Repository
class GameCommandReceiptStore(private val dsl: org.jooq.DSLContext, private val writes: GameCommandReceiptRepository) {
    fun find(owner: UUID, command: UUID): Pair<String, String>? {
        val row = dsl.fetchOne("SELECT request, response::text FROM game_command_receipts WHERE owner_id = ? AND command_id = ?", owner, command) ?: return null
        return row.get(0, String::class.java)!! to row.get(1, String::class.java)!!
    }
    fun save(receipt: GameCommandReceipt) { writes.saveAndFlush(receipt) }
}
