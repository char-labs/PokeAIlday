# GitHub 프로필 펫의 사용과 이탈 분석

- 상태: Implementing (2026-12-23 테스트, 실제 GitHub 연결과 운영 Mixpanel 수신 확인 남음)
- 요청: 2026-12-23 사용자 — "실제로 Github App이랑 연동된 이벤트, README를 사용하고 있는 이벤트, 그리고 연동 해제, 혹은 README에 제거 이벤트 등등 관련 이벤트들을 수집하기 위해 믹스패널 이벤트를 추가해줘. 향후 사용자 중 몇명이 해당 기능을 사용하였고, 얼만큼 이탈이 발생되었는지 추적하기 위함이며 다음 액션 아이템을 도출하기 위해"
- 대체: [GitHub 프로필 README에 대표 펫 GIF 올리기](2026-12-21-github-readme-pet-gif.md)의 비목표 "이용 분석 이벤트"를 이 스펙이 대체한다.

## 이벤트

| 이벤트 | 언제 | 속성 |
| --- | --- | --- |
| `pet_menu_used` (기존, `item = github`) | GitHub 화면을 열 때 | `from` |
| `github_pet_connect_started` | **GitHub 연결**을 누를 때 | 없음 |
| `github_pet_connect_failed` | 승인 전에 끝날 때 | `connectFailure`: 코드 만료, 거절, 네트워크·응답 오류 |
| `github_pet_connected` | GitHub 로그인 승인이 끝났을 때(앱 설치 확인 전) | 없음 |
| `github_pet_setup_needed` | 프로필 저장소나 GitHub 앱 설치가 없을 때 | `setupNeed`, `trigger` |
| `github_pet_published` | 새 그림을 올렸을 때, 그림이 같아도 README에 다시 보이기 시작했을 때 | `trigger`: 직접·자동, `newlyShown`, `readmeMini`, `readmeScale` |
| `github_pet_publish_failed` | 자동 재시도까지 끝나고도 실패했을 때, 제거에 실패했을 때 | `trigger`: 직접·자동·제거, `publishFailure`, `httpStatus`(HTTP 오류만) |
| `github_pet_auto_publish_changed` | 자동 반영이 켜지거나 꺼질 때 | `enabled`, `autoPublishReason`: 직접, 다른 Mac에서 연결 |
| `github_pet_removed` | README에서 펫이 빠졌을 때 | `removedFrom`: 앱에서 제거, 연결 해제하며 제거, README에서 직접 삭제 |
| `github_pet_disconnected` | 연결이 끝났을 때 | `disconnectReason`: 직접 해제, 인증 만료·취소, `petRemoved` |
| `github_pet_gif_saved` | **GIF로 저장**으로 파일을 저장했을 때 | 없음 |

모든 이벤트와 사용자 프로필에 `githubPetStatus`를 [펫 설정 속성](2026-12-17-pet-settings-analytics.md)과 같은 방식으로 붙인다. 이벤트는 상태를 바꾼 뒤에 기록한다.

| 값 | 뜻 |
| --- | --- |
| 연결 안 함 | 로그인 기록이 없다 |
| 연결만 함 | 연결했지만 README에 펫이 없다 |
| 자동 반영 꺼짐 | README에 펫이 있지만 새로 올리지 않는다 |
| 사용 중 | README에 펫이 있고 자동으로 바뀐다 |

`eventSchemaVersion`을 7로 올린다. 7 이상 이벤트에만 이 값이 있다.

## 제약

- GitHub 아이디, 저장소 이름, 인증 코드와 토큰, 오류 문구, 이 Mac의 README ID는 보내지 않는다.
- 분석용으로 GitHub에 추가 요청을 보내지 않는다. 자동 반영이 소유권을 보려고 이미 읽는 README에 `pokeailday-pet.gif`가 있는지만 본다. 그래서 README에서 직접 지운 것과 GitHub에서 앱 설치를 지운 것은 **다음 자동 반영 때** 알 수 있다. 앱을 다시 켜지 않거나 자동 반영을 끈 사용자는 알 수 없다.
- 앱 설치를 지운 사용자는 `github_pet_setup_needed`(`trigger = 자동`)로 남고, `githubPetStatus`는 바뀌지 않는다.
- 프로필 방문자 수는 재지 않는다.

## 분석 방법(Mixpanel)

리포트는 `eventSchemaVersion ≥ 7`, `traffic_type = production`으로 거른다.

| 질문 | 리포트 | 설정 |
| --- | --- | --- |
| 몇 명이 쓰나 | Insights | `startup_result`, 고유 사용자, 최근 7일, `githubPetStatus`로 분해 |
| 어디서 그만두나 | Funnel | `pet_menu_used`(`item = GitHub 프로필 펫`) → `github_pet_connect_started` → `github_pet_connected` → `github_pet_published`, 전환 기간 1일 |
| 연결은 왜 막히나 | Insights | `github_pet_connect_failed`를 `connectFailure`로, `github_pet_setup_needed`(`trigger = 직접`)를 `setupNeed`로 분해 |
| 얼마나 떠나나 | Funnel | `github_pet_published`(`newlyShown = true`) → `github_pet_removed` 또는 `github_pet_disconnected`, 전환 기간 30일 |
| 왜 떠나나 | Insights | `github_pet_removed`를 `removedFrom`으로, `github_pet_disconnected`를 `disconnectReason`으로 분해 |
| 앱을 더 오래 쓰나 | Retention | A `startup_result`, B `meaningful_action`, 사용자 속성 `githubPetStatus`로 분해. 상관일 뿐 원인은 아니다 |

다음 행동의 예:

- 화면은 열지만 연결을 시작하지 않는다 → 첫 화면의 미리보기와 설명을 고친다.
- 시작하고 승인하지 않는다 → 코드 입력 안내를 고친다.
- 승인하고 `GitHub 앱 설치 필요`에서 멈춘다 → 설치 안내를 고친다.
- `README에서 직접 삭제`가 많다 → 크기, 위치, 모양을 살핀다.
- `인증 만료·취소`가 많다 → 다시 연결하라는 안내를 더 잘 보이게 한다.

## 검증

- `GitHubPetCoordinatorTests`: 사용 → 자동 반영 끄기 → 제거 → 해제의 이벤트, 속성, 상태. README에서 직접 삭제는 한 번만. 실패는 재시도가 끝난 뒤 한 번. 앱 설치 삭제, 인증 만료, 다른 Mac 연결.
- `GitHubPetPublisherTests`: 자동 반영이 README에서 빠진 펫을 알아챈다.
- `AnalyticsRuntimeTests`, `AnalyticsValueLabelTests`: 모든 이벤트의 `githubPetStatus`, 한글 값.
- 남은 확인: 실제 GitHub 계정으로 연결 시작·승인·실패 이벤트, 운영 Mixpanel 수신, Lexicon 한글 표시 이름.
