# HGSS interface reference system

The visual authority is the referenced HeartGold/SoulSilver GUI; where the two versions differ, HeartGold is the baseline (pinned `pret/pokeheartgold`). Tokens, components and the procedure for new screens are in the [design system](design-system.md). This document records the reusable implementation baseline and Korean-language adaptations. Menus remain single-screen; battle now uses the original upper/lower display roles. It does not certify pixel equality with a ROM capture. See the [battle reference research](hgss-battle-reference.md). In English mode, names and battle text follow the HGSS English message banks (Pokémon names in uppercase, typographic apostrophes, `$` prize money) under the same layouts; see the [localization spec](../specs/2026-11-13-macos-localization.md).

The original-artwork examples describe the private reference build. The
[public source export](../operations/private-repository-preflight.md#public-source-snapshot-and-dmg-preview)
uses original project artwork and authored motion.

## Coordinates and spacing

Main-menu buttons use the bundled HGSS menu sprites (`Resources/MenuUIIcons`) instead of SF Symbols.
The shared `HGSSMenuButtonLabel` reserves a 40×26 icon slot at the leading edge (the 40×32 sprites draw only rows 0–25, so the empty bottom rows are clipped to centre the art), followed by a 12pt gap
and leading-aligned text. One step, `HGSS.Metrics.menuSpacing` (12pt), separates every part of a row: frame edge → icon → title,
title → badges → frame edge, and the heading's icon → title. Menu rows are 50pt high with 18pt labels and 14pt badges. The same sprite is used in the 20pt dynamic menu heading. All three use the intermediate dialogue weight. Title length and hover
selection do not move the icon. Notification badges leave the 12pt icon-to-title gap in place. Pokémon, Bag and Account use original menu objects; Battle and Shop
adapt the original battle-items/items pocket glyphs, while Badges shares the Trainer Card icon.
Import provenance and hashes are recorded in `ASSET_SOURCES.md` and the icon manifest.

Production tokens live in `HGSSInterface.swift`. `HGSS.ds(n)` maps a DS logical coordinate to two internal points. Each display is 256×192 logical pixels / 512×384 internal pt. Battles stack two displays and use only integer DS display scales (1×/2×); other menu presentation remains unchanged. Retina backing scale does not change logical coordinates. Dimensions below are reference-guided reconstruction coordinates, not a claim that they were extracted from ROM tile maps.

| Component                 | DS units | macOS points |
| ------------------------- | -------: | -----------: |
| Canvas                    |  256×192 |      512×384 |
| Item-screen inset         |        2 |            4 |
| Pocket/currency header    |       32 |           64 |
| Item slot height          |       36 |           72 |
| Slot column/row gap       |        4 |            8 |
| Three-row grid height     |      116 |          232 |
| Header-to-grid gap        |        4 |            8 |
| Grid-to-footer gap        |        8 |           16 |
| Item footer height        |       28 |           56 |
| Party card minimum height |       42 |           84 |
| Party row gap             |        6 |           12 |
| Party right-column offset |        9 |           18 |
| Summary label width       |       58 |          116 |
| Summary row height        |       14 |           28 |

The item-screen vertical budget is exactly `2 + 32 + 4 + 116 + 8 + 28 + 2 = 192`. These screens own their full canvas. Do not place another common header, scroll container or footer around them. The summary also owns its full canvas and its return action. The party screen omits the common header so six cards fit above its prompt.

## Small pixel corners

The approved [pixel-corner refinement](../archive/specs/2026-11-06-pixel-corners.md) uses `HGSS.Radius` and `HGSSFrame` for shared fills, outlines and masks. Values are internal points before the existing display scale:

| Role                               | Token   | Radius |
| ---------------------------------- | ------- | -----: |
| Buttons, selected rows, item slots | control |    4pt |
| Information panels, dialogue       | panel   |    4pt |
| Game-panel outer bezel             | shell   |    8pt |
| HP, EXP, download progress         | bar     |    2pt |

Corners use 2pt orthogonal steps rather than smooth arcs. Preserve dimensions, rectangular button hit areas and visible selection outlines. Original party artwork, Pokémon/item sprites and asymmetric battle HUD silhouettes are exceptions: retain their authored shapes. These small corners are a product adaptation, not a claim of ROM pixel equality.

## Typography and pixels

- Body: Galmuri11-Regular 22pt (11×2). Bag and shop item names and descriptions use the 20pt dialogue style.
- Bag quantities and page counts use the compact 18pt style. Other secondary quantities and prices use Galmuri9-Regular 18pt (9×2).
- Dialogue body and confirmation answers use Galmuri11 Regular at 20pt with a light same-color overlay for an intermediate weight. At 20pt its digits and capitals are 9.2 DS px tall, matching FONT_SYSTEM's 9 px (`font_00000000.bin`, 2026-11-28 audit). The message windows (battle, evolution, PC, shop, trade, nickname and trainer setup) are two 32pt lines tall and advance 32pt (FONT_SYSTEM's 16 px) per line; `HGSSDialogueText` converts explicit newlines to line separators so SwiftUI applies the same line spacing (lines were 27pt apart before). The level-up stat window follows `battle_command.c` (14×12-tile window at tile 17, 7; names at x 0, "+N" two right-aligned digits at x 80, totals right-aligned in x 72–108) and uses the dialogue face. Compact prompt bars use the same weight at 18pt and can wrap longer messages. Lines align to a common leading edge with 4pt additional line spacing. Battle and move-learning dialogue share the same frame and text insets. Keep a fixed marker slot in the move-learning answer list so selection leaves both labels in place. The move-replacement screen uses the same intermediate weight for its 20pt move names and return label, 18pt PP, move details, and type badges. Type badges and move names share a 30pt row with a 12pt gap. Each 68×24pt type badge is centered with 3pt of space above and below its frame. Damage-category artwork uses a 48×24pt frame centered in its 30pt cell.
- Framed game buttons: 20pt dialogue lettering, minimum 44pt height, stepped border and two flat highlight bands. Menu entry, menu return, and party context buttons use a 48pt minimum.
- Item assets: the original 32×32 item_icon OBJ (`ItemSprites/`, `scripts/export-hgss-revival-items.py`) drawn whole at exactly 2× (`HGSS.Metrics.itemIcon`, 64pt) with nearest-neighbor interpolation. HGSS centres the 32×32 OBJ on its sprite position (cell OAM −16, −16), so the 24×24 art sits up and left of that point, as in the original. Do not draw it at 60pt or 40pt, which gave pixels unequal widths.
- Separate primary item name and secondary quantity/price; center the second line within the text pane, matching the reference's hierarchy.
- The original font and party miniature sprites have not been imported. Existing Pokémon battle sprites and Korean font substitutions remain explicit differences.

