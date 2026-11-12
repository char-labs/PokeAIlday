# HGSS 원작 기술 애니메이션 도입

상태: 사용자 요구 승인, 구현 진행 중. 전체 기술의 원작 프레임 일치는 미검증.

## 승인된 의도

기술별 원작 움직임을 재현한다. 텍스처 수집이나 매핑 완료를 연출 재현 완료로 간주하지 않는다. PP·피해·전투 난수는 저장된 전투 결과를 따르며 연출을 다시 그려도 재계산하지 않는다. 실제 사용자 저장과 분리한 QA 프로필로 검증한다.

## 원본과 재현 가능한 변환

출처: https://github.com/pret/pokeheartgold , 고정 커밋 `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`.

| 리소스        | 원본                | 현재 변환 결과                                       |
| ------------- | ------------------- | ---------------------------------------------------- |
| 기술 스크립트 | `a/0/1/0`           | 467개, 17,605개 명령                                 |
| 파티클        | `a/0/2/9`           | 486개 SPA 중 스크립트가 사용하는419개, 텍스처1,370개 |
| 2D 스프라이트 | `a/0/2/2`–`a/0/2/5` | 28개 리소스 조합, NANR 순서·셀 원점·팔레트           |
| 배틀 배경     | `a/0/0/7`           | 50개 그룹, 150개 타일맵 PNG                          |

수집: `scripts/collect-hgss-animation-assets.py`. 변환: `scripts/export-hgss-move-effects.py`, `scripts/export-hgss-sprite-effects.py`, `scripts/export-hgss-battle-backgrounds.py`. 앱 리소스는 `Resources/HGSSMoveEffects`, `HGSSMoveSprites`, `HGSSBattleBackgrounds`에 포함한다. SPA 인덱스를 기술ID로 추정하지 않는다.

## 현재 연결된 동작

원작 스크립트의 방출기 선택·대기·분기·콜백, 매니저별200입자/20방출기 제한, 고정소수점 입자 운동과 자식 입자, 여섯 행동 계열, 텍스처·색·알파·크기 곡선, 카메라·투영을 앱 배틀 타임라인에 연결했다. 공통 수명 비율로 대상까지 보간하던 경로를 대체했다. 화염방사 전용 입 좌표 보정도 소스 좌표계 연결로 대체했다.

성장·요가포즈·플래시·튀어오르기·꼬리흔들기·이동·흔들림·일부 아핀·그림자분신·작아지기와 일부 원본2D 스프라이트 태스크를 이식했다. 배경 타일맵·스크롤·일부 페이드가 연결되었다. 리소스 수집 범위와 실제 태스크 구현 범위는 다르다.

행동 불가(잠듦·마비 등)에는 선택 기술의 연출을 붙이지 않는다. 깨어남/기술 사용 안내를 분리한다. 솔라빔 등의 충전은 variant0, 발사는 variant1이며 PP는 충전 때만 소비한다. 기술 연출 뒤 HP를18프레임 스크롤한다. 동작 줄이기 설정은 정적인 대표 프레임을 표시한다.

## 완료 기준과 남은 범위

- [x] 원작 명령 경계와 리소스 참조를 검증한다.
- [x] 양쪽 행동 주체의467개 스크립트가 종료하고 유효한 텍스처/유한 좌표를 생성한다.
- [x] 실제 QA 배틀에서 화염방사·물대포·전기쇼크·싫은소리와 PP 단일 차감, Enter 진행을 확인한다.
- [x] 솔라빔 충전/발사에서 PP 단일 소비와 발사 후 피해를 확인한다.
- [x] 원작 스크립트에서 사용하는 네이티브/2D 태스크와 배경 래스터·우선순위 경로를 연결한다. 1,868개 컨텍스트 구조 검사에서 미구현 진단이 없다.
- [ ] 원본 음향 엔진과 재생 동기화를 연결한다.
- [x] 솔라빔 HUD 겹침: 원작 HP OAM0 /3D BG0우선순위1에 맞춰 레이어 순서를 수정하고 HUD 픽셀 보존을 검사한다. 수직 광선과 큰 플레어는 원작 SPA107 데이터에 존재하므로 임의 회전·축소하지 않는다.
- [ ] 모든 기술의 명중/실패/무효/다단·자기대상·양측 프레임을 원작 영상과 대조한다.

정상/충전 variant0과 발사 variant1을 양측에 적용한1,868개 재생 기록을 검사한다. 이는 구조·시뮬레이션 검사다. 원작 영상 프레임 일치율을 뜻하지 않는다. 원작 풀 제한에 도달하는 정상 진단과 미구현 태스크 진단을 분리한다. 전체 동일 재현으로 표시하지 않는다.

검증: [E2E 기록](../qa/2026-11-07-hgss-native-animation-e2e.md). 구현 체크리스트: [재생기 계획](../plans/2026-11-07-hgss-motion-runtime.md).

## 추가 이식 및 수정

지연값0 팔레트 점멸을 허용하고34태스크의 지연/반복 인자와 첫 회만 소비하는 hold를 원작에 맞췄다. sourceFX_MUL 반올림과XYZ회전 상수, 텍스처 clamp/repeat/mirrored-repeat 및 음수UV, near/far면 클리핑과 원근 보정UV를 반영했다.

2D 태스크5김밥말이·6뼈다귀부메랑·7뱀눈초리/겁나는얼굴·24하드플랜트·26꿀꺽을 추가했다. 배경 명령34의 행동 대상 측/콘테스트 분기를 연결했다. 포켓몬 복제 슬롯58/60/61/81/82와 기본75수명·우선순위는 별도 그래프로 연결하며, 79의 일반 도구 스프라이트 슬롯과 혼동하지 않는다. 복제 팔레트 스냅샷과 특수 날씨/윈도 마스크 분기는 미검증/미구현 진단을 유지한다.

