package com.pokeailday.distribution.infrastructure.persistence

import org.springframework.data.jpa.repository.JpaRepository
import java.util.UUID

interface AppUpdatePolicyJpaRepository : JpaRepository<AppUpdatePolicyEntity, UUID>
