package com.pokeailday.distribution.domain

data class SystemVersion(
    private val components: List<Int>,
) : Comparable<SystemVersion> {
    override fun compareTo(other: SystemVersion): Int {
        components.zip(other.components).forEach { (a, b) -> if (a != b) return a.compareTo(b) }
        return 0
    }

    companion object {
        fun parse(value: String): SystemVersion {
            require(Regex("[0-9]{1,4}(\\.[0-9]{1,4}){0,2}").matches(value)) { "Invalid OS version" }
            val parts = value.split('.').map(String::toInt)
            return SystemVersion(parts + List(3 - parts.size) { 0 })
        }
    }
}
