# 일반 트레이너전 구현 체크리스트

Spec: [조우 게이지에서 만나는 일반 트레이너전](../specs/2026-12-04-local-trainer-battles.md)

## 1. 데이터
- [x] `scripts/export-hgss-trainer-classes.py`: 고정 리비전 `trainers.json`에서 12직업의 관동 종 파티와 패배 대사(영어), 종별 원작 트레이너 최저 레벨을 `local-trainers-v1.json`으로 뽑는다. (`--verify`는 만들지 않음: 다시 실행하면 같은 파일이 나온다.)
- [x] `export-hgss-gym-leader-artwork.py`에 12직업 앞모습(`trainer-<직업>`)을 더해 다시 뽑고 `ASSET_SOURCES.md`에 기록한다.

## 2. 도메인 (PetDomain)
- [x] `LocalTrainerClass`·`localTrainerParty`: 직업 표, 파티 생성(마릿수·레벨·진화 단계·개체값·기술). 테스트: 마릿수 상한, 레벨 공식, 진화 되돌림/따라가기, 관동 밖 종 제외.
- [x] `WildEncounter.trainer`(선택 필드)와 야생 세 번 뒤 트레이너(`localWildEncountersSinceTrainer`). 테스트: 네 번째 조우, 저장 적법성.
- [x] 트레이너 조우에서 `.startBattle`은 `beginTrainerBattle`(id `trainer-<직업>`, rulesVersion `local-trainer-v1`). 도망 차단 문구, 볼 튕김, 경험치 야생과 같은 1.25배, 최대 5마리(4마리 10%·5마리 5%), 상금, 승리·패배·포기. 테스트는 원작 함수 이름을 남긴다.

## 3. 화면 (PetPresentation)
- [x] 들판·기존 대기 화면의 트레이너 조우 문구(앞모습은 배틀 등장에서).
- [x] 원작 트레이너 전환(효과 6·7): `HGSSTrainerEncounterTransition`, 그림은 `export-hgss-gym-leader-artwork.py`.
- [x] 등장 문구 "{직업}{이/가} 승부를 걸어왔다!"·"내보냈다!", 승리 재등장과 패배 대사. 명령 화면은 포기 대신 도망.
- [x] 한·영 문구(`localization-en.json`), 화면 테스트.

## 4. 확인
- [x] macOS 스킴 전체(복원 단계 제외), `git diff --check`.
- [ ] 실제 앱에서 트레이너 조우 → 배틀 → 승리/도망/볼 한 번(`pokeailday-app-qa`).
- [x] 현재 계약(로컬 모험·관동 체육관과 조우·조작 가이드)과 스펙 인덱스 갱신.
