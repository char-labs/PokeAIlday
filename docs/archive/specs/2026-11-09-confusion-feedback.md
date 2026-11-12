> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Feature Spec: Confusion battle feedback

> Status: Verified within the evidence and limits below
> Last verified against code: 2026-11-09
> Owner: Project owner
> Related plan: ../../plans/2026-11-09-confusion-feedback.md

## Intent

혼란에 걸린 포켓몬과 혼란으로 인한 자해를 전투 화면에서 구분할 수 있게 한다.

## Scope

- 로컬 전투의 아군과 상대 모두에 혼란 부여, 행동 전 혼란, 자해 피격 연출을 적용한다.
- 기존 혼란 지속 턴, 확률, 피해 계산과 저장 형식은 유지한다.
- 일반 상태이상 배지나 데스크탑 상시 효과는 추가하지 않는다.

## Behavior and acceptance criteria

- 혼란이 새로 부여되면 HGSS 공통 애니메이션6을 원본 스크립트로 재생한 뒤 부여 메시지를 표시한다. 기술 자체의 애니메이션과 상태 부여 연출은 구분한다.
- 혼란 판정이 실제 수행되는 행동 직전에 같은 효과를 한 번 재생한다. 정상 행동이면 이후 기술 애니메이션으로 이어진다.
- 원작 sub0038/0039 순서대로 혼란 메시지, WaitButtonABTime30에 해당하는 대기, 공통 애니메이션6을 순서대로 재생한다. 자해면 다음 페이지에 자해 메시지를 표시하고 원작 공통 HP 루틴의 피격 점멸을 거쳐 HP를 감소시킨다. 임의의 흔들림이나 상대 공격 애니메이션을 추가하지 않는다.
- 역린/난동 등의 종료와 기존 나무열매 섭취 효과로 발생한 혼란도 부여 연출 대상이다.
- 이미 혼란인 대상에 실패한 재부여, 혼란 해제 후, 혼란 판정에 도달하지 않은 행동에는 효과를 재생하지 않는다.
- 교체, 기절, 전투 종료 시 입자와 흔들림을 남기지 않는다. 양쪽 포켓몬과 자해 기절을 검증한다.
- 동작 줄이기에서는 회전과 흔들림 대신 짧은 정적 강조로 상태와 HP 변화를 전달한다.

## Policies and constraints

- 기존 SwiftUI 전투 타임라인과 행동 결과 전달 구조에 통합한다.
- 표시 문자열로 혼란 이벤트를 추측하지 않고 명시적인 행동 결과를 사용한다.
- 네트워크, 원시 로그 수집, API, 혼란 규칙 변경은 없다.
- 고정 HGSS 소스 e1d5a4606640e31c44d36714ad0b5cdd9c8763fd의 archive61 member6, SPA27 emitter5 및 효과음2001 명령을 재사용한다. 오디오 파일 번들 추가는 기존 보류 정책을 따른다. 전체 ROM 화면 비교 없이 프레임 일치라고 주장하지 않는다.

## Evidence and decisions

| Statement | Kind | Evidence or approver |
| --- | --- | --- |
| 혼란은 전투 조건의 confusion 값이며 행동 판정에서 자해가 결정된다. | current fact | LocalMoveEffects.swift, LocalCombat.swift |
| 변경 전에는 LocalBattleStep에 혼란 전용 표시 정보가 없었다. | baseline fact | LocalBattleStep.swift |
| 기존 기술 연출과 별개인 짧은 상태 연출을 타임라인에 추가한다. | decision | User requested original HeartGold reproduction on 2026-11-09 |
| 항상 도는 장식보다 부여/행동 시점에 재생하는 방식을 사용한다. | decision | 전투 진행과 상태 인과관계를 보존하기 위한 선택 |

## Documentation impact

- Update docs/domain/local-single-player.md and docs/domain/hgss-moves.md.
- Keep existing status dialogue wording constraints from 2026-11-08-hgss-status-dialogue.md.

## Verification

- Domain/runtime tests: new confusion, successful action, self-hit, recovery, failed reapplication, rampage completion and self-hit faint.
- Presentation tests: event ordering, correct actor, cleanup and reduced motion.
- Native QA using an isolated app/profile; preserve existing running QA app and real save data.
- Review scoped diff and git diff --check; record commands and limits in a dated QA note.

## Change record

- 2026-11-09: Original reproduction approved by user; replace proposed generic effects with verified original script behavior.

## Original evidence

- Source: https://github.com/pret/pokeheartgold/tree/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd
- include/constants/battle_subscript.h: BATTLE_ANIMATION_CONFUSED = 6.
- subscript_0037_Confuse.s: common animation before infliction message.
- subscript_0038_Confused.s and subscript_0039_HurtSelfInConfusion.s: confusion message, animation, then normal move or self-hit message/HP update.
- subscript_0040_SnapOutOfConfusion.s: recovery message without animation.
- BattleController_EmitPlayStatusEffect: same battler as attacker and defender.
- files/a/0/6/1 member6: SPA27, emitter5, callbacks [0,1,5,0,0,0] and [1,0,8256,0], SE2001 pan-117 delay4 count4.

- subscript_0002_UpdateHp.s calls FlickerMon before UpdateHealthBar. ov12_0225A9B0/ov12_0225FF80 implement six visibility toggles at callback0/3/6/9/12/15, then restore visibility at16. This replaces the initial assumption that self-hit needed no blink.

## Verification outcome

[Checks, native frames and remaining limits](../../qa/2026-11-09-confusion-feedback.md). Source/script/resource reuse and targeted behavioral acceptance criteria verified; full running-ROM pixel/FPS parity and installed-app battle replay are not claimed.
