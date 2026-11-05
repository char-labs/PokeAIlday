package com.pokeailday.identity.application

import com.pokeailday.identity.AccountDeleting
import com.pokeailday.identity.AccountDirectory
import com.pokeailday.identity.AuthenticatedDevice
import com.pokeailday.identity.application.port.IdentityRepository
import org.springframework.context.ApplicationEventPublisher
import org.springframework.stereotype.Service
import org.springframework.transaction.annotation.Transactional

@Service
class AccountDeletionService(
    private val repository: IdentityRepository,
    private val directory: AccountDirectory,
    private val events: ApplicationEventPublisher,
) {
    @Transactional
    fun delete(principal: AuthenticatedDevice) {
        directory.lockAccounts(setOf(principal.userId))
        events.publishEvent(AccountDeleting(principal.userId))
        repository.deleteAccount(principal.userId)
    }
}
