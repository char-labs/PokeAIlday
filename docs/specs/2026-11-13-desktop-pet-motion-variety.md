# Change spec: 데스크톱 펫 모션 다양화

Status: Approved
Owner: char-yb
Approval: 2026-11-13 사용자 피드백("포켓몬 모션이 더 다양했으면 좋겠는데 부가적인듯")에 대해 사용자가 아틀라스 프레임 재생(1)과 상태별 모션 분리(2) 범위의 spec 작성을 요청했다. 같은 날 사용자가 아래 열린 결정을 권장안대로 확정하도록 승인했다("권장하는 방향대로").
Current contract: [성장·작업 반응](../domain/progression.md) · [AI 작업 반응](../guides/macos-controls.md#ai-작업-반응)

## Change and acceptance

현재 동작(코드 관측): 데스크톱 펫은 `PetView.desktopPetSprite`에서 확인된 AI 작업 중에만 0.36초 주기의 상하 bounce와 4° 기울기를 보이고, 그 밖에는 완전히 정지한다. `PokemonSpriteLoader`는 종별 아틀라스(`PokemonSprites/<dex>.json`, 종당 16–250프레임, 평균 약 87)에서 JSON에 처음 나오는 프레임 한 장만 잘라 쓴다. TexturePacker 아틀라스는 프레임이 파일명 순서대로 저장돼 있지 않아서(예: 1번은 `0095.png`가 먼저 나옴) 정지 이미지도 시퀀스의 첫 장이 아닐 수 있다. 종별 HGSS 등장 모션(`HGSSPokemonEntry`)은 배틀 등장에만 쓰인다.

변경:

1. **아틀라스 프레임 재생.** 프레임을 파일명 숫자 순으로 정렬해 루프 재생한다. trimmed 프레임은 `sourceSize`/`spriteSourceSize`에 맞춰 같은 캔버스에 배치해 프레임 사이에 위치가 흔들리지 않게 한다. 현재 아틀라스는 종마다 `sourceSize`가 하나로 통일돼 있다(2026-11-13 151종 확인). 표시 배율은 현재 기준(`EvolutionSpriteSizing`, 첫 프레임 metrics)을 유지해서 크기가 프레임마다 달라지지 않게 한다.
2. **상태별 모션.**
   - 대기: 아틀라스 루프를 12fps로 재생하고 bounce·기울기는 없다.
   - 확인된 AI 작업 중: 기존 bounce·기울기를 유지하고 그 위에 아틀라스를 24fps로 재생한다. 작업 반응은 대기와 한눈에 구분돼야 한다.
   - 작업 종료(활동 중 → 대기 전환): 해당 종의 HGSS 앞모습 등장 모션을 한 번 재생한 뒤 대기로 돌아간다. 등장 데이터가 없는 종은 생략한다.
   - 기절: 지금처럼 정지 + 흑백 + 반투명이다. 아틀라스 첫 장(정렬 기준)을 표시한다.

Acceptance:

- 대기 중인 151종 모두 아틀라스 루프가 재생되고, 정렬된 프레임 순서를 따른다. 프레임 전환 때 스프라이트 기준점이 흔들리지 않는다.
- 작업 반응 시작·정지 시점은 [progression](../domain/progression.md)의 규칙과 같다. 대기 루프는 작업 반응이 아니며 앱 실행·전면 전환으로 bounce·등장 모션이 시작되지 않는다.
- 작업 종료 시 등장 모션은 한 번만 재생되고, 재생 중에 새 작업이 시작되면 즉시 작업 반응으로 바뀐다.
- 움직임 줄이기(Reduce Motion)에서는 모든 데스크톱 모션을 멈추고 정렬된 첫 장을 표시한다.
- 아틀라스나 JSON을 읽지 못하면 지금처럼 이니셜 대체 표시로 떨어지고 크래시하지 않는다.
- 팝오버·배틀·진화 화면 등 데스크톱 펫 외 표면의 스프라이트 표시는 바뀌지 않는다.

Non-goals: 화면 위 걷기·창 이동, 새 스프라이트 에셋 제작, 배틀 스프라이트·파티 아이콘 모션 변경, 효과음.

## Constraints and open decisions

- 개인정보: 새 입력 수집이 없다. 작업 반응은 기존 로컬 관측만 쓴다.
- 성능: 데스크톱 펫은 항상 떠 있다. 프레임은 종 변경 시 한 번 디코드해 캐시하고(기존 `NSCache` 한도 안에서), 대기 루프는 작업 중보다 낮은 갱신 간격을 쓴다. 대기 상태에서 CPU 사용이 지금보다 눈에 띄게 늘지 않는지 Activity Monitor로 확인한다.
- 접근성: Reduce Motion을 따른다(위 acceptance).
- 확정된 결정 (2026-11-13 사용자 승인, 권장안 채택):
  - **재생 속도.** 아틀라스 메타데이터에 프레임별 duration이 없으므로 고정 속도를 쓴다. 대기 12fps, 작업 중 24fps.
  - **등장 모션 트리거.** 작업 종료(활동 중 → 대기 전환) 시 1회. XP 반영·레벨업 순간을 트리거로 쓰려면 데스크톱 표면에 그 이벤트를 새로 노출해야 하므로 이번 범위에서 뺀다.
  - **대기 중 가끔 나오는 동작**(수십 초마다 등장 모션, 좌우 반전 등)은 이번 범위에서 뺀다. 1·2를 적용한 뒤 피드백을 보고 정한다.

## Evidence and completion

- Targeted checks and acceptance evidence: (구현 후) 프레임 정렬·trim 배치·Reduce Motion 정지 단위 테스트, PetDomain/App 테스트, 대기·작업·종료·기절 상태 화면 확인, 대기 CPU 비교.
- Verification scope/date and skipped checks:
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/guides/macos-controls.md#ai-작업-반응`에 대기 루프와 종료 모션을 추가한다.
- Unresolved follow-ups and their active destination:
