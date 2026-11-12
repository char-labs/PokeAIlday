package com.pokeailday.identity
import java.util.UUID

/** Account row locks must be taken inside the caller's transaction in UUID order. */
interface AccountDirectory {
    fun profiles(ids: Set<UUID>): Map<UUID, AccountProfile>

    fun lockAccounts(ids: Set<UUID>)

    fun lockExistingAccount(userId: UUID): Boolean
}
