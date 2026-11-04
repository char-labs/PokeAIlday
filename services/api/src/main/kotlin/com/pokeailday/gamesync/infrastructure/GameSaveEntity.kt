package com.pokeailday.gamesync.infrastructure

import com.pokeailday.platform.persistence.BaseEntity
import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.Id
import jakarta.persistence.Table
import jakarta.persistence.Version
import org.hibernate.annotations.JdbcTypeCode
import org.hibernate.type.SqlTypes
import java.util.UUID

@Entity
@Table(name = "game_saves")
class GameSaveEntity(
    @Id @Column(name = "user_id") var userId: UUID = UUID.randomUUID(),
    var version: Long = 1,
    @Column(name = "schema_version") var schemaVersion: Int = 1,
    @JdbcTypeCode(SqlTypes.JSON) var state: String = "{}",
) : BaseEntity() {
    @Version
    @Column(name = "row_version")
    var rowVersion: Long? = null
}
