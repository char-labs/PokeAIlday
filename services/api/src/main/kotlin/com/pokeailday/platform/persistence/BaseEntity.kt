package com.pokeailday.platform.persistence

import jakarta.persistence.Column
import jakarta.persistence.MappedSuperclass
import jakarta.persistence.PrePersist
import jakarta.persistence.PreUpdate
import jakarta.persistence.Transient
import org.hibernate.annotations.CreationTimestamp
import org.hibernate.annotations.SoftDelete
import org.hibernate.annotations.SoftDeleteType
import org.hibernate.annotations.SourceType
import java.time.Instant
import java.time.temporal.ChronoUnit

@MappedSuperclass
@SoftDelete(columnName = "deleted_at", strategy = SoftDeleteType.TIMESTAMP)
abstract class BaseEntity {
    @CreationTimestamp(source = SourceType.VM)
    @Column(name = "created_at", nullable = false, updatable = false)
    lateinit var createdAt: Instant
        protected set

    @Column(name = "updated_at", nullable = false)
    lateinit var updatedAt: Instant
        protected set

    @Transient
    private var preparedUpdateTimestamp = false

    fun prepareUpdateTimestamp(timestamp: Instant) {
        updatedAt = timestamp.truncatedTo(ChronoUnit.MICROS)
        preparedUpdateTimestamp = true
    }

    @PrePersist
    @PreUpdate
    protected fun updateAuditTimestamp() {
        if (!preparedUpdateTimestamp) {
            updatedAt = Instant.now().truncatedTo(ChronoUnit.MICROS)
        }
        preparedUpdateTimestamp = false
    }
}
