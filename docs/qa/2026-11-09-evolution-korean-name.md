# Evolution name localization

Small UI maintenance: evolution intro interpolated `sourceSpeciesName` directly; it now uses the existing `PokemonDisplayName.name(for:)` mapping, matching the completion text. Internal sprite/species keys remain unchanged.

`/tmp/evolution-ko-tests.log`:4 LearningText tests passed, including the full Kanto displayed-name/particle table. `/tmp/evolution-ko-build.log`: native Release build passed in isolated DerivedData. `git diff --check` passed.

Isolated `com.pokeailday.macos.evolutionkoqa` profile: Pidgey18→Pidgeotto. Native AX text and screenshot showed `오잉..? 구구의 상태가...!`; artifact `build/ux-review/evolution-korean/native-start-korean.png`. Completion uses the already-localized target name. No real-profile evolution was triggered and no real save was replaced.

Installed `/Users/yunbeom/Applications/PokeAIlday.app`; deep/strict signature and product hash verification passed. Executable SHA256: `e0ecdd250c4c1f2ae6f26bb5e4b4bdbbf9c5fd65ec8be43e635efb1a014ee8dc`. No commit/push requested.