추가 배치: Foresight/원한의 전후 레이어, 밝기85의 적용면과 실제 대기 시간을 연결했다. 원작 DS의 픽셀 깊이·polygonID 혼합 억제 및 전체 영상 대조는 남아 있다.

## 후속 렌더링과 전투 피드백

불투명 포켓몬 도형을 먼저 그리고 반투명 입자 도형을 원본 제출 순서로 처리하도록 수정했다. A3I5/A5I3 텍스처는 샘플 알파가31이어도 반투명 도형 단계에 속한다. 공통 능력치 상승·하락은 원본 NARC61 스크립트12·13을 사용한다. 실제 전투 적용과 검증은 [피드백 명세](../archive/specs/2026-11-07-battle-feedback-and-experience.md)에 기록한다. 전체 기술의 원작 영상 프레임 일치와 음향은 아직 완료로 주장하지 않는다.

## Audio deferred — 2026-11-08 user decision

Audio playback is outside the current release scope. Do not bundle WAV/SDAT files in the app or DMG. Preserve the exporter and dormant playback code for future work; generated clips live only in ignored `build/hgss-deferred-audio`. The shipping `HGSSMoveTiming.json` retains script wait lengths without audio playback. This decision supersedes earlier audio completion checklist items.

## 2026-11-09 현행 검사

[후속 검사](../qa/2026-11-09-battle-follow-ups.md): 1,868개 문맥에서 모든 미구현/미지원 명령 진단을 검사하고 양측467개 기술을 실제 렌더링했다. 네이티브/2D/래스터/윈도·깊이/polygonID 경로의 과거 미이식 목록은 현재 코드와 구분한다. 팔레트·전환·일부 순서의 원작 프레임 검증과 전체 원작 영상 대조는 남아 있으며, 음향 보류는 유지한다.

2026-11-09 추가 점검은 기존 승인된 원작 연출 범위에서 진행한다. 역할놀이의 복제 위치는 복제되는 외형의 종·성별 높이 정보와 일치해야 하며, 원래 개체 이름과 임시 외형을 혼동하지 않는다. 전투 결과와 저장·난수는 바꾸지 않는다. 팔레트·전환의 소스 상태 검사와 원작 영상 프레임 대조 증거는 구분한다.

같은 임시 외형 일관성은 분신·작아지기의 복제 스프라이트에도 적용한다. 본체의 표시 외형과 잔상의 원본 그림이 다른 종으로 갈라지지 않도록 한다.

[2026-11-09 추가 시각 점검](../qa/2026-11-09-move-visual-audit.md)에 임시 외형 복제 오류의 재현·수정 및 원작 프레임 비교의 남은 조건을 기록한다.

[원작 프레임 비교 후속](../qa/2026-11-09-original-frame-reference.md): 해시가 일치하는 원본 빌드와 별도 초기화 도구로 네 기술의 양쪽 방향 7,200프레임을 확보했다. 역할의 원작 배경 픽셀에서 드러난 중간 팔레트 계수의 Swift 연산 우선순위 오류를 수정했다. 전체467개 기술·변형·결과의 프레임 일치는 아직 미검증이다.

원작 기술 스크립트의 재생은 두 VBlank당 한 메인 태스크 틱인 명목30Hz에 맞춘다. 원작 역할 팔레트 캡처의 네 화면 프레임 간격과 메인 루프 대기 순서로 확인했으며, 과거60Hz 재생 경로를 수정한다. 전투 결과·스크립트 프레임 번호·교체/등장 시계는 바꾸지 않는다.

### Additional observed reference evidence

The [expanded original-reference audit](../qa/2026-11-09-original-frame-reference.md) covers978 controlled renderer contexts. Shared rendering now follows original post-intro BG3 platform relocation, native ghost-slot ownership, grass-field Secret Power script selection and first-stored16-colour move-background palette loading. These corrections implement existing original-animation intent. Controlled renderer coverage does not close full pixel or battle-outcome acceptance.

The [actual combat-outcome audit](../qa/2026-11-09-hgss-combat-outcome-reference.md) observes agreement for selected miss/type-immunity gating and a confirmed failure for per-hit multi-hit presentation. The all-outcome acceptance checkbox remains open. This is observed implementation evidence, not a relaxation of approved original-behavior intent.

The later [per-hit receipt correction](2026-11-09-hgss-multi-hit-playback.md) addresses that demonstrated fixed-two/variable aggregation failure with immutable per-hit state and one dialogue page. [Correction evidence](../qa/2026-11-09-hgss-multi-hit-playback.md) separates automated hit sequencing and native UI checks from still-open original pixel/timing parity.

[전체 타임라인 입자·타이밍 검증](../qa/2026-11-09-hgss-frame-parity.md): SE 대기 시간의60→30Hz 단위 변환, 이동 방출기의 종료 순서, 곡선 시작 좌표, 회전 깊이·종료와 공중날기 초기 이동을 보정했다. 선정 장면의 모든 틱을 비교하며, 전체467개 기술의 픽셀 일치와 정확한 소리·울음 종료 시점은 여전히 검증 중이다.

후속 보정은 네이티브 태스크의 공용 인자 레지스터 덮어쓰기와 실제 방출기 종료에 따른 대기를 재현한다. 초음파·화염방사·마그마스톰의 배경 복귀 시점, 불대문자의 흰색 복귀를 수정했다. 원본 시트554개는 ROM 픽셀과 일치하며, 남은 가장자리·그래픽 평면 지연과 정확한 SE/울음 대기 시간은 [동일 QA 기록](../qa/2026-11-09-hgss-frame-parity.md)의 미완료 항목으로 유지한다.
