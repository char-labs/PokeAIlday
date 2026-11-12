> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/architecture/macos-runtime.md](../../architecture/macos-runtime.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# 단일 앱 실행

> Status: Verified
> Owner: Product owner
> Last verified against code: 2026-11-05

사용자 요청으로 중복 펫·토큰 감시·저장 쓰기를 방지한다. 앱 재실행은 기존 펫을 표시한다.
일반 Launch Services 열기뿐 아니라 직접 실행, 앱 복사본과 동시에 시작한 프로세스도 대상으로 한다.

- 같은 macOS 사용자에서는 안정된 Application Support 경로의 비차단 파일 잠금을 한 프로세스만 획득한다.
- 잠금 획득 전에 TokenUsageStore, 업데이트 작업과 펫 UI를 시작하지 않는다.
- 두 번째 프로세스는 기존 앱에 표시 요청을 보내고 종료한다. 일반 재열기의 reopen 이벤트도 펫을 표시한다.
- 파일을 지우지 않고 열린 descriptor로 소유권을 유지한다. 종료·강제 종료 후 OS가 잠금을 해제한다.
  남은 파일은 다음 실행을 막지 않는다. descriptor는 exec 시 상속하지 않는다.
- 잠금 경로 접근 오류는 명시적으로 안내하고 종료한다. 보호 없이 실행하지 않는다.
- 기존 펫·로그인·게임 저장 데이터는 초기화하지 않는다. 이전 보호 기능 없는 버전은 교체 시 먼저 종료한다.

검증: 두 잠금의 상호 배제·실패 후 첫 잠금 유지·해제 후 재획득·실패 경로를 자동 검사하고,
실제 Release 실행 파일을 동시에 두 번 실행해 프로세스 한 개 및 펫 표시를 확인한다.
설계 영향은 macOS 시작 수명주기에 한정하며 API·DB 정책은 변경하지 않는다.

추가 사용자 요청: 알림 설정의 중복 앱 항목은 프로세스와 별도로 확인한다. 기존 몬스터볼
아이템 스프라이트를 macOS 다중 해상도 AppIcon.icns로 패키징하고 Info.plist에 지정한다.
아이콘은 기존 픽셀·투명도를 유지한다. 알림 DB를 직접 수정하거나 다른 앱 알림 설정을 초기화하지 않는다.

## 검증 결과

- `DesktopPetWindow` 테스트 2개 성공: 상호 배제, 실패한 획득 시 기존 잠금 유지, 잠금 해제 후
  재획득, 잔여 파일 허용, 접근 실패를 확인했다. 루트 `make macos-test`에도 해당 스킴을 추가했다.
- 최신 Release 빌드 성공. 설치본과 DMG 준비본에서 실행 파일을 동시에 세 번 직접 실행해
  두 프로세스 exit code 0, 한 프로세스 유지 결과를 확인했다.
- 이후 정상 종료·재실행 및 일반 `open` 재열기에도 한 프로세스만 유지됐다.
  `/Users/yunbeom/Applications/PokeAIlday.app`에서 실행 중인 펫 화면을 computer use로 확인했다.
- AppIcon.icns 다중 해상도 생성, 패키지 포함과 CFBundleIconFile 지정, 생성 이미지 표시를 확인했다.
  생성 명령은 `swift apps/macos/scripts/build-app-icon.swift
  apps/macos/Projects/App/Resources/ItemSprites/item-poke-ball.png
  apps/macos/Projects/App/Resources/AppIcon.icns`이다(한 줄로 실행).
- 최신 DMG 재생성·checksum 검증 및 `git diff --check` 성공.
- 현재 기기의 알림 등록에는 `com.yunbeom.pokeailday`와 `com.pokeailday.macos`가 있었다.
  이전 ID의 알림 항목은 실행 중 프로세스가 아니며, OS 알림 DB/사용자 설정은 삭제하지 않았다.
- 보호 기능이 없는 예전 바이너리까지 소급해 종료시키지는 않는다. 기존 실행본을 종료하고
  보호 기능을 포함한 새 빌드로 교체한 뒤 검증했다. 강제 종료 시 해제는 OS descriptor 수명에
  의존하며, 실제 사용자 저장본을 대상으로 SIGKILL 시험은 수행하지 않았다.
