# Change spec: 낮은 창은 펫 발판에서 뺀다

Status: Implemented — 2026-11-27 사용자 승인("낮은 창은 발판에서 빼는 걸로 진행해줘").
Owner: char-yb
Current contracts: [macOS 조작](../guides/macos-controls.md#창-위치와-크기), [창 위 걷기](2026-11-22-desktop-pet-walking.md)

## 배경

- 펫은 화면에 올라온 일반 창(layer 0)의 윗변을 모두 발판으로 쓴다.
- 2026-11-27 사용자 화면에서 제목 없는 Chrome 창(높이 47pt, 폭 1512pt)이 내용 없이 터미널 위에 떠 있었다. 펫은 이 창 윗변에 서서 터미널 한가운데에 멈춘 것처럼 보였다.

## 변경과 수용 기준

1. 높이가 60pt 이하인 창은 발판으로 쓰지 않는다. 그 창 위에 착지하거나 걷지 않고, 그 아래 창이나 화면 바닥까지 떨어진다.
2. 같은 창은 다른 창을 가리는 창으로도 세지 않는다.
3. 60pt보다 높은 창은 지금처럼 발판이 된다.

## 하지 않는 것과 한계

- 화면에 실제로 보이는지는 확인하지 않는다(화면 기록 권한이 필요하다). 60pt보다 높은 투명 창은 여전히 발판이 된다.
- 60pt 이하의 보이는 얇은 창(툴바 띠 등) 위도 더 이상 걷지 않는다.

## Evidence

- `WindowEdgeWalk.isFoothold`, `FloatingPetPanelTests.lowStripsAreNotFootholds`.
