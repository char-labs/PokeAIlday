# HGSS 날씨 턴 연출 실행 체크리스트

Spec: [HGSS 날씨 턴 연출과 대사](../archive/specs/2026-11-11-hgss-weather-presentation.md)

1. 원작 공통 애니메이션 19–22를 `HGSSCommonBattleAnimations.json`에 추가한다 (`scripts/export-hgss-confusion.py` 일반화). → 디코드 진단 0, 기존 6번 SHA 불변.
2. PetDomain: `LocalBattleWeatherFeedback`을 단계에 추가한다. `weatherResidual`은 만료 판정·지속/종료/피해 페이지·스피드 순서를 처리하고, 턴 종료 순서를 날씨 → 특성 → 잔여로 바꾼다. 시작 대사도 날씨별로 바꾼다. → 신규/갱신 Domain 테스트.
3. PetPresentation: `LocalWeatherTimeline`(지속 애니메이션, 피해 깜빡임+HP)을 `PetView` 재생에 연결하고 상시 오버레이를 제거한다. → 타임라인 테스트, 기존 서버 타임라인 테스트 갱신.
4. 문서 갱신, `make macos-test`, 앱 빌드, offscreen 확인, `git diff --check`.
