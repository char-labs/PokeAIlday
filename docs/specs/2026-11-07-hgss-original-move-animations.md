# HGSS 원작 기술 애니메이션 도입

상태: 사용자 요구 승인, 구현 진행 중. 전체 기술의 원작 프레임 일치는 미검증.

## 승인된 의도

기술별 원작 움직임을 재현한다. 텍스처 수집이나 매핑 완료를 연출 재현 완료로 간주하지 않는다. PP·피해·전투 난수는 저장된 전투 결과를 따르며 연출을 다시 그려도 재계산하지 않는다. 실제 사용자 저장과 분리한 QA 프로필로 검증한다.

## 원본과 재현 가능한 변환

출처: https://github.com/pret/pokeheartgold , 고정 커밋 `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`.

| 리소스 | 원본 | 현재 변환 결과 |
| --- | --- | --- |
| 기술 스크립트 | `a/0/1/0` | 467개, 17,605개 명령 |
| 파티클 | `a/0/2/9` | 486개 SPA 중 스크립트가 사용하는419개, 텍스처1,370개 |
| 2D 스프라이트 | `a/0/2/2`–`a/0/2/5` | 28개 리소스 조합, NANR 순서·셀 원점·팔레트 |
| 배틀 배경 | `a/0/0/7` | 50개 그룹, 150개 타일맵 PNG |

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

불투명 포켓몬 도형을 먼저 그리고 반투명 입자 도형을 원본 제출 순서로 처리하도록 수정했다. A3I5/A5I3 텍스처는 샘플 알파가31이어도 반투명 도형 단계에 속한다. 공통 능력치 상승·하락은 원본 NARC61 스크립트12·13을 사용한다. 실제 전투 적용과 검증은 [피드백 명세](2026-11-07-battle-feedback-and-experience.md)에 기록한다. 전체 기술의 원작 영상 프레임 일치와 음향은 아직 완료로 주장하지 않는다.

## Audio deferred — 2026-11-08 user decision

Audio playback is outside the current release scope. Do not bundle WAV/SDAT files in the app or DMG. Preserve the exporter and dormant playback code for future work; generated clips live only in ignored `build/hgss-deferred-audio`. The shipping `HGSSMoveTiming.json` retains script wait lengths without audio playback. This decision supersedes earlier audio completion checklist items.
