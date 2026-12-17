# 성도 1단계: 그림과 데이터 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 251종의 그림과 종·기술·특성 데이터를 앱에 싣되, 플레이는 지금과 똑같이 151종으로 남긴다.

**Architecture:** 이미 뽑아 둔 `build/gen2-assets/Resources`의 새 파일을 비공개 에셋 저장소에 더하고 앱 리소스로 복원한다. 데이터 JSON은 새 스크립트 하나가 #152~251만 덧붙인다. 1~151을 같은 규칙으로 다시 만들어 기존 값과 같은지 먼저 확인한다. `KantoSpecies.catalog`는 2단계까지 151종이므로 새 종은 앱에서 나올 수 없다.

**Tech Stack:** Python 3(`build/lounge-tools/bin/python`, Pillow), Swift 6 / Swift Testing, Tuist, git submodule

**Spec:** [2세대(성도) 포켓몬 확장](../specs/2026-12-17-johto-generation.md), [그림·데이터 확보 점검](../qa/2026-12-17-johto-assets.md)

## Global Constraints

- 고정 소스: pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`, PokeAPI CSV `e5b79b2e15d7c50735a945936afd4cd1cfd94eae`(버전 그룹 10).
- #1~151의 그림과 값은 바꾸지 않는다. #27 펫 그림도 기존 파일을 유지한다.
- 출현표(`local-encounters-v1.json`), `KantoSpecies`, `LocalMoveCatalog`의 내장 JSON, 트레이너 파티는 이 단계에서 건드리지 않는다.
- 보존된 서버와 `database/`는 바꾸지 않는다. `import-hgss-battle-catalog.py`는 서버 마이그레이션을 만드는 스크립트이므로 그대로 둔다.
- 원본 그림은 비공개 에셋 저장소에만 둔다. 공개 소스에는 `scripts/public-art.py`의 대체 그림을 쓴다.
- macOS 테스트는 `taskpolicy -b`로 돌린다. 다른 세션이 같은 체크아웃을 쓰므로 별도 worktree에서 작업한다. 작업은 차례로 한다. 각 작업자는 시작할 때 `handoff.md`를 읽고, 끝날 때 바꾼 파일·정한 것·다음 작업이 알아야 할 것을 적는다.
- **커밋과 푸시는 사용자가 요청할 때만 한다.** "커밋(요청 시)" 단계는 건너뛴다. 에셋 저장소 커밋도 같다. 커밋 전에는 `private-assets`에 로컬 변경이 있어 `make private-assets`가 멈추므로, 확인은 파일을 앱 리소스 경로로 직접 복사해서 한다.

## Review Focus

1. 기존 플레이어가 업데이트한 뒤 야생에서 #152 이상을 만난다 → 만나면 안 된다. Task 2의 `johtoDataStaysUnreachable`.
2. 손가락흔들기가 아직 구현하지 않은 2세대 기술을 부른다 → 부르면 안 된다. Task 2의 `metronomePoolIsUnchanged`.
3. 그림과 코드 중 하나만 갱신돼 등장 동작 목록이 통째로 사라진다 → 모든 포켓몬의 등장 동작이 멈춘다. Task 3의 개수 검사와 테스트를 같은 커밋에 둔다.
4. 복사하면서 기존 그림을 덮어쓴다 → #1~151이 조용히 바뀐다. Task 1의 `test_existing_picture_is_kept`.
5. 공개 소스만 받은 사람이 #152 이상 그림 없이 빌드한다 → 대체 그림이 있어야 한다. Task 5.

---

### Task 1: 스테이징한 그림을 에셋 저장소로 옮기기

**Files:**
- Create: `scripts/install-johto-assets.py`, `scripts/test-install-johto-assets.py`
- Modify(비공개 저장소): `private-assets/apps/macos/Projects/App/Resources/**`
- Modify: `scripts/shiny-mini-pet-icon-colours.json`, `scripts/export-shiny-mini-pet-icons.py:45`

**Interfaces:**
- Produces: `install(staged: Path, target: Path) -> list[Path]`: 대상에 없는 파일만 복사하고 바뀐 파일 목록을 돌려준다. 이미 있는 그림은 바이트가 달라도 항상 그대로 둔다(사전 점검에서 픽셀이 다른 기존 그림은 유지하기로 한 #27 한 장뿐이었고, 나머지 50여 장은 저장 방식만 달랐다).
- 양쪽에 있는 목록 JSON은 합친다. 기존 항목의 값이 항상 이기고 새 항목만 더한다. dict는 재귀로, `files`는 `file`, `images`는 `image` 값을 열쇠로 합친다. 이 밖의 목록이나 값이 서로 다르면 대상을 하나도 바꾸지 않고 `ValueError`.

- [x] **Step 1: 실패하는 테스트 쓰기:** `test_copies_only_new_files`, `test_existing_picture_is_kept`, `test_manifest_merge_keeps_old_entries_and_adds_new`(기존 항목의 해시가 남고 새 항목이 더해짐), `test_conflicting_manifest_changes_nothing`(대상 폴더가 그대로임까지 단언), `test_second_run_changes_nothing`.
- [x] **Step 2:** `python3 scripts/test-install-johto-assets.py` → FAIL(모듈 없음).
- [x] **Step 3: 구현.** 모든 파일을 먼저 검사하고 합친 결과를 만든 다음 쓴다.
- [x] **Step 4:** 같은 명령 → PASS.
- [x] **Step 5: 실행.** 먼저 `make private-assets`로 앱 리소스를 기준 상태로 만든다. 그다음 스크립트를 두 번, `--target private-assets/apps/macos/Projects/App/Resources`와 `--target apps/macos/Projects/App/Resources`로 돌린다. `git -C private-assets status --short`에서 수정(`M`)은 목록 JSON뿐이어야 하고, 두 대상의 파일은 같아야 한다.
- [x] **Step 6:** `build/gen2-assets/mini-draft.json`의 #152~251 색표를 `shiny-mini-pet-icon-colours.json`의 `species`에 더한다. 1~151 항목은 diff가 없어야 한다. `PokemonShinyMenuIcons.json`은 이 파일의 해시(`colours`)를 담으므로 `export-shiny-mini-pet-icons.py:45`의 범위를 251로 넓혀 다시 만들고, 나온 그림이 설치한 그림과 픽셀이 같은지 확인한다.
- [x] **Step 7: 커밋(요청 시).** 에셋 저장소에만 `feat(assets): add HGSS artwork for species 152-251`로 커밋한다. `PokemonMenuIcons/README.md`의 범위 수정도 함께 넣는다. 이 저장소의 서브모듈 갱신은 Task 3 커밋에 넣는다. 아래 [합치는 순서](#합치는-순서)를 따른다.

### Task 2: 종·기술·특성 데이터 #152~251

**Files:**
- Create: `scripts/extend-johto-catalog.py`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Resources/`의 `local-species-v1.json`, `local-battle-v1.json`, `local-abilities-v1.json`, `local-ability-metadata.json`(`genderRates`), `local-ability-descriptions-ko.json`, `local-hgss-machine-compatibility.json`, `local-battle-experience-v1.json`, `local-advanced-damage-v1.json`(`weights`), `game-text-en.json`(`species`)
- Modify: `scripts/export-hgss-battle-experience.py:34,41`, `scripts/import-hgss-english-text.py:20`의 범위를 251로
- Create: `apps/macos/Projects/Domains/Pet/Domain/Tests/JohtoDataTests.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/LocalBattleCatalog.swift`(`Species`에 `let evolvesFrom: Int?`)
- Modify: `LocalSinglePlayerTests.swift:55-56`, `BattleExperiencePolicyTests.swift:46,61`

**Interfaces:**
- Consumes: `build/gen2-assets/csv/*.csv`(없는 CSV는 고정 리비전에서 받는다. `pokemon_types`, `pokemon_types_past`, `ability_flavor_text` 등), `build/hgss-pret`
- Produces: 각 JSON에 같은 형식의 #152~251 항목. `local-battle-v1.json`의 `moves`에 새 기술 32개, `local-abilities-v1.json`의 `abilities`에 새 특성 14개. 2단계가 구현할 것은 `supported: false`·`handler: "unsupported"`(기술), `effect: "UNSUPPORTED"`(특성)로 표시한다.

- [x] **Step 1: 실패하는 테스트 쓰기**(`JohtoDataTests`)

```swift
@Test func everyCatalogCoversTheNationalDexTo251() {
    let dex = Array(1...251)
    #expect(LocalBattleCatalog.stats.species.map(\.dexNumber) == dex)
    #expect(LocalBattleCatalog.battle.species.map(\.dexNumber) == dex)
    #expect(Set(LocalBattleCatalog.abilities.species.keys) == Set(dex.map(String.init)))
    #expect(Set(LocalBattleCatalog.abilityMetadata.genderRates.keys) == Set(dex.map(String.init)))
}
@Test func everyLearnsetMoveAndAbilityIsDefined()   // 모든 learnset moveId와 abilityId가 정의 목록에 있다
@Test func johtoDataStaysUnreachable()              // KantoSpecies.catalog 151종, 출현표에 152 이상 없음
@Test func metronomePoolIsUnchanged()               // LocalMoveCatalog.data.moves에 새 32개 ID가 없다
```

```swift
/// 진화 전 단계 데이터가 지금 하트비늘과 교환 검증이 쓰는 계보와 같다 (2단계에서 계보를 이 값으로 바꾼다)
@Test func evolvesFromMatchesTodaysKantoLineage()   // #1~151: 부모를 151 이하로만 따라간 집합 == PokemonLegality.lineage(of:)
@Test func evolvesFromCoversJohtoLines()
// 154→153→152, 212→123, 197→133, 242→113→440 제외(251 초과는 nil), 25→172, 35→173, 39→174,
// 106·107·237→236, 124→238, 125→239, 126→240, 169→42→41, 186→61→60, 208→95, 230→117→116, 233→137
```

표본 값도 확인한다: 치코리타 종족값 `[45, 49, 65, 49, 65, 45]`, 마기라스 타입 `rock`·`dark`, 해피너스 성비 8(모두 암컷), 안농의 레벨업 기술은 237(잠재파워) 하나.

`evolvesFrom`은 `pokemon_species.csv`의 `evolves_from_species_id`이고 251을 넘으면 넣지 않는다. #1~151 항목에 더하는 유일한 새 필드다. 하트비늘이 2세대에서 진화 전 단계 기술을 떠올릴 때 쓴다(명세 3절).

- [x] **Step 2:** `cd apps/macos && taskpolicy -b xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' -only-testing:PetDomainTests/JohtoDataTests test` → FAIL(개수 151).
- [x] **Step 3: `extend-johto-catalog.py` 구현.** 종마다 항목을 만드는 함수를 1~251에 똑같이 적용하고, 1~151 결과가 (`evolvesFrom`을 빼고) 기존 JSON과 다르면 차이를 출력하고 파일을 쓰지 않는다. 규칙은 기존 `import-hgss-catalog.py`, `import-hgss-battle-catalog.py`, `import-hgss-abilities.py`를 따른다(4세대 이후 변경 되돌리기 포함). 기술머신 호환은 pret `personal.json`에서 읽는다. 한국어 특성 설명은 기존 파일의 출처와 같은 CSV에서 가져온다.
- [x] **Step 4:** 스크립트를 두 번 실행한다. 두 번째에는 `git diff`가 변하지 않아야 한다. 기존 1~151 줄에 변경이 없는지 diff로 확인한다.
- [x] **Step 5:** 개수를 단언하던 기존 테스트를 251로 고친다. `BattleExperiencePolicyTests:46`의 "목록에 없는 번호" 예시는 252로 바꾼다.
- [x] **Step 6:** `PetDomain` 스킴 전체 → PASS.
- [x] **Step 7: 커밋(요청 시).** `feat(macos): add species, move and ability data for 152-251`

### Task 3: 앱이 251종 그림 목록을 읽게 하기

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSPokemonEntry.swift:51`(151 → 251)
- Modify: `apps/macos/Projects/App/Sources/PokemonSpriteLoader.swift:30`(주석의 개수)
- Test: `HGSSPokemonEntryTests.swift:15-16`, `HGSSPokemonPictureMetadataTests.swift:17,22`, `HGSSBattleSpriteStoreTests.swift:54`, `ShinyPetSpriteTests.swift:28,53`
- Modify: `scripts/`의 `export-hgss-pokemon-entry.py:162`, `export-hgss-pokemon-picture-metadata.py:30`, `import-hgss-battle-sprites.py:67,145,147`, `export-shiny-pet-colors.py:114`, `verify-hgss-picture-sheets.py:30`, `test-hgss-pokemon-entry.py:45,56`의 범위

**Interfaces:**
- Consumes: Task 1이 설치한 그림. 앱 리소스 경로에 복사돼 있어야 한다.

- [x] **Step 1:** 테스트의 개수와 범위를 251로, `record(speciesID: 152) == nil`을 252로 바꾼다. 새 테스트 `everyJohtoSpeciesHasPetMiniAndBattlePictures`: #152~251마다 `PokemonSprites/<n>.png`·`<n>-shiny.png`, `PokemonMenuIcons/menu-<n>.png`와 이로치, `BattleSprites`의 앞뒤 그림이 번들에 있다.
- [x] **Step 2:** `PetPresentation` 스킴에서 네 테스트 묶음 → FAIL.
- [x] **Step 3:** 개수 검사를 251로 바꾸고 추출 스크립트의 범위를 넓힌다. 스크립트를 다시 실행한 결과가 Task 1의 파일과 같은지 바이트로 비교한다. `EvolutionSpriteSizingTests:35`는 `KantoSpecies` 기준이므로 151로 둔다. 등장 동작과 그림 메타데이터 추출은 다시 돌려 같았다. 내려받기나 ROM이 필요한 `export-shiny-pet-colors.py`, `verify-hgss-picture-sheets.py`, `import-hgss-battle-sprites.py --download`는 다시 돌리지 않았다.
- [x] **Step 4:** 같은 테스트 → PASS. `python3 scripts/test-hgss-pokemon-entry.py` → PASS.
- [x] **Step 5: 커밋(요청 시).** 서브모듈 갱신, `HGSSPokemonEntry.swift`, Task 3·4 테스트를 한 커밋으로 묶는다. `feat(macos): load pictures and entry motion for 251 species`

### Task 4: 울음소리 길이 #152~251

앱은 소리를 싣지 않고 길이 표(`HGSSMoveTiming.json`)만 쓴다. 울음소리 기술과 부화 장면이 이 길이를 쓴다.

**Files:**
- Modify: `scripts/export-hgss-move-audio.py:168-169`(범위 251)
- Modify(비공개 저장소): `HGSSMoveTiming.json`
- Test: `HGSSMoveSoundTimelineTests.swift:43-44,65`

- [x] **Step 1:** 테스트를 `cryFrames.count == 251`, `cryVariantFrames.count == 1757`로 바꾸고, 기존 단언(1번 모드 7이 12, 124번 모드 8이 61 등)은 그대로 둔다 → FAIL.
- [x] **Step 2:** 렌더러(`TetraSsky/DualRip` `f69e23c63a7d0985a474d0cbaeb2b364174748ac`)를 `build/` 아래에 받아 스크립트를 돌린다. 실패 0건이어야 한다.
- [x] **Step 3:** 이전 파일과 비교해 기존 키의 값이 모두 같은지 확인한다. 다르면 새 값을 쓰지 말고 차이를 보고한다.
- [x] **Step 4:** 테스트 → PASS.
- [x] **Step 5: 커밋(요청 시).** `HGSSMoveTiming.json`은 에셋 저장소에 있으므로 테스트는 Task 3 커밋에 함께 넣는다. `export-hgss-move-audio.py`의 범위 수정은 뒤 커밋으로 해도 된다.

### Task 5: 공개 소스용 대체 그림과 마무리 확인

**Files:**
- Modify: `scripts/public-art.py:112`(범위 251), 새 도구 그림 이름(`metal-coat`, `kings-rock`, `dragon-scale`, `up-grade`, `sun-stone`)
- Modify: `docs/design/` 또는 `ASSET_SOURCES.md`의 출처 기록, `docs/qa/2026-12-17-johto-assets.md`

- [x] **Step 1:** 임시 폴더에 `generate(root)`를 실행해 #152~251의 펫·미니·배틀 그림과 새 도구 다섯 개가 생기는지 확인한다. 도구 파일 이름은 `build/gen2-assets/Resources/ItemSprites`와 대조한다.
- [x] **Step 2:** `PetDomain`, `PetPresentation`, `PokeAIlday` 스킴 전체와 `make layout-check` → PASS. 실패가 있으면 원인을 적는다.
- [x] **Step 3:** 격리한 홈에 저장본을 복사해 앱을 실행한다(`pokeailday-app-qa`). 기존 포켓몬의 펫, 미니 펫, 배틀 등장이 이전과 같고 야생에서 #152 이상이 나오지 않는지 본다. 앱 크기 증가량도 적는다.
- [x] **Step 4:** 결과를 QA 문서에 적고 `git diff --check`와 `python3 scripts/verify-doc-links.py`를 돌린다.
- [x] **Step 5: 커밋(요청 시).** `docs(qa): record the species 152-251 data check`. 스크립트와 문서는 Task 3 커밋 뒤에 따로 넣어도 된다.

## 합치는 순서

2026-12-17에 사용자 요청으로 커밋했다. PR 없이 두 저장소의 main에 바로 올렸고, 나머지는 아래 순서를 따랐다.

앱 코드의 개수 검사와 에셋 저장소의 목록은 반드시 한 커밋에 함께 들어가야 한다. `HGSSPokemonEntry.swift`는 정확히 251종을 요구한다. 둘이 어긋나면 `load`가 nil을 돌려준다. 그러면 모든 포켓몬의 등장 동작이 사라지고, 그 장면의 이로치는 일반 그림으로 바뀐다. `release-preflight.py`는 이를 잡지 못하고 `make macos-test`가 잡는다.

1. 에셋 저장소: 브랜치를 만들어 커밋하고 PR로 main에 병합한다. 이 저장소가 가리키는 커밋이 그대로이므로 병합만으로는 아무도 영향을 받지 않는다. `PokemonMenuIcons/README.md`의 범위 수정도 넣는다.
2. 이 worktree의 `private-assets`에서 병합된 main 커밋으로 옮기고 서브모듈 갱신을 스테이징한다. squash나 rebase 병합은 SHA를 바꾸므로 작업 중인 커밋을 그대로 가리키면 안 된다.
3. 이 저장소: 서브모듈 갱신, `HGSSPokemonEntry.swift`, Task 3·4 테스트를 한 커밋에 넣는다. Task 2의 데이터와 테스트는 따로 커밋해도 된다. 스크립트와 문서는 그 뒤에 넣어도 된다.
4. 메인 체크아웃: 성도 문서의 추적되지 않은 사본과 `docs/{specs,plans}/README.md`의 로컬 수정이 있고, 다른 세션의 커밋하지 않은 작업도 있다. 성도 문서 사본만 옆으로 옮기고 README 두 개는 손으로 합친다. 그다음 `git submodule update --init private-assets`와 `make private-assets`를 돌린다.
5. 릴리스 빌드 전에 `make macos-test`를 돌린다.
6. 에셋 저장소 커밋을 푸시하기 전에는 이 worktree를 지우지 않는다. 서브모듈의 git 폴더가 이 worktree의 메타데이터(`.git/worktrees/pokeAIlday-johto/modules/private-assets`) 안에 있어 worktree를 지우면 함께 사라진다.

## 이 단계에 넣지 않은 것

- 새 기술 32개와 특성 14개의 효과, `KantoSpecies` 확장, 하트비늘과 합법성의 계보를 `evolvesFrom`으로 바꾸는 일, 합법성 검사, 세이브와 교환: 2단계.
- 2단계가 하트비늘과 251종을 위해 할 일:
  - 계보만 `evolvesFrom`으로 바꾸면 모자란다. `MoveRelearner.swift:13,21`과 `PokemonLegality.swift:114`는 레벨업 기술과 기술 정의를 `LocalMoveCatalog`의 내장 데이터(151종)에서 읽는다. #152~251의 레벨업 기술과 새 기술 32개를 여기에 이어야 한다. 잇지 않으면 피츄의 애교부리기(204)와 천사의키스(186)가 오류 없이 목록에서 빠진다.
  - 새 기술 32개의 `MoveInformation` 항목(설명)이 없다.
  - `TrainerGame+Codec.swift:69`가 `recentWildSpecies`를 1...151로 거른다. 다시 불러오면 최근 만난 성도 포켓몬이 목록에서 빠진다.
- 5·6단계: 안농 글자의 펫·미니·동행 그림, 성도 트레이너 카드, 상대와 알 그림에는 파일별 해시가 없다. 이 그림을 쓰는 단계에서 추출 스크립트와 함께 목록을 만든다.
- #172(피츄)의 정지 그림은 ROM 그림이고 움직이는 앞모습은 PokeAPI 그림이라 자세가 다르다. 2단계에서 둘을 함께 보여 주면 확인한다.
- 일반 트레이너 파티 재추출(`export-hgss-trainer-classes.py`)과 대사: 5단계.
- 안농 글자 그림과 부화 장면을 쓰는 코드, 부화 효과음: 6단계. 그림 파일은 Task 1에서 함께 들어간다.
