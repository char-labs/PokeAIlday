> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS 메뉴 아이콘과 고정 정렬

> Status: Verified
> Owner: Product owner
> Last verified against code: 2026-11-05

사용자의 메뉴 스크린샷 요청에 따라 SF Symbols를 실제 HGSS 메뉴·주머니 그래픽으로 교체한다.
포켓몬·가방·계정은 원본 메뉴 오브젝트, 배틀·숍은 전투도구·도구 주머니 도형을 원본 프레임에
배치한다. 배지는 원작의 배지 접근 위치인 트레이너카드 도형을 공유한다. 원작에 없는 항목을
원작 메인 메뉴에 존재했던 아이콘이라고 설명하지 않는다.

- 버튼 공통 레이블은 왼쪽 40×32 아이콘 칸과 12pt 간격의 텍스트 칸을 가진다.
- 짧거나 긴 한국어 이름, 호버/방향키 선택이 아이콘의 x 좌표를 바꾸지 않는다.
- 전체 버튼 영역의 클릭과 기존 키보드 이동·동적 제목은 유지한다.
- 상단 동적 제목도 같은 HGSS 아이콘을 표시한다.
- 에셋은 로컬 번들에서 읽고 출처·리비전·해시 및 재현 명령을 기록한다.

검증: 가져오기 해시 검사, 짧은/긴 제목의 아이콘 영역 동일 이미지 비교,
PetPresentation 테스트, Release 빌드 및 실제 앱 메뉴 확인. API·게임 규칙은 변경하지 않는다.

## 검증 결과

- 고정 리비전에서 가져온 5개 PNG의 SHA-256 검증 성공.
- PetPresentation 53개 테스트 성공. 제목 길이가 다른 공통 레이블의 왼쪽 40px 이미지가
  동일하며 아이콘의 색상 정보가 실제로 포함되는지 확인했다.
- 최신 Release 앱 빌드 성공. 사용자 Applications 앱과 DMG 준비본을 교체하고 실제 메뉴에서
  원본 아이콘·상단 제목·왼쪽 정렬을 computer use로 확인했다. 작은 주머니 도형은 2배 최근접 확대했다.
- DMG 재생성·checksum 검증과 `git diff --check` 성공. API 규칙·저장 데이터 변경 없음.
