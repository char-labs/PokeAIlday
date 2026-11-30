# 라운지 포켓슬론 숍 부스 구현 계획

> 실행: 이 세션에서 직접 구현(native). 단계는 체크박스로 추적한다.

**Goal:** 배틀프런티어 로비 문장 바닥 좌우에 포켓슬론 돔 숍 부스를 옮기고 BP 점원을 원작 부스 간격으로 세운다.

**Architecture:** 내보내기 스크립트가 돔 1층 지형 블록(지형 282)을 다른 라운지 방처럼 `rooms/pokeathlon-dome/`으로 내보낸다. 변환 스크립트는 돔 지형 모델과 소품에서 부스 상자만 잘라 로비 자리로 옮기고, 그 칸들을 막는다. 앱은 `LoungeSpot`의 BP 점원 좌표만 바꾼다.

**Tech Stack:** Python 3 + ndspy 4.2.0 + Pillow(가상환경), Swift 6/SceneKit, Swift Testing.

**Spec:** [라운지 3차 — 포켓슬론 숍 부스](../specs/2026-11-30-lounge-pokeathlon-booths.md)

## Global Constraints

- 원작 고정 커밋 `pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`(체크아웃 `build/hgss-pret`).
- 좌표는 전역 로비 칸이다. 로비 방(battle-tower)은 전역 (0, 2)에 있어 방 좌표 z = 전역 z − 2.
- 돔 부스 원본 상자(돔 칸): 왼쪽 x 8…13 · z 6…9, 오른쪽 x 33…38 · z 6…9. 로비 자리(전역): 왼쪽 x 8…13, 오른쪽 x 17…22, z 13…16.
- 점원: 왼쪽 대상 (11, 15)·서는 칸 (11, 17), 오른쪽 대상 (20, 15)·서는 칸 (20, 17). 위를 보고 말을 건다.
- 원작 에셋은 `private-assets`에만 둔다. 앱 저장소에는 스크립트와 코드만 커밋한다.

## Review Focus

- 센터 ↔ 로비 북쪽 ↔ 매트로 가는 길이 부스 때문에 끊기지 않는다(z 17, x 14…16).
- 벤치를 뺀 자리 (22, 13…14 전역 11…14 중 부스 밖)가 보이지 않는 벽으로 남지 않는다.
- 부스 뒷벽이 뒤쪽 조각상·문장을 가리는 정도(높이 결정 후 사용자 확인).
- 클릭으로 카운터 너머 점원을 누르면 서는 칸까지 걸어가 대화한다.
- 기존 TV 자리 복원 뒤 그 칸이 통행 규칙과 맞는다.

---

### Task 1: 돔 지형 내보내기

**Files:** Modify `scripts/export-hgss-lounge-artwork.py`

- [x] `ROOMS`에 `("pokeathlon-dome", "MAP_POKEATHLON_DOME_INTERIOR_1F", 154, 252, 37)`를 더한다. 행렬 검사는 첫 칸의 지형을 쓰도록 폭 2를 허용한다(돔 두 번째 블록 283은 모델 416바이트로 비어 있다).
- [x] 가상환경에서 `python3 scripts/export-hgss-lounge-artwork.py build/hgss-pret` 실행 → `rooms/pokeathlon-dome/`이 생기고 기존 방 파일은 바뀌지 않는다(`git -C private-assets status`).

### Task 2: 부스 잘라 붙이기와 통행

**Files:** Modify `scripts/convert-hgss-lounge-scenes.py`

- [x] `BOOTHS = [((8, 6), (8, 13)), ((33, 6), (17, 13))]`(돔 왼쪽 위 칸 → 전역 로비 왼쪽 위 칸, 6×4). 돔 모델·소품 삼각형을 상자로 자르고(`clip`) 옮겨 1층 메시에 더한다. 뒷벽 높이 상한은 렌더를 보고 정한다.
- [x] 부스 칸 전부를 막고, 벤치 소품을 `DROPPED_PROPS`로 빼고 남는 벤치 충돌 칸을 연다. TV 칸 `(7, 6)`을 `DROPPED_PROPS`에서, `(24, 6)`을 `STAFF_TILES`에서 뺀다.
- [x] 변환 실행 → `lounge-layout.json` 행에서 부스 칸 `#`, (11, 17)·(20, 17)·z 17 줄 `.` 확인. 로비 렌더를 사용자에게 보여 주고 높이를 확정한다.

### Task 3: 점원 자리와 테스트

**Files:** Modify `LoungeField.swift`, `HGSSLoungeTests.swift`

- [x] 실패하는 테스트 먼저: `theBPClerksStandAtTheEndsOfTheLobby`를 부스 좌표(대상·서는 칸·위 보기, 대상 칸 막힘, 서는 칸에서 센터 입구까지 길 있음)로 바꾸고 실패를 본다.
- [x] `LoungeSpot.all`의 BP 점원 두 줄을 새 좌표로 바꾸고 주석의 원작 근거를 고친다 → `HGSSLoungeTests` 통과.

### Task 4: 문서·검사·실제 앱

- [x] 현재 계약(`docs/guides/macos-controls.md` 라운지 절, `lounge-frontier-bp.md` 대체 표시) 갱신, 스펙 Evidence.
- [x] `PetPresentation` 전체, `make ui-check`, `git diff --check`. 실제 앱에서 두 부스 대화 → 교환.
