package com.pokeailday.matchmaking.infrastructure.persistence
import com.pokeailday.matchmaking.domain.InvitationStatus
import com.pokeailday.platform.persistence.BaseEntity
import jakarta.persistence.Column
import jakarta.persistence.Entity
import jakarta.persistence.EnumType
import jakarta.persistence.Enumerated
import jakarta.persistence.Id
import jakarta.persistence.Table
import jakarta.persistence.Version
import java.time.Instant
import java.util.UUID

@Entity
@Table(name = "battle_invitations")
class BattleInvitationEntity(
    @Id var id: UUID = UUID.randomUUID(),
    @Column(name = "sender_id") var senderId: UUID = UUID.randomUUID(),
    @Column(name = "recipient_id") var recipientId: UUID = UUID.randomUUID(),
    @Enumerated(EnumType.STRING) @Column(name = "status") var status: InvitationStatus = InvitationStatus.PENDING,
    @Column(name = "expires_at") var expiresAt: Instant = Instant.EPOCH,
    @Version @Column(name = "row_version") var rowVersion: Long? = null,
) : BaseEntity()
