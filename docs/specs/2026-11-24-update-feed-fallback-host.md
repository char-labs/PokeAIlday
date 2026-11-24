# Change spec: pokeailday.com이 막힌 사용자의 업데이트 예비 주소

Status: Implemented
Owner: char-yb
Approval: 2026-11-24 사용자 결정 — 일부 사용자 네트워크에서 `pokeailday.com`이 차단되고 `pokeailday.vercel.app`은 열린다는 보고를 받고, 추천 절충안 3개(앱 예비 주소, vercel.app 페이지 리디렉션 제거, 기존 사용자 직접 설치 안내)를 모두 넣기로 했다.
Current contracts: [앱 업데이트 운영](../operations/app-updates.md), [macOS 개인정보](../operations/macos-privacy.md), [웹 제품](../../apps/web/PRODUCT.md)

## Change and acceptance

1. 앱은 새 버전 확인 파일(`latest.json`)을 `pokeailday.com`에서 먼저 읽는다. 연결 실패, 200이 아닌 응답, JSON이 아닌 응답(회사망 차단 안내 페이지 등) 중 하나라도 나면 같은 경로를 `pokeailday.vercel.app`에서 한 번 더 읽는다. `.com`이 되는 사용자의 요청은 그대로다.
2. 예비 주소로 받았으면 다운로드 페이지와 업데이트 설치 피드(`appcast.xml`)도 예비 주소에서 연다. 예비 주소는 앱에 고정한 호스트(`PokeAIldayUpdateFallbackHost`) 하나뿐이고, 서명 피드·DMG 호스트(`github.com`)·서명 검증은 바뀌지 않는다.
3. 웹은 `pokeailday.vercel.app`의 `/`, `/en/`을 더 이상 `pokeailday.com`으로 리디렉션하지 않는다. 페이지의 canonical이 이미 `pokeailday.com`이라 검색 대표 주소는 그대로다.
4. v0.2.9 이하를 쓰는 차단 사용자는 앱 안에서 새 버전을 알 수 없으므로, GitHub 릴리스(`https://github.com/char-labs/PokeAIlday-downloads/releases/latest`)나 vercel.app 다운로드 페이지에서 한 번 직접 설치하도록 안내한다([앱 업데이트 운영](../operations/app-updates.md#pokeaildaycom이-막힌-사용자)).

Non-goals: 세 번째 예비 주소(GitHub 피드), 실패한 주소 기억, 사용자 설정.

## Constraints and open decisions

- vercel.app으로 들어온 방문자는 주소창에 vercel.app이 남는다(브랜드 주소 노출 감소). 앱이 여는 주소에만 쿼리를 붙여 리디렉션에서 빼는 방법은 업데이트 확인에 쿼리를 보내지 않는다는 개인정보 문서와 어긋나 쓰지 않았다.
- `.com`이 느리게 실패하면(최대 15초 타임아웃) 예비 주소 확인이 그만큼 늦는다. 확인은 백그라운드이고 결과는 15분 재사용된다.

## Evidence and completion

- Targeted checks: `StaticReleaseFeedTests`(연결 실패·차단 HTML 뒤 예비 주소, 예비 주소 없으면 실패, `.com` 성공 시 예비 요청 없음, appcast는 예비 주소에서 받은 경우에만 바뀜).
- Unresolved follow-ups: 실제 차단 네트워크에서의 확인, 웹 배포(`make web-deploy`) 후 vercel.app `/`가 200인지 확인.