### Longer text in fixed boxes

Screens keep the original fixed DS coordinates, so longer translations, nicknames or more lines must fit inside their box instead of moving it (user decision 2026-11-18: fit text, not responsive re-layout).

- One- or two-line labels use `hgssFit(lines:minimumScale:)`: wrap to the line limit, then shrink to `HGSS.Fit.gentle` (0.8), `.standard` (0.7, default) or `.tight` (0.6). Do not add raw `lineLimit`/`minimumScaleFactor` pairs. The battle HUD name keeps its own 0.4 floor for 10-character nicknames.
- Labels on the `pc-button` nine-slice keep `HGSS.Metrics.buttonLabelInset` (8pt, the border width) on each side, so they shrink inside the border rather than over it.
- Nine-slice art (`pc-button`, the field window frame) is drawn by the app at the target size in DS pixels (`HGSS.nineSlice`, `HGSSNineSlice`) and shown with plain `resizable()`, like the party cards that use the same art. macOS 14 drew `resizable(capInsets:)` caps at about half size, so the summary 회복·대표로 buttons, PC buttons and field windows had thin borders there (2026-12-12). Enlarging the art to one point per pixel first was not enough (2026-12-13). `NineSliceArtworkTests` checks that the corners and 2-pixel border keep the art's pixels, and the summary buttons were compared with macOS 26 in a macOS 14.8.7 VM. The PC message window (`pc-message`) still used `resizable(capInsets:)` until 2026-12-14; in a window on macOS 14.8.7 its border was thin, while an offscreen `cacheDisplay` render of the same view matched macOS 27, so the PNG audits cannot catch this. `make layout-check` (`scripts/check-design-tokens.py`) now fails on `.resizable(capInsets:` in macOS sources.
- Paragraph lists in a fixed panel (for example the what's-new notice) use `HGSSFittingText`: 16pt, then 14pt, then 12pt with tighter spacing, and only then a scroll view. Titles and buttons stay in place.
- When a list is shown below a prompt, keep the prompt to one line so the rows and buttons do not move.
- Check with `make macos-audit-en`: it renders every audited screen in English (usually the longest copy) to `docs/generated/hgss-audit-en/` for comparison with the Korean captures in `docs/generated/hgss-audit/`. Tests that pin Korean text fail in this run; only the images matter.

## Component/state rules

The evolution-stone panel uses a native macOS layout with project-authored stone icons. It presents up to six compatible party members in two columns, previews the source and target before spending a stone, and shows the saved stat changes in a three-column grid. See the [stone-use contract](../specs/2026-11-24-evolution-stone-use.md).

`HGSSItemBrowser` owns six slots, paging, pocket selection, an explicit return action and item selection. `HGSSPartyGrid` / `HGSSPartyCard` own stagger and party metrics. `HGSSFrame`, `HGSSHPBar`, `HGSSButtonStyle` and `HGSSResourceSprite` share rendering primitives.

Party sprites occupy an 80pt left pane, preserving the reference's name/HP-bar indentation rather than starting text immediately beside a 50pt icon pane. The small Poké Ball mark uses whole 4× pixel cells on the party screen and 2× cells in the summary header. `HGSSPromptBar` is shared by the production party/footer and its offscreen fixture. Escape still dismisses the popover when its common header is hidden.

The battle lower screen draws the original backdrop (`a/0/0/7` char 28, palette 246, screen 43: white with grey bands and a faint Poké Ball, `HGSSBattlePartyArtwork/command-backdrop.png`) under every command menu. While battle text, the entrance or a move plays, HGSS switches to `BATTLE_MENU_0` (`battle_io_command.c:592`, `battle_input.c` `sBattleMenuTemplates`), which has no buttons, no party gauge (`BattleInput_DisableBallGauge`) and no hint, so the app's `.waiting` command mode shows the backdrop alone. Clicking anywhere on it or pressing `Enter` still advances the text. The commands and party gauge appear when the player chooses again. The original slide-in of the buttons is not reproduced.

The move list keeps one cursor for the player's side for the length of a battle, as HGSS stores it per battler in the battle's own data (`BattleInput_CursorSave_FightMenu`). FIGHT opens on the move slot chosen last, a switch-in keeps that slot, a Pokémon without a move in that slot starts on the first move (`BattleInput_CursorMove_FightMenu`), and the next battle starts on the first move. A slot that cannot be chosen (no PP) falls back to the first selectable move. Struggle is not remembered.

Party cards use a 64×64pt Pokémon image in production and offscreen fixtures. Keep the Poké Ball mark inside the card's vertical content padding; a negative vertical offset makes it overlap the top frame at that image size.

The normal shop uses the original all-offer paged grid and currency header, without the previous invented category toolbar. The bag shows only the app's supported pockets; it does not advertise nonexistent mechanics. Selected slots use a red outer edge with a white inset; absent entries use dotted outlines. There is one selected slot at a time. Item action overlays own mouse and keyboard input; left/up selects cancel and right/down selects the enabled action. Empty pockets retain pocket navigation and provide a keyboard-operable shop/return action. Dismissed notices do not replace the next item description. See the [item-action UX specification](../archive/specs/2026-11-06-item-action-ux.md). Page/pocket changes reset selection. Shop arrows move between product slots, with outward horizontal arrows paging from the corresponding column. Down from the last item in a column selects the return button, and Up restores the previous slot. Removed inventory entries close their action panel. When `HGSSShopArtwork` is bundled the shop is drawn from the original touch-screen artwork (`HGSSShopScreen`): list, quantity and confirmation backgrounds, cursors, arrows and A/B buttons at their original coordinates, with results and refusals in the top dialogue window ([quantity spec](../specs/2026-11-15-shop-quantity.md)). Both shop layouts show the product’s effect and target after it is opened with a click or Enter. The artwork layout uses the space below the question in the quantity dialogue, and the fallback uses its existing purchase sheet. A first-step purchase prompt or refusal can also show the description. The hand-drawn shop described above remains the fallback for builds without that artwork.

The DS reference displays the selected item's explanation separately from the grid. Every bag pocket uses the same plate (icon, name, then the quantity on the grey band) with no separate description strip; opening an item shows its description in the dialogue. Pocket buttons show only the original pocket icons (medicine, balls, TMs & HMs in HGSS order) on the 32 DS px grid, with the open-pocket palette on the current pocket. TM/HM rows follow `BagApp_PrintItemNameAndMaybeQuantityOnWindow`: the move name, then the original "No." glyph and digits with the quantity at x 48 for a TM, or the "HM" label and digit without a quantity; discs are the original item icons (`HGSSBagArtwork`, [spec](../specs/2026-11-18-hgss-bag-machine-artwork.md)). Users open the selected machine to read its description. The app uses its own machine learning panel for party compatibility, move replacement, and confirmation. Purchase and recovery continue through existing server commands. The app menu/close controls in the header, representative-pet actions, PP pocket split and stat IV annotations are product extensions, not original HGSS widgets.

## Reference comparison and verification

| Surface | Evidence                                                                                                                                                                           | Correction in this audit                                                                                                               |
| ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| Bag     | [HGSS Key Items pocket](https://guidestrats.com/pokemon-hgss-apricorn-box/)                                                                                                        | Restore slot height, pocket strip, page footer and full canvas; remove always-visible extra description row.                           |
| Shop    | [HGSS Athlete Shop](https://guidestrats.com/pokemon-hgss-pokeathlon/), [shared normal-mart renderer](https://github.com/pret/pokeheartgold/blob/master/src/overlay_03/shop_menu.c) | Full currency header, six-slot proportions, centered prices, larger return control; remove category toolbar.                           |
| Party   | [HGSS party capture](https://x.com/no_dupes/status/1811481107184967771)                                                                                                            | Larger cards, shared row gap/right offset, remove duplicate header.                                                                    |
| Summary | [HGSS skills capture](https://guidestrats.com/pokemon-hgss-kings-rock/)                                                                                                            | Inset the table inside its coral frame, center slate labels, restore HP bar on skills page, separate IV notes from actual stat values. |

`HGSSVisualAuditTests` renders the production components with `ImageRenderer` at 512×384. Test resources use the same bundled fonts and images; tests assert resource availability, actual PostScript names, image dimensions and visibility of all three item rows. Local artifacts are generated in `docs/generated/hgss-audit/` (ignored by Git). No window or production application is launched.

This verifies offscreen components, not interactive popover anchoring, native focus, clicks, live server states or exact pixel equivalence. Battle presentation has a separate [animation spec](../specs/2026-11-04-hgss-battle-animation.md) and offscreen frame/GIF checks. Account and badge pages remain outside the reference-screen comparison; they must not inherit a blanket claim of HGSS reproduction.

Observed validation for this audit: `make macos-test` passed 37 tests (24 domain, 5 token tracking, 8 presentation including 3 offscreen tests); app `xcodebuild ... build`, `make layout-check` and `git diff --check` passed. Four component images (party, bag, shop, skills summary) were produced; the bag/shop/summary and party composition were inspected against the linked references. The artifact fixtures use illustrative local data, not a live account or server response.

## Desktop game-panel exterior

The pet now presents a custom borderless, nonactivating panel instead of native popover chrome; see [panel spec](../specs/2026-11-04-pixel-game-panel.md). The original 512×384 canvas is framed by an 8pt stepped dark-teal bezel, a 28pt title strip and a 4pt authored pixel shadow. Total footprint is 532×432pt. There is no native arrow, rounded backdrop or system window shadow. The shell close button stays available while in-canvas server commands are disabled. Existing menu/return controls remain in their screens; duplicate in-canvas close buttons were removed.

The presenter tracks the pet window, flips left near a right edge and constrains its frame to the visible display area. Outside clicks, Escape, hiding, sleep and the close control update the same presentation binding used by battle cancellation. The invisible anchor does not intercept pet clicks or drags. Native confirmation dialogs and the pet's right-click menu remain outside this exterior refinement.

Offscreen shell fixtures use production components and illustrative party/shop state. They preserve the existing font and assets. Placement tests cover flips, visible-frame clamping, displays with negative coordinates and fixed-size fallback on tiny visible areas. Live focus, outside clicks, Spaces and display changes still require interactive verification; the production application was not launched.

## Keyboard interaction

[Keyboard spec](../specs/2026-11-04-game-keyboard.md) defines window-local routing. Arrows and 1–6 move the same visible selection used by mouse controls; Enter/Space confirm. Items require opening their action panel before execution. Disabled battle commands are skipped during directional navigation. On the recovery item target screen, Pokémon the item cannot be used on are dimmed and skipped by the arrows, and the cursor opens on the first one it can be used on when the selected Pokémon cannot take it (a dimmed card also dims its cursor, report 2026-12-12). Summary left/right changes tabs, A chooses the representative pet when permitted and H opens recovery tools. Learning overlays own input before their underlying screen; Escape postpones learning and never silently declines a move.

The shell includes a compact hint and an accessible `?` button. `?`/F1 opens a pixel-styled help overlay without altering the 512×384 canvas. Command+1…6 opens party, battle, bag, shop, badges and account respectively; M opens the menu. Brackets or Page Up/Down change item pages; Tab/Shift+Tab change bag pockets. Auxiliary account, badge and recovery buttons retain native Tab/Space navigation. Escape/B returns from nested screens before dismissing the top-level menu. Purchase, move replacement, release and account conflict policies remain unchanged.

Keyboard handlers run only for the key game panel and pass through text editing and unrelated modifier combinations. Held activation keys are consumed without repeating actions. Hidden/disabled screens cannot route gameplay actions; help and close remain available during network work. Live keyboard focus and VoiceOver still require interactive testing once application launch is authorized.

### 포켓몬 목록 카드 (2026-11-05)

`HGSSPartyGrid`는 원본 128×48 카드의 2열 3행과 오른쪽 열 8px 단차를 사용한다.
배경은 `PartyUI`의 원본 타일·팔레트 추출 PNG이며, 이름·레벨·현재/최대 HP는 실제 개체 값이다.
HP는 50% 초과 녹색, 20% 초과 황색, 그 이하는 적색이고 0이면 빈 바다.
실제 보유한 소형 메뉴 아이콘만 표시하며 빈 슬롯에는 개체를 만들지 않는다.
성별 저장값이 없는 기존 개체는 현재 `?`로 표시한다. 기존 개체 성별 부여 정책은 사용자 확인 중이다.
세부 의도·검증은 [포켓몬 카드 spec](../specs/2026-11-05-hgss-party-cards.md)을 참조한다.

파티 선택 메뉴(`HGSSPartyContextMenu`)는 원작 `party_context_menu.c`처럼 파티 화면 오른쪽 아래의 작은 창으로 열린다. 창은 안내 바와 같은 흰 바탕·주황 테두리를, 항목은 `HGSSButtonStyle`을 쓴다. 순서 바꾸기의 출발 칸은 원작 팔레트 7 대신 주황(`HGSS.medicineOrange`) 표시로 구분한다. 교체 연출은 원작 `sub_0207FD6C`의 16단계×8 DS 픽셀 좌우 슬라이드를 따른다. 「도구」는 같은 창을 「지니게 하다 / 맡다 / 그만두기」로 바꾼다. 가방의 도구 메뉴는 이 창이 아니라 원작 가방 아래화면(`HGSSBagItemMenu`, NSCR 45·NCLR 41)이다: 흰색·밝은 회색 머리줄 위의 「어떻게 할까요?」 창(DS x 0~256, y 0~32, 원작 x 8~240을 화면 폭 전체로 넓힘. 2026-12-03 사용자 지적 "좌우 여백이 있던데 채우도록", `BagKeyboardNavigationTests.theItemMenuQuestionFillsTheWidth`. 「이동」의 「어디로 옮길까요?」 창도 폭 전체), DS y 40으로 올린 도구 칸, 그 아래 원작 윗화면이 보여 주던 도구 설명 창(도구 칸과 같은 테두리, 「어떻게 할까요?」 창과 같은 흰 바탕, DS x 8~248, y 81~126, 긴 설명은 글자를 줄여 안쪽 여백 안에 맞춤), DS 128~191행의 2×2 버튼과 「그만둔다」, 빨간 커서 테두리(원작 그림 `bag-menu-*`, `bag-cancel-*`). 「버린다」의 수량 화면은 원작 `BAG_BG_LAYOUT_TRASH`의 「× 001」 창과 화살표(`bag-quantity-*`), A·B 버튼(`bag-trash-*`)이고, 「이동」은 다른 도구를 이름만 있는 얇은 판으로 바꾼다(`BAG_BG_LAYOUT_MOVE`, NSCR 44: 칸 왼쪽에서 DS 16, 아래에서 2, 높이 24, 점선 없음). 커서가 다른 도구 칸에 오면 칸 테두리 대신 원작 둥근 커서(cell 20, `bag-move-cursor`)를 칸 왼쪽 위에 그린다(2026-12-06 사용자 지적, `BagKeyboardNavigationTests.moveInsertsTheItemAtTheChosenSlot`). 메뉴 칸은 원작처럼 자리가 고정이지만, 학습장치는 「사용한다」·「버린다」가 없어 「건네준다」·「이동」을 첫째·둘째 칸에 둔다(2026-12-06 사용자 결정). 기술 학습 결과 등 확인할 대화가 열리면 파티 선택 메뉴를 닫는다. 대화와 확인창이 겹칠 때는 맨 앞 창만 표시하고 그 창에서 클릭과 게임 단축키를 받는다.

도구를 지닌 포켓몬의 카드에는 `party-held-item.png`(plist_gra 20·21의 0번 타일)가 카드 내부 (60,48)에 16×16으로 나온다.
목록 카드의 볼은 공통 `HGSSBallMark`가 아닌 `party-ball.png`(원본 NCGR2/NCLR8)를 사용한다.
카드 전용 메뉴 아이콘 프레임은 내부 64×64이며 투명 여백을 고려해 (32,0)에 배치한다.
이름·레벨·HP는 내부 22pt 보통 굵기와 2px 어두운 그림자를 사용한다.
선택 외곽선은 수동 사각 Path 대신 원본 카드의 알파 윤곽을 2 논리 px 확장해 생성한다.

레벨·HP 숫자와 Lv./슬래시는 `HGSSPartyNumber` 및 `party-number-*` 원본 HGSS
비트맵을 사용한다. 숫자 8px 고정 자간과 원본 그림자를 유지하고 내부 2배로 출력한다.
이름의 Galmuri 설정과 숫자 렌더링은 독립적이다.

선택된 포켓몬 아이콘은 원작의 y=-3/+1 논리 픽셀 점프를 반복한다. HP 0·상태 이상·
비선택·동작 줄이기에서는 정지한다. HP에 따라 주기는 0.4/0.6/0.8초다.
[아이콘 점프 spec](../archive/specs/2026-11-05-party-icon-bounce.md)을 참조한다.

### 근처 대전 목록 (2026-11-28)

근처 대전 화면([명세](../specs/2026-11-28-local-network-battle.md))은 교환 화면의 트레이너 카드 줄을 쓰지만, 전적이 있는 줄은 교환 줄과 배치가 다르다.

- ID(`ID No.`)를 오른쪽 띠에서 이름 아래 작은 줄(ds 8)로 옮기고, 오른쪽 띠에 전적("3승 1패", "999승 999패 999무", "첫 대전", "버전 다름")을 `hgssFit`으로 넣는다. 7자 이름 + 가장 긴 전적 + ID 띠를 원래 크기로 한 줄에 두면 약 620pt가 필요해 496pt 줄에 들어가지 않기 때문이다.
- '나' 줄의 "나" 표시는 이름 위가 아니라 ID 줄 앞에 둔다. 60pt 줄 높이에 캡션·이름·ID 세 줄이 들어가지 않는다.
- 버전이 다른 상대의 줄은 `HGSS.slate`로 덮어 흐리게 보인다.
- 규칙 창(싱글배틀·플랫배틀 / 3vs3·6vs6·자유)과 받기 예/아니요는 원작 콜로세움 접수처 창 그림 대신 앱의 목록 창(`HGSSContextMenuWindow`)을 쓴다. 고를 수 없는 인원 규칙은 흐린 버튼으로 남겨 커서가 닿고, 고르면 원작 "Three/Six Pokémon are needed." 문구를 띄운다.
- 창이나 대화 상자가 열리면 대화 상자가 가리는 세 번째 줄을 숨기고 두 줄만 보인다(고른 상대의 줄은 계속 보이고 선택 표시를 유지한다).
- 참가 포켓몬 고르기는 원작 ENTER 문맥의 파티 화면(HP 막대 없는 카드, 기술머신 ABLE!과 같은 자리의 FIRST~SIXTH/NOT ENTERED)을 쓴다. 선택 창은 원작처럼 ENTER 또는 NO ENTRY, SUMMARY(대전용 복사본의 요약, 대표 지정 없음), QUIT이다. 다른 점: CONFIRM·CANCEL은 원작 오른쪽 아래 버튼 그림 대신 파티 화면 하단 줄의 `HGSSButtonStyle` 버튼이다. 수가 모자라도 CONFIRM은 흐린 버튼으로 남아 커서가 닿고, 누르면 원작 문구를 띄운다. 결정한 뒤에는 같은 줄에 "Awaiting your friend's selection."과 CANCEL만 남고, 이때 Enter는 아무 일도 하지 않으며 Esc나 CANCEL 클릭으로만 그만둔다.
- 대전은 야생·체육관과 같은 배틀 화면에서 진행한다. 배경은 `battlefield-building-0`, 상대 그림은 상대가 고른 주인공(`link-trainer-male`/`link-trainer-female`)이다. 원작 시퀀스 1(체육관 관장 컷인)이 없어 트레이너 등장만 재생한다. 받은 쪽은 자기 포켓몬이 아래에 보이도록 뒤집은 화면을 읽는다. 문구는 msg_0197(923 통신 대기, 593 가방, 955 기권 질문, 956 상대 기권, 970 승부 시작, 974 내보냄, 990 상대가 불러들임, 785/787/789 결과)을 따른다. 한국어 문구는 원작 한국어판과 대조하지 못했다.
- 기권 질문(955)은 원작처럼 메시지 창에 쓰고, 아래 화면에 규칙 창과 같은 예/아니요 목록 창(`HGSSContextMenuWindow`)을 띄운다. 커서는 아니요에서 시작한다. 도망, 메뉴 이동, ⌘ 단축키는 이 질문을 띄우고, 예를 고르면 원하던 화면이 아니라 결과를 읽은 뒤 근처 대전 목록으로 돌아간다. Esc는 다른 배틀처럼 패널만 숨기고 대전은 이어지며, 명령 창의 Backspace는 아무 일도 하지 않는다. 상대를 기다리는 동안에는 원작 "통신 중입니다." 문구만 쓰고, 아래 화면은 재생 중처럼 원작 바탕만 보인다. 영문 트레이너 이름 뒤 조사는 "Gold이(가)"처럼 두 꼴을 함께 쓴다. 연결이 끊기면 재생을 멈추고 "연결이 끊어졌어요. 이번 대전은 기록하지 않았어요."를 띄운 뒤 목록으로 돌아간다.
