# macOS 다국어 지원 체크리스트

Spec: [../specs/2026-11-13-macos-localization.md](../specs/2026-11-13-macos-localization.md)

- [x] 1. PetDomain 기반: `AppLanguage`, 언어 설정 해석, 런타임 카탈로그·템플릿 렌더러, 완전성 테스트
- [x] 2. HGSS 영문 게임 데이터 생성 스크립트(고정 pret 리비전)와 `game-text-en.json`; 이름·설명 API의 언어 분기
- [x] 3. 설정 UI와 즉시 적용(앱 시작 시 해석, 패널 재구성, 기존 `battle-display-language` 통합)
- [x] 4. Domain 전투·포획·진화·학습·상점 대화 번역
- [x] 5. Presentation 화면·접근성 문구 번역
- [x] 6. App·Platform(알림, 업데이트, 경고창, 스토어 메시지) 번역
- [ ] 7. 검증: 영어 화면 한글 잔존 검사, 테스트, 주요 화면 English 캡처, 현재 계약 문서 갱신
  - 남은 것: 실제 앱에서 언어 전환을 수동으로 확인하는 일(열린 메뉴 위치 유지, 알림·경고창 문구).
