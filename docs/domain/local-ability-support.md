# 로컬 특성 지원 현황

2026-11-06. 관동 HGSS 카탈로그 75종 모두 로컬 지원 경로에 연결했다(픽업은 2026-12-01부터 중지). 2026-12-17 성도 종의 특성 14종을 더해 카탈로그 89종을 모두 지원한다(근거와 원작과의 차이는 [성도 2단계 계획](../plans/2026-12-17-johto-stage2-foundation.md#task-6-특성-14개)). 단일 배틀 기준이며 전체 세대·더블배틀 동등성을 뜻하지 않는다.

- 피뢰침은 HGSS 단일 배틀에서 전기 무효/특공 상승이 없다. 더블배틀의 대상 끌기는 대상 모델이 추가될 때 필요하다.
- 악취/발광은 로컬 활동 기반 조우 진행량을 각각 0.5/2배로 조절한다. 정전기와 자력은 파티 첫 칸이 기절해도 적용된다. 두 특성은 해금된 등급 안에서 해당 타입을 우선한다. 전기 초희귀가 해금되면 정전기 강도를 등급별로 조절해 전기 타입 기본 확률과 [초희귀 상한](battle/kanto-gyms-and-encounters.md#로컬-초희귀-포켓몬)을 함께 지킨다. 원작 걷기 확률과 동일하다는 뜻은 아니다.
- 픽업은 특성으로 남지만 배틀 뒤 도구를 줍지 않는다(2026-12-01 중지; 가방 도구 종류가 늘면 다시 검토한다). 이미 주워서 지닌 도구는 그대로 둔다. [명세](../specs/2026-12-01-turn-off-pickup.md).
- 성별은 종별 비율과 저장된 개체 UUID로 일관되게 결정한다. 기존 개체의 UUID·성격·개체값을 바꾸지 않는다.
- 트레이스는 BattleState의 복사 특성 ID로만 지속하며 소유 특성은 보존한다.
- 먹보는 HP 1/4에 먹는 열매에만 영향을 주는데, 앱에는 그런 열매가 없어서 지금은 효과가 보이지 않는다.

| 특성 | 식별자 | 상태 |
| --- | --- | --- |
| 악취 | stench | 로컬 지원 |
| 전투무장 | battle-armor | 로컬 지원 |
| 옹골참 | sturdy | 로컬 지원 |
| 습기 | damp | 로컬 지원 |
| 유연 | limber | 로컬 지원 |
| 모래숨기 | sand-veil | 로컬 지원 |
| 정전기 | static | 로컬 지원 |
| 축전 | volt-absorb | 로컬 지원 |
| 저수 | water-absorb | 로컬 지원 |
| 둔감 | oblivious | 로컬 지원 |
| 날씨부정 | cloud-nine | 로컬 지원 |
| 복안 | compound-eyes | 로컬 지원 |
| 불면 | insomnia | 로컬 지원 |
| 면역 | immunity | 로컬 지원 |
| 타오르는불꽃 | flash-fire | 로컬 지원 |
| 인분 | shield-dust | 로컬 지원 |
| 마이페이스 | own-tempo | 로컬 지원 |
| 위협 | intimidate | 로컬 지원 |
| 부유 | levitate | 로컬 지원 |
| 포자 | effect-spore | 로컬 지원 |
| 싱크로 | synchronize | 로컬 지원 |
| 클리어바디 | clear-body | 로컬 지원 |
| 자연회복 | natural-cure | 로컬 지원 |
| 피뢰침 | lightning-rod | 로컬 지원 |
| 하늘의은총 | serene-grace | 로컬 지원 |
| 쓱쓱 | swift-swim | 로컬 지원 |
| 엽록소 | chlorophyll | 로컬 지원 |
| 발광 | illuminate | 로컬 지원 |
| 트레이스 | trace | 로컬 지원 |
| 독가시 | poison-point | 로컬 지원 |
| 정신력 | inner-focus | 로컬 지원 |
| 수의베일 | water-veil | 로컬 지원 |
| 자력 | magnet-pull | 로컬 지원 |
| 방음 | soundproof | 로컬 지원 |
| 프레셔 | pressure | 로컬 지원 |
| 두꺼운지방 | thick-fat | 로컬 지원 |
| 일찍기상 | early-bird | 로컬 지원 |
| 불꽃몸 | flame-body | 로컬 지원 |
| 도주 | run-away | 로컬 지원 |
| 날카로운눈 | keen-eye | 로컬 지원 |
| 괴력집게 | hyper-cutter | 로컬 지원 |
| 픽업 | pickup | 중지(도구를 줍지 않음) |
| 헤롱헤롱바디 | cute-charm | 로컬 지원 |
| 점착 | sticky-hold | 로컬 지원 |
| 탈피 | shed-skin | 로컬 지원 |
| 근성 | guts | 로컬 지원 |
| 해감액 | liquid-ooze | 로컬 지원 |
| 심록 | overgrow | 로컬 지원 |
| 맹화 | blaze | 로컬 지원 |
| 급류 | torrent | 로컬 지원 |
| 벌레의알림 | swarm | 로컬 지원 |
| 돌머리 | rock-head | 로컬 지원 |
| 개미지옥 | arena-trap | 로컬 지원 |
| 의기양양 | vital-spirit | 로컬 지원 |
| 조가비갑옷 | shell-armor | 로컬 지원 |
| 갈지자걸음 | tangled-feet | 로컬 지원 |
| 투쟁심 | rivalry | 로컬 지원 |
| 분노의경혈 | anger-point | 로컬 지원 |
| 건조피부 | dry-skin | 로컬 지원 |
| 다운로드 | download | 로컬 지원 |
| 철주먹 | iron-fist | 로컬 지원 |
| 적응력 | adaptability | 로컬 지원 |
| 스킬링크 | skill-link | 로컬 지원 |
| 촉촉바디 | hydration | 로컬 지원 |
| 스나이퍼 | sniper | 로컬 지원 |
| 매직가드 | magic-guard | 로컬 지원 |
| 노가드 | no-guard | 로컬 지원 |
| 테크니션 | technician | 로컬 지원 |
| 리프가드 | leaf-guard | 로컬 지원 |
| 틀깨기 | mold-breaker | 로컬 지원 |
| 예지몽 | forewarn | 로컬 지원 |
| 색안경 | tinted-lens | 로컬 지원 |
| 필터 | filter | 로컬 지원 |
| 배짱 | scrappy | 로컬 지원 |
| 이판사판 | reckless | 로컬 지원 |
| 가속 | speed-boost | 로컬 지원 |
| 흡반 | suction-cups | 로컬 지원 |
| 그림자밟기 | shadow-tag | 로컬 지원 |
| 천하장사 | huge-power | 로컬 지원 |
| 마그마의무장 | magma-armor | 로컬 지원 |
| 모래날림 | sand-stream | 로컬 지원 |
| 의욕 | hustle | 로컬 지원 |
| 불굴의마음 | steadfast | 로컬 지원 |
| 눈숨기 | snow-cloak | 로컬 지원 |
| 먹보 | gluttony | 로컬 지원 |
| 선파워 | solar-power | 로컬 지원 |
| 속보 | quick-feet | 로컬 지원 |
| 대운 | super-luck | 로컬 지원 |
| 통찰 | frisk | 로컬 지원 |
