package com.pokeailday.gamesync.domain

/** Red/Blue species and levels. Combat and legal level-up moves use the pinned HGSS engine. */
object KantoGymCatalog {
    const val VERSION = "kanto-gym-v1"

    val gyms: List<GymDefinition> =
        listOf(
            GymDefinition("boulder", "회색시티", "웅", listOf(GymPokemonDefinition(74, 12), GymPokemonDefinition(95, 14))),
            GymDefinition("cascade", "블루시티", "이슬", listOf(GymPokemonDefinition(120, 18), GymPokemonDefinition(121, 21))),
            GymDefinition(
                "thunder",
                "갈색시티",
                "마티스",
                listOf(GymPokemonDefinition(100, 21), GymPokemonDefinition(25, 18), GymPokemonDefinition(26, 24)),
            ),
            GymDefinition(
                "rainbow",
                "무지개시티",
                "민화",
                listOf(GymPokemonDefinition(71, 29), GymPokemonDefinition(114, 24), GymPokemonDefinition(45, 29)),
            ),
            GymDefinition(
                "soul",
                "연분홍시티",
                "독수",
                listOf(
                    GymPokemonDefinition(109, 37),
                    GymPokemonDefinition(89, 39),
                    GymPokemonDefinition(109, 37),
                    GymPokemonDefinition(110, 43),
                ),
            ),
            GymDefinition(
                "marsh",
                "노랑시티",
                "초련",
                listOf(
                    GymPokemonDefinition(64, 38),
                    GymPokemonDefinition(122, 37),
                    GymPokemonDefinition(49, 38),
                    GymPokemonDefinition(65, 43),
                ),
            ),
            GymDefinition(
                "volcano",
                "홍련섬",
                "강연",
                listOf(
                    GymPokemonDefinition(58, 42),
                    GymPokemonDefinition(77, 40),
                    GymPokemonDefinition(78, 42),
                    GymPokemonDefinition(59, 47),
                ),
            ),
            GymDefinition(
                "earth",
                "상록시티",
                "비주기",
                listOf(
                    GymPokemonDefinition(111, 45),
                    GymPokemonDefinition(51, 42),
                    GymPokemonDefinition(31, 44),
                    GymPokemonDefinition(34, 45),
                    GymPokemonDefinition(112, 50),
                ),
            ),
        )

    fun get(id: String): GymDefinition = gyms.first { it.id == id }
}
