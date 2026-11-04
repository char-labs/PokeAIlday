package com.pokeailday.gamesync.domain.snapshot

import com.fasterxml.jackson.annotation.JsonAnyGetter
import com.fasterxml.jackson.annotation.JsonAnySetter
import com.fasterxml.jackson.annotation.JsonInclude

/** Opaque forward-compatible fields are preserved, never consulted by gameplay rules. */
abstract class SnapshotValue {
    private val unknown = linkedMapOf<String, Any?>()

    @JsonAnyGetter
    @JsonInclude(value = JsonInclude.Include.ALWAYS, content = JsonInclude.Include.ALWAYS)
    fun extraProperties(): Map<String, Any?> = unknown

    @JsonAnySetter
    fun preserveProperty(
        name: String,
        value: Any?,
    ) {
        unknown[name] = value
    }

    protected abstract fun fields(): List<Any?>

    final override fun equals(other: Any?): Boolean =
        other != null && javaClass == other.javaClass && other is SnapshotValue && fields() == other.fields() && unknown == other.unknown

    final override fun hashCode(): Int = 31 * fields().hashCode() + unknown.hashCode()
}
