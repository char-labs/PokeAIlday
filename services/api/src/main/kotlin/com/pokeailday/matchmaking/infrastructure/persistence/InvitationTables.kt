package com.pokeailday.matchmaking.infrastructure.persistence
import org.jooq.impl.DSL.field
import org.jooq.impl.DSL.name
import org.jooq.impl.DSL.table
import org.jooq.impl.SQLDataType

internal object InvitationTables {
    val invitations = table(name("battle_invitations"))
    val id = field(name("id"), SQLDataType.UUID)
    val sender = field(name("sender_id"), SQLDataType.UUID)
    val recipient = field(name("recipient_id"), SQLDataType.UUID)
    val status = field(name("status"), SQLDataType.VARCHAR)
    val created = field(name("created_at"), SQLDataType.INSTANT)
    val expires = field(name("expires_at"), SQLDataType.INSTANT)
    val deleted = field(name("deleted_at"), SQLDataType.INSTANT)
}
