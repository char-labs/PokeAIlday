package com.pokeailday.matchmaking.infrastructure
import com.pokeailday.identity.AccountDeleting
import com.pokeailday.matchmaking.domain.BattleInvitationRepository
import org.springframework.context.event.EventListener
import org.springframework.stereotype.Component

@Component
class InvitationAccountDeletion(
    private val repository: BattleInvitationRepository,
) {
    @EventListener
    fun delete(event: AccountDeleting) {
        repository.deleteAccount(event.userId)
    }
}
