# Change spec: Windows 앱 — 근처 교환과 통신 대전

Status: Approved
Owner: char-yb
Approval: 2026-12-14 사용자 결정. 남은 항목을 진행하며 네트워크 방식을 묻자 "macOS와 같은 프로토콜"을, 교환 범위는 "Mac과도 교환"을, 통신 대전은 엔진을 바이트 단위로 맞춰야 한다는 설명 뒤 "Mac과도 대전 (엔진 동일화)"를 골랐다.
Current contract: [근처 Mac과 포켓몬 교환](2026-11-22-local-network-trade.md), [근처 통신 대전](2026-11-28-local-network-battle.md), [Windows 앱 — macOS 앱 UI 전부 옮기기](2026-12-12-windows-macos-ui-parity.md)
Related plan: [Windows macOS UI 이식 체크리스트](../plans/2026-12-12-windows-macos-ui-parity.md) "교환·통신 대전" 절

## Change and acceptance

라운지의 교환 코너와 대전 코너를 Windows에서 연다. 동작과 규칙은 macOS 계약 두 개와 같고, Windows↔Windows와 Windows↔Mac 모두 된다.

1. **같은 프로토콜.** 서비스 `_pokeailday-trade._tcp`·`_pokeailday-battle._tcp`, TXT(`id`, `name`, `look`, `v`), 4바이트 빅엔디언 길이 + JSON 메시지(최대 256 KiB), TCP keepalive(5초 뒤 2초 간격 3회), 연결 10초 제한, 한 번에 연결 하나(둘째 연결은 바쁨 응답 뒤 닫음)를 macOS `BonjourLink`와 같게 한다. 메시지 JSON은 Swift `Codable`이 만드는 모양(연관값 열거형의 `{"case":{"_0":…}}`, UUID 대문자 문자열)과 같아야 하며, macOS가 만든 메시지 견본으로 읽기·쓰기를 테스트한다.
2. **mDNS.** Windows 10 1809부터 있는 `DnsServiceRegister`·`DnsServiceBrowse`·`DnsServiceResolve`(dnsapi)를 `GetProcAddress`로 찾는다. 없으면(1809 미만) 두 코너는 "이 Windows에서는 쓸 수 없어요"를 보이고 열지 않는다. 처음 대기할 때 Windows 방화벽 허용 창이 뜰 수 있다(앱이 규칙을 직접 만들지 않는다). 허용하지 않으면 Mac이나 다른 PC가 먼저 신청한 연결은 들어오지 못하지만, 이 PC가 먼저 신청한 교환·대전은 된다(2026-12-14 VM에서 확인).
3. **교환.** 보내는 포켓몬은 macOS `GamePokemon` JSON으로 바꿔 보내고, 받은 포켓몬은 macOS `PokemonLegality`와 같은 규칙(도감으로 능력치·특성·기술·PP를 다시 만들기)으로 확인한 뒤 Windows 세이브 형식으로 바꾼다. 막는 조건, 확인 잠금, 저장함·되돌리기, 지난 교환 확인(`unsettled`/`outcome`), 차단 목록, 교환 진화, 커서 미리보기, 패널을 닫아도 이어지는 교환, 실패 대응 표와 문구는 macOS 계약 그대로다. 교환 연출은 `HGSSTradeSequence`를 옮긴다.
4. **통신 대전.** 두 앱이 같은 시드와 행동으로 같은 턴을 계산하고, 매 턴 macOS `LinkBattleDigest`(macOS 세이브 형식의 전투 상태 JSON의 SHA-256)를 비교한다. 따라서 Windows 전투 엔진의 난수 소비 순서·계산·상태 직렬화가 macOS와 바이트 단위로 같아야 한다. macOS 테스트에서 뽑은 견본(시드, 두 파티, 행동 → 턴별 digest)을 Windows 테스트가 그대로 재현해야 이 단계를 끝낸 것으로 본다. 재현하지 못하는 동안 Windows는 Mac 상대를 목록에 "업데이트가 필요해요"로 보이고 대전을 시작하지 않는다(교환은 된다).
5. **개인정보.** 상대에게 보내는 것은 macOS와 같다: 트레이너 카드의 이름·모습·ID, 교환·대전에 쓰는 포켓몬, 미리보기의 도감 번호. 서버·분석·기록 업로드는 없다.
6. **UI 스레드.** 광고·탐색·연결·읽기·쓰기는 작업 스레드가 하고 결과는 `PostMessageW`로만 알린다. 탐색(browse)은 교환·대전 화면이 열려 있을 때만 돈다. 쉬는 동안 타이머 0개 규칙을 지킨다(신청 답 대기 타이머는 신청이 있을 때만 켠다).
7. **macOS 0.4.2 근처 신청(2026-12-21 이식).** macOS 41f1aa14·fcd3adb2·517a75cc·db30d869·459af3b5·b87e88a0을 따른다.
   - 앱이 켜져 있는 동안 두 서비스의 대기(listener)와 광고는 계속 켜 두고, 탐색은 화면이 열려 있을 때만 한다. 화면 밖에서 온 신청은 트레이 풍선으로 알리고, 누르면 그 신청 화면이 열린다. 이미 답했거나 시간이 지난 신청을 누르면 "이미 처리했거나 시간이 지난 신청이에요."를 보인다. 답한 신청의 풍선은 지운다.
   - 화면 밖 신청은 답을 기다리다 시간이 지나면 취소를 보내고 "신청 시간이 지났어요."를 남긴다. 신청은 5초에 한 번, 같은 상대는 30초에 한 번만 받고, 그 사이 신청에는 `retryLater`로 답한다. 교환과 대전은 서로를 막는다(진행 중이면 `busy`). 차단한 상대에게는 `unavailable`로 답한다. 교환 신청은 `detailedReplies: true`를 보내고, 그렇게 보낸 상대에게만 `unavailable` 줄로 답한다(예전 앱에는 `decline`).
   - 답을 보낸 뒤 연결을 닫는다(`sendFinal`). 첫 줄을 10초 안에 보내지 않는 연결은 끊는다.
   - Windows 세션이 잠겨 있으면 목록에서 빠지고 신청을 받지 않는다(macOS의 잠긴 Mac).
   - 두 화면에 "차단 관리"를 둔다. 차단한 카드는 근처에 없어도 이름과 함께 보이고 풀 수 있다. 받은 신청에서 "차단"을 고르면 한 번 묻고 차단한다. 차단·해제 전에는 늘 묻는다. 목록이 가득 차면 기존 카드를 밀어내지 않는다.
   - **근처 통신 설정**(2026-12-21 사용자 결정 "macOS처럼", macOS `NearbyPreferences`·`refreshAdvertising`): [설정](2026-12-13-windows-settings.md)의 세 스위치를 처음에는 모두 켠다. "근처 트레이너에게 내 카드 표시"를 끄면 두 서비스의 광고가 사라져(mDNS 작별 알림) 다른 트레이너 목록에 나오지 않고, 오는 신청은 모두 `unavailable`(교환은 예전 앱에 `decline`)로 답한다. 대기(listener)는 남아 내가 목록을 보고 거는 신청은 그대로 할 수 있다. "교환 신청 받기"·"대전 신청 받기"를 끄면 그 서비스의 신청만 같은 답으로 거절한다. 끄는 순간 아직 답하지 않은 해당 신청도 같은 답으로 끝난다. 값은 세이브 `display`에 남고, 다음 실행에도 광고가 이 값을 따른다.
   - 이식하지 않은 것: 통신 메뉴의 "새 신청" 표시, 로비 목록의 ← → 페이지 넘기기(3명까지 보이고 나머지는 "외 N명"으로 센다).

