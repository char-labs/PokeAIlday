package com.pokeailday.gamesync.infrastructure

import org.springframework.data.jpa.repository.JpaRepository
import java.util.UUID

interface GameCommandReceiptRepository : JpaRepository<GameCommandReceipt, UUID>