## Non-goals

- 서버를 거치는 교환·대전, 암호화·페어링 코드(macOS에도 없다).
- 방화벽 규칙 자동 추가.

## Verification

- 메시지 견본 읽기·쓰기, `PokemonLegality`, 교환 세션·세이브 규칙, 대전 digest 견본을 macOS 테스트에서 옮긴 Rust 테스트로 확인한다.
- VM 두 대(또는 VM과 호스트 Mac)에서 실제로 찾고 교환·대전한다. UTM 공유 네트워크에서 mDNS가 오가지 않으면 그 한계를 적고 같은 PC의 루프백 연결로 대신 확인한다.
- 각 조각마다 `make windows-check`, VM 기능 점검, 소크를 돌린다.
- 근처 통신 설정: `nearby_settings_refuse_trade_requests`, `nearby_settings_decline_battle_requests`(꺼진 쪽·숨긴 카드는 `unavailable`, 끄는 순간 대기 중 신청 종료). 광고를 끄고 켜는 것은 Windows에서 실제로 확인하지 않았다.
- 2026-12-14 실제 macOS 앱(worktree Debug, 격리 홈)과 VM(Windows 11 ARM64) 사이에서 교환 한 번과 통신 대전 한 번을 끝까지 했고 두 쪽 세이브·기록이 맞았다. 대전 첫 시도에서 찾은 digest 불일치(`progression.remainingTokens` 누락)와 수정은 [UI 일치 계획](../plans/2026-12-12-windows-macos-ui-parity.md)의 T6에 적었다.
- 2026-12-28 1.0.0 후보(Windows 11 ARM64 VM)와 1.0.0 macOS Debug 앱(격리 홈) 사이에서 Windows가 먼저 신청한 교환과 통신 대전을 끝까지 했다. 양쪽 파티와 전적이 맞았다. Mac이 먼저 신청하는 방향은 확인하지 않았다. 기록: [1.0.0 Windows 후보 확인](../qa/2026-12-28-v1.0.0-windows-candidate.md).
