# 로컬 기술 실행 지원 전수 현황

`scripts/audit-local-move-support.py`로 생성. 총 371개 중 실행 가능 281개, 미구현 90개.
기존 215개에서 66개를 추가했다. 실행 가능은 로컬 구현 범위를 뜻하며 원작 모든 특성·지닌 도구·더블배틀 조합의 완전 동등성을 뜻하지 않는다.

원인: 가져오기 스크립트의 effectId 매핑에서 빠진 기술은 `unsupported`가 되었고, 서버 핸들러 일부도 Swift로 옮겨지지 않았다. 표시 플래그만 수정하지 않고 전투 처리와 상태 저장을 연결했다. 남은 항목은 실제 구현 전까지 사용 가능으로 표시하지 않는다.

| ID | 기술 | 핸들러 | 실행 | 사유 |
| --- | --- | --- | --- | --- |
| 1 | 막치기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 2 | 태권당수 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 3 | 연속뺨치기 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 4 | 연속펀치 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 5 | 메가톤펀치 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 6 | 고양이돈받기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 35) |
| 7 | 불꽃펀치 | damage | 가능 | 로컬 실행기 연결 (effect 5) |
| 8 | 냉동펀치 | damage | 가능 | 로컬 실행기 연결 (effect 6) |
| 9 | 번개펀치 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 10 | 할퀴기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 11 | 찝기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 12 | 가위자르기 | ohko | 가능 | 로컬 실행기 연결 (effect 39) |
| 13 | 칼바람 | two-turn | 가능 | 로컬 실행기 연결 (effect 40) |
| 14 | 칼춤 | stage | 가능 | 로컬 실행기 연결 (effect 51) |
| 16 | 바람일으키기 | damage | 가능 | 로컬 실행기 연결 (effect 150) |
| 17 | 날개치기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 18 | 날려버리기 | unsupported | 미구현 | 교대 대상 선택 또는 배틀 종료 흐름 필요 (effect 29) |
| 20 | 조이기 | trap | 가능 | 로컬 실행기 연결 (effect 43) |
| 21 | 힘껏치기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 22 | 덩굴채찍 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 23 | 짓밟기 | damage | 가능 | 로컬 실행기 연결 (effect 151) |
| 24 | 두번차기 | double | 가능 | 로컬 실행기 연결 (effect 45) |
| 25 | 메가톤킥 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 26 | 점프킥 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 46) |
| 27 | 돌려차기 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 28 | 모래뿌리기 | stage | 가능 | 로컬 실행기 연결 (effect 24) |
| 29 | 박치기 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 30 | 뿔찌르기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 31 | 마구찌르기 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 32 | 뿔드릴 | ohko | 가능 | 로컬 실행기 연결 (effect 39) |
| 33 | 몸통박치기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 34 | 누르기 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 35 | 김밥말이 | trap | 가능 | 로컬 실행기 연결 (effect 43) |
| 36 | 돌진 | damage | 가능 | 로컬 실행기 연결 (effect 49) |
| 37 | 난동부리기 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 28) |
| 38 | 이판사판태클 | damage | 가능 | 로컬 실행기 연결 (effect 199) |
| 39 | 꼬리흔들기 | stage | 가능 | 로컬 실행기 연결 (effect 20) |
| 40 | 독침 | damage | 가능 | 로컬 실행기 연결 (effect 3) |
| 41 | 더블니들 | double | 가능 | 로컬 실행기 연결 (effect 78) |
| 42 | 바늘미사일 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 43 | 째려보기 | stage | 가능 | 로컬 실행기 연결 (effect 20) |
| 44 | 물기 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 45 | 울음소리 | stage | 가능 | 로컬 실행기 연결 (effect 19) |
| 46 | 울부짖기 | unsupported | 미구현 | 교대 대상 선택 또는 배틀 종료 흐름 필요 (effect 29) |
| 47 | 노래하기 | ailment | 가능 | 로컬 실행기 연결 (effect 2) |
| 48 | 초음파 | ailment | 가능 | 로컬 실행기 연결 (effect 50) |
| 49 | 소닉붐 | fixed-20 | 가능 | 로컬 실행기 연결 (effect 131) |
| 50 | 사슬묶기 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 87) |
| 51 | 용해액 | damage | 가능 | 로컬 실행기 연결 (effect 73) |
| 52 | 불꽃세례 | damage | 가능 | 로컬 실행기 연결 (effect 5) |
| 53 | 화염방사 | damage | 가능 | 로컬 실행기 연결 (effect 5) |
| 54 | 흰안개 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 47) |
| 55 | 물대포 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 56 | 하이드로펌프 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 58 | 냉동빔 | damage | 가능 | 로컬 실행기 연결 (effect 6) |
| 59 | 눈보라 | damage | 가능 | 로컬 실행기 연결 (effect 261) |
| 60 | 환상빔 | damage | 가능 | 로컬 실행기 연결 (effect 77) |
| 61 | 거품광선 | damage | 가능 | 로컬 실행기 연결 (effect 71) |
| 62 | 오로라빔 | damage | 가능 | 로컬 실행기 연결 (effect 69) |
| 63 | 파괴광선 | recharge | 가능 | 로컬 실행기 연결 (effect 81) |
| 64 | 쪼기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 65 | 회전부리 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 66 | 지옥의바퀴 | damage | 가능 | 로컬 실행기 연결 (effect 49) |
| 67 | 안다리걸기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 197) |
| 68 | 카운터 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 90) |
| 69 | 지구던지기 | fixed-level | 가능 | 로컬 실행기 연결 (effect 88) |
| 71 | 흡수 | damage | 가능 | 로컬 실행기 연결 (effect 4) |
| 72 | 메가드레인 | damage | 가능 | 로컬 실행기 연결 (effect 4) |
| 73 | 씨뿌리기 | leech-seed | 가능 | 로컬 실행기 연결 (effect 85) |
| 74 | 성장 | stage | 가능 | 로컬 실행기 연결 (effect 14) |
| 75 | 잎날가르기 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 76 | 솔라빔 | two-turn | 가능 | 로컬 실행기 연결 (effect 152) |
| 77 | 독가루 | ailment | 가능 | 로컬 실행기 연결 (effect 67) |
| 78 | 저리가루 | ailment | 가능 | 로컬 실행기 연결 (effect 68) |
| 79 | 수면가루 | ailment | 가능 | 로컬 실행기 연결 (effect 2) |
| 80 | 꽃잎댄스 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 28) |
| 81 | 실뿜기 | stage | 가능 | 로컬 실행기 연결 (effect 21) |
| 82 | 용의분노 | fixed-40 | 가능 | 로컬 실행기 연결 (effect 42) |
| 83 | 회오리불꽃 | trap | 가능 | 로컬 실행기 연결 (effect 43) |
| 84 | 전기쇼크 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 85 | 10만볼트 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 86 | 전기자석파 | ailment | 가능 | 로컬 실행기 연결 (effect 68) |
| 87 | 번개 | damage | 가능 | 로컬 실행기 연결 (effect 153) |
| 88 | 돌떨구기 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 89 | 지진 | damage | 가능 | 로컬 실행기 연결 (effect 148) |
| 90 | 땅가르기 | ohko | 가능 | 로컬 실행기 연결 (effect 39) |
| 91 | 구멍파기 | two-turn | 가능 | 로컬 실행기 연결 (effect 257) |
| 93 | 염동력 | damage | 가능 | 로컬 실행기 연결 (effect 77) |
| 94 | 사이코키네시스 | damage | 가능 | 로컬 실행기 연결 (effect 73) |
| 95 | 최면술 | ailment | 가능 | 로컬 실행기 연결 (effect 2) |
| 96 | 요가포즈 | stage | 가능 | 로컬 실행기 연결 (effect 11) |
| 97 | 고속이동 | stage | 가능 | 로컬 실행기 연결 (effect 53) |
| 98 | 전광석화 | damage | 가능 | 로컬 실행기 연결 (effect 104) |
| 99 | 분노 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 82) |
| 100 | 순간이동 | escape | 미구현 | 교대 대상 선택 또는 배틀 종료 흐름 필요 (effect 154) |
| 101 | 나이트헤드 | fixed-level | 가능 | 로컬 실행기 연결 (effect 88) |
| 102 | 흉내내기 | unsupported | 미구현 | 임의 기술 실행 또는 기술/개체 복사 상태 필요 (effect 83) |
| 103 | 싫은소리 | stage | 가능 | 로컬 실행기 연결 (effect 60) |
| 104 | 그림자분신 | stage | 가능 | 로컬 실행기 연결 (effect 17) |
| 105 | HP회복 | heal | 가능 | 로컬 실행기 연결 (effect 33) |
| 106 | 단단해지기 | stage | 가능 | 로컬 실행기 연결 (effect 12) |
| 107 | 작아지기 | minimize | 가능 | 로컬 실행기 연결 (effect 109) |
| 108 | 연막 | stage | 가능 | 로컬 실행기 연결 (effect 24) |
| 109 | 이상한빛 | ailment | 가능 | 로컬 실행기 연결 (effect 50) |
| 110 | 껍질에숨기 | stage | 가능 | 로컬 실행기 연결 (effect 12) |
| 111 | 웅크리기 | stage | 가능 | 로컬 실행기 연결 (effect 157) |
| 112 | 배리어 | stage | 가능 | 로컬 실행기 연결 (effect 52) |
| 113 | 빛의장막 | light-screen | 가능 | 로컬 실행기 연결 (effect 36) |
| 114 | 흑안개 | reset-stages | 가능 | 로컬 실행기 연결 (effect 26) |
| 115 | 리플렉터 | reflect | 가능 | 로컬 실행기 연결 (effect 66) |
| 116 | 기충전 | focus-energy | 가능 | 로컬 실행기 연결 (effect 48) |
| 118 | 손가락흔들기 | unsupported | 미구현 | 임의 기술 실행 또는 기술/개체 복사 상태 필요 (effect 84) |
| 119 | 따라하기 | unsupported | 미구현 | 임의 기술 실행 또는 기술/개체 복사 상태 필요 (effect 10) |
| 120 | 자폭 | self-faint | 가능 | 로컬 실행기 연결 (effect 8) |
| 121 | 알폭탄 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 122 | 핥기 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 123 | 스모그 | damage | 가능 | 로컬 실행기 연결 (effect 3) |
| 124 | 오물공격 | damage | 가능 | 로컬 실행기 연결 (effect 3) |
| 125 | 뼈다귀치기 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 126 | 불대문자 | damage | 가능 | 로컬 실행기 연결 (effect 5) |
| 127 | 폭포오르기 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 128 | 껍질끼우기 | trap | 가능 | 로컬 실행기 연결 (effect 43) |
| 129 | 스피드스타 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 130 | 로켓박치기 | two-turn | 가능 | 로컬 실행기 연결 (effect 146) |
| 131 | 가시대포 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 132 | 휘감기 | damage | 가능 | 로컬 실행기 연결 (effect 71) |
| 133 | 망각술 | stage | 가능 | 로컬 실행기 연결 (effect 55) |
| 134 | 숟가락휘기 | stage | 가능 | 로컬 실행기 연결 (effect 24) |
| 135 | 알낳기 | heal | 가능 | 로컬 실행기 연결 (effect 33) |
| 136 | 무릎차기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 46) |
| 137 | 뱀눈초리 | ailment | 가능 | 로컬 실행기 연결 (effect 68) |
| 138 | 꿈먹기 | dream-eater | 가능 | 로컬 실행기 연결 (effect 9) |
| 139 | 독가스 | ailment | 가능 | 로컬 실행기 연결 (effect 67) |
| 140 | 구슬던지기 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 141 | 흡혈 | damage | 가능 | 로컬 실행기 연결 (effect 4) |
| 142 | 악마의키스 | ailment | 가능 | 로컬 실행기 연결 (effect 2) |
| 143 | 불새 | two-turn | 가능 | 로컬 실행기 연결 (effect 76) |
| 144 | 변신 | unsupported | 미구현 | 임의 기술 실행 또는 기술/개체 복사 상태 필요 (effect 58) |
| 145 | 거품 | damage | 가능 | 로컬 실행기 연결 (effect 71) |
| 146 | 잼잼펀치 | damage | 가능 | 로컬 실행기 연결 (effect 77) |
| 147 | 버섯포자 | ailment | 가능 | 로컬 실행기 연결 (effect 2) |
| 150 | 튀어오르기 | splash | 가능 | 로컬 실행기 연결 (effect 86) |
| 151 | 녹기 | stage | 가능 | 로컬 실행기 연결 (effect 52) |
| 152 | 집게해머 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 153 | 대폭발 | self-faint | 가능 | 로컬 실행기 연결 (effect 8) |
| 154 | 마구할퀴기 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 155 | 뼈다귀부메랑 | double | 가능 | 로컬 실행기 연결 (effect 45) |
| 156 | 잠자기 | rest | 가능 | 로컬 실행기 연결 (effect 38) |
| 157 | 스톤샤워 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 158 | 필살앞니 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 159 | 각지기 | stage | 가능 | 로컬 실행기 연결 (effect 11) |
| 160 | 텍스처 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 31) |
| 161 | 트라이어택 | tri-attack | 가능 | 로컬 실행기 연결 (effect 37) |
| 162 | 분노의앞니 | half-hp | 가능 | 로컬 실행기 연결 (effect 41) |
| 163 | 베어가르기 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 164 | 대타출동 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 80) |
| 165 | 발버둥 | struggle | 가능 | 로컬 실행기 연결 (effect 255) |
| 170 | 마음의눈 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 95) |
| 171 | 악몽 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 108) |
| 172 | 화염바퀴 | damage | 가능 | 로컬 실행기 연결 (effect 126) |
| 173 | 코골기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 93) |
| 174 | 저주 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 110) |
| 175 | 바둥바둥 | flail | 가능 | 로컬 실행기 연결 (effect 100) |
| 176 | 텍스처2 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 94) |
| 179 | 기사회생 | flail | 가능 | 로컬 실행기 연결 (effect 100) |
| 180 | 원한 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 101) |
| 181 | 눈싸라기 | damage | 가능 | 로컬 실행기 연결 (effect 6) |
| 182 | 방어 | protect | 가능 | 로컬 실행기 연결 (effect 112) |
| 183 | 마하펀치 | damage | 가능 | 로컬 실행기 연결 (effect 104) |
| 184 | 겁나는얼굴 | stage | 가능 | 로컬 실행기 연결 (effect 61) |
| 185 | 속여때리기 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 187 | 배북 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 143) |
| 188 | 오물폭탄 | damage | 가능 | 로컬 실행기 연결 (effect 3) |
| 189 | 진흙뿌리기 | damage | 가능 | 로컬 실행기 연결 (effect 74) |
| 191 | 압정뿌리기 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 113) |
| 192 | 전자포 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 193 | 꿰뚫어보기 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 114) |
| 194 | 길동무 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 99) |
| 195 | 멸망의노래 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 115) |
| 196 | 얼어붙은바람 | damage | 가능 | 로컬 실행기 연결 (effect 71) |
| 197 | 판별 | protect | 가능 | 로컬 실행기 연결 (effect 112) |
| 198 | 본러시 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 199 | 록온 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 95) |
| 200 | 역린 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 28) |
| 201 | 모래바람 | sandstorm | 가능 | 로컬 실행기 연결 (effect 116) |
| 202 | 기가드레인 | damage | 가능 | 로컬 실행기 연결 (effect 4) |
| 203 | 버티기 | endure | 가능 | 로컬 실행기 연결 (effect 117) |
| 205 | 구르기 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 118) |
| 206 | 칼등치기 | false-swipe | 가능 | 로컬 실행기 연결 (effect 102) |
| 207 | 뽐내기 | swagger | 가능 | 로컬 실행기 연결 (effect 119) |
| 209 | 스파크 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 210 | 연속자르기 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 120) |
| 212 | 검은눈빛 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 107) |
| 214 | 잠꼬대 | unsupported | 미구현 | 임의 기술 실행 또는 기술/개체 복사 상태 필요 (effect 98) |
| 219 | 신비의부적 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 125) |
| 222 | 매그니튜드 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 127) |
| 223 | 폭발펀치 | damage | 가능 | 로컬 실행기 연결 (effect 77) |
| 224 | 메가혼 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 225 | 용의숨결 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 226 | 배턴터치 | unsupported | 미구현 | 교대 대상 선택 또는 배틀 종료 흐름 필요 (effect 128) |
| 227 | 앙코르 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 91) |
| 228 | 따라가때리기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 129) |
| 229 | 고속스핀 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 130) |
| 230 | 달콤한향기 | stage | 가능 | 로컬 실행기 연결 (effect 25) |
| 231 | 아이언테일 | damage | 가능 | 로컬 실행기 연결 (effect 70) |
| 232 | 메탈클로 | damage | 가능 | 로컬 실행기 연결 (effect 140) |
| 233 | 받아던지기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 79) |
| 235 | 광합성 | heal | 가능 | 로컬 실행기 연결 (effect 133) |
| 236 | 달빛 | heal | 가능 | 로컬 실행기 연결 (effect 133) |
| 238 | 크로스촙 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 239 | 회오리 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 147) |
| 240 | 비바라기 | rain | 가능 | 로컬 실행기 연결 (effect 137) |
| 241 | 쾌청 | sun | 가능 | 로컬 실행기 연결 (effect 138) |
| 242 | 깨물어부수기 | damage | 가능 | 로컬 실행기 연결 (effect 70) |
| 243 | 미러코트 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 145) |
| 244 | 자기암시 | copy-stages | 가능 | 로컬 실행기 연결 (effect 144) |
| 245 | 신속 | damage | 가능 | 로컬 실행기 연결 (effect 104) |
| 246 | 원시의힘 | damage | 가능 | 로컬 실행기 연결 (effect 141) |
| 247 | 섀도볼 | damage | 가능 | 로컬 실행기 연결 (effect 73) |
| 248 | 미래예지 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 149) |
| 250 | 바다회오리 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 262) |
| 252 | 속이기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 159) |
| 253 | 소란피기 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 160) |
| 254 | 비축하기 | stockpile | 가능 | 로컬 실행기 연결 (effect 161) |
| 255 | 토해내기 | spit-up | 가능 | 로컬 실행기 연결 (effect 162) |
| 256 | 꿀꺽 | swallow | 가능 | 로컬 실행기 연결 (effect 163) |
| 257 | 열풍 | damage | 가능 | 로컬 실행기 연결 (effect 5) |
| 258 | 싸라기눈 | hail | 가능 | 로컬 실행기 연결 (effect 165) |
| 260 | 부추기기 | swagger | 가능 | 로컬 실행기 연결 (effect 167) |
| 261 | 도깨비불 | ailment | 가능 | 로컬 실행기 연결 (effect 168) |
| 262 | 추억의선물 | memento | 가능 | 로컬 실행기 연결 (effect 169) |
| 266 | 날따름 | unsupported | 미구현 | 더블배틀 대상 모델 필요 (effect 173) |
| 268 | 충전 | charge | 가능 | 로컬 실행기 연결 (effect 175) |
| 269 | 도발 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 176) |
| 270 | 도우미 | unsupported | 미구현 | 더블배틀 대상 모델 필요 (effect 177) |
| 271 | 트릭 | unsupported | 미구현 | 지닌 도구 및 소비 이력 모델 필요 (effect 178) |
| 272 | 역할 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 179) |
| 275 | 뿌리박기 | ingrain | 가능 | 로컬 실행기 연결 (effect 182) |
| 276 | 엄청난힘 | damage | 가능 | 로컬 실행기 연결 (effect 183) |
| 277 | 매직코트 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 184) |
| 278 | 리사이클 | unsupported | 미구현 | 지닌 도구 및 소비 이력 모델 필요 (effect 185) |
| 279 | 리벤지 | revenge | 가능 | 로컬 실행기 연결 (effect 186) |
| 280 | 깨뜨리다 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 187) |
| 281 | 하품 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 188) |
| 282 | 탁쳐서떨구기 | damage | 가능 | 로컬 실행기 연결 (effect 189) |
| 283 | 죽기살기 | endeavor | 가능 | 로컬 실행기 연결 (effect 190) |
| 286 | 봉인 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 193) |
| 287 | 리프레시 | refresh | 가능 | 로컬 실행기 연결 (effect 194) |
| 288 | 원념 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 195) |
| 291 | 다이빙 | two-turn | 가능 | 로컬 실행기 연결 (effect 256) |
| 293 | 보호색 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 214) |
| 297 | 깃털댄스 | stage | 가능 | 로컬 실행기 연결 (effect 59) |
| 299 | 블레이즈킥 | damage | 가능 | 로컬 실행기 연결 (effect 201) |
| 300 | 흙놀이 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 202) |
| 303 | 게으름피우기 | heal | 가능 | 로컬 실행기 연결 (effect 33) |
| 304 | 하이퍼보이스 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 305 | 맹독엄니 | damage | 가능 | 로컬 실행기 연결 (effect 203) |
| 306 | 브레이크클로 | damage | 가능 | 로컬 실행기 연결 (effect 70) |
| 309 | 코멧펀치 | damage | 가능 | 로컬 실행기 연결 (effect 140) |
| 310 | 놀래키기 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 312 | 아로마테라피 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 103) |
| 313 | 거짓울음 | stage | 가능 | 로컬 실행기 연결 (effect 63) |
| 314 | 에어커터 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 316 | 냄새구별 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 114) |
| 317 | 암석봉인 | damage | 가능 | 로컬 실행기 연결 (effect 71) |
| 318 | 은빛바람 | damage | 가능 | 로컬 실행기 연결 (effect 141) |
| 319 | 금속음 | stage | 가능 | 로컬 실행기 연결 (effect 63) |
| 321 | 간지르기 | stage | 가능 | 로컬 실행기 연결 (effect 206) |
| 322 | 코스믹파워 | stage | 가능 | 로컬 실행기 연결 (effect 207) |
| 324 | 시그널빔 | damage | 가능 | 로컬 실행기 연결 (effect 77) |
| 325 | 섀도펀치 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 326 | 신통력 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 327 | 스카이어퍼 | damage | 가능 | 로컬 실행기 연결 (effect 208) |
| 328 | 모래지옥 | trap | 가능 | 로컬 실행기 연결 (effect 43) |
| 329 | 절대영도 | ohko | 가능 | 로컬 실행기 연결 (effect 39) |
| 330 | 탁류 | damage | 가능 | 로컬 실행기 연결 (effect 74) |
| 331 | 씨기관총 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 332 | 제비반환 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 333 | 고드름침 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 334 | 철벽 | stage | 가능 | 로컬 실행기 연결 (effect 52) |
| 335 | 블록 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 107) |
| 337 | 드래곤클로 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 340 | 뛰어오르기 | two-turn | 가능 | 로컬 실행기 연결 (effect 264) |
| 341 | 머드샷 | damage | 가능 | 로컬 실행기 연결 (effect 71) |
| 343 | 탐내다 | damage | 가능 | 로컬 실행기 연결 (effect 106) |
| 345 | 매지컬리프 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 346 | 물놀이 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 211) |
| 347 | 명상 | stage | 가능 | 로컬 실행기 연결 (effect 212) |
| 348 | 리프블레이드 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 349 | 용의춤 | stage | 가능 | 로컬 실행기 연결 (effect 213) |
| 350 | 록블라스트 | multi | 가능 | 로컬 실행기 연결 (effect 30) |
| 351 | 전격파 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 352 | 물의파동 | damage | 가능 | 로컬 실행기 연결 (effect 77) |
| 355 | 날개쉬기 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 215) |
| 356 | 중력 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 216) |
| 357 | 미라클아이 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 217) |
| 358 | 잠깨움뺨치기 | wake-up-slap | 가능 | 로컬 실행기 연결 (effect 218) |
| 359 | 암해머 | damage | 가능 | 로컬 실행기 연결 (effect 219) |
| 360 | 자이로볼 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 220) |
| 361 | 치유소원 | unsupported | 미구현 | 교대 대상 선택 또는 배틀 종료 흐름 필요 (effect 221) |
| 362 | 소금물 | brine | 가능 | 로컬 실행기 연결 (effect 222) |
| 363 | 자연의은혜 | unsupported | 미구현 | 지닌 도구 및 소비 이력 모델 필요 (effect 223) |
| 364 | 페인트 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 224) |
| 365 | 쪼아대기 | unsupported | 미구현 | 지닌 도구 및 소비 이력 모델 필요 (effect 225) |
| 366 | 순풍 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 226) |
| 367 | 경혈찌르기 | unsupported | 미구현 | 위력·반격·명중·조건별 특수 처리 필요 (effect 227) |
| 370 | 인파이트 | damage | 가능 | 로컬 실행기 연결 (effect 230) |
| 371 | 보복 | payback | 가능 | 로컬 실행기 연결 (effect 231) |
| 372 | 승부굳히기 | unsupported | 미구현 | 해당 effectId 실행기 및 조건 검증 필요 (effect 232) |
| 374 | 내던지기 | unsupported | 미구현 | 지닌 도구 및 소비 이력 모델 필요 (effect 234) |
| 376 | 마지막수단 | trump-card | 가능 | 로컬 실행기 연결 (effect 236) |
| 378 | 쥐어짜기 | wring-out | 가능 | 로컬 실행기 연결 (effect 238) |
| 380 | 위액 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 240) |
| 381 | 주술 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 241) |
| 382 | 선취 | unsupported | 미구현 | 임의 기술 실행 또는 기술/개체 복사 상태 필요 (effect 242) |
| 383 | 흉내쟁이 | unsupported | 미구현 | 임의 기술 실행 또는 기술/개체 복사 상태 필요 (effect 243) |
| 384 | 파워스왑 | swap-offense | 가능 | 로컬 실행기 연결 (effect 244) |
| 385 | 가드스왑 | swap-defense | 가능 | 로컬 실행기 연결 (effect 245) |
| 386 | 혼내기 | punishment | 가능 | 로컬 실행기 연결 (effect 246) |
| 387 | 비장의무기 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 247) |
| 388 | 고민씨 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 248) |
| 389 | 기습 | unsupported | 미구현 | 장기 행동 잠금 및 행동 선택 규칙 필요 (effect 249) |
| 390 | 독압정 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 250) |
| 392 | 아쿠아링 | aqua-ring | 가능 | 로컬 실행기 연결 (effect 252) |
| 393 | 전자부유 | unsupported | 미구현 | 지속 상태/필드 조건 및 해제 규칙 필요 (effect 253) |
| 394 | 플레어드라이브 | damage | 가능 | 로컬 실행기 연결 (effect 254) |
| 396 | 파동탄 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 397 | 록커트 | stage | 가능 | 로컬 실행기 연결 (effect 53) |
| 398 | 독찌르기 | damage | 가능 | 로컬 실행기 연결 (effect 3) |
| 399 | 악의파동 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 400 | 깜짝베기 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 401 | 아쿠아테일 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 402 | 씨폭탄 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 403 | 에어슬래시 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 404 | 시저크로스 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 405 | 벌레의야단법석 | damage | 가능 | 로컬 실행기 연결 (effect 73) |
| 406 | 용의파동 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 407 | 드래곤다이브 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 408 | 파워젬 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 410 | 진공파 | damage | 가능 | 로컬 실행기 연결 (effect 104) |
| 414 | 대지의힘 | damage | 가능 | 로컬 실행기 연결 (effect 73) |
| 415 | 바꿔치기 | unsupported | 미구현 | 지닌 도구 및 소비 이력 모델 필요 (effect 178) |
| 416 | 기가임팩트 | recharge | 가능 | 로컬 실행기 연결 (effect 81) |
| 417 | 나쁜음모 | stage | 가능 | 로컬 실행기 연결 (effect 54) |
| 418 | 불릿펀치 | damage | 가능 | 로컬 실행기 연결 (effect 104) |
| 419 | 눈사태 | revenge | 가능 | 로컬 실행기 연결 (effect 186) |
| 420 | 얼음뭉치 | damage | 가능 | 로컬 실행기 연결 (effect 104) |
| 421 | 섀도클로 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 422 | 번개엄니 | damage | 가능 | 로컬 실행기 연결 (effect 276) |
| 423 | 얼음엄니 | damage | 가능 | 로컬 실행기 연결 (effect 275) |
| 424 | 불꽃엄니 | damage | 가능 | 로컬 실행기 연결 (effect 274) |
| 426 | 진흙폭탄 | damage | 가능 | 로컬 실행기 연결 (effect 74) |
| 427 | 사이코커터 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 428 | 사념의박치기 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 429 | 미러샷 | damage | 가능 | 로컬 실행기 연결 (effect 74) |
| 430 | 러스터캐논 | damage | 가능 | 로컬 실행기 연결 (effect 73) |
| 435 | 방전 | damage | 가능 | 로컬 실행기 연결 (effect 7) |
| 436 | 분연 | damage | 가능 | 로컬 실행기 연결 (effect 5) |
| 437 | 리프스톰 | damage | 가능 | 로컬 실행기 연결 (effect 205) |
| 438 | 파워휩 | damage | 가능 | 로컬 실행기 연결 (effect 1) |
| 440 | 크로스포이즌 | damage | 가능 | 로컬 실행기 연결 (effect 210) |
| 441 | 더스트슈트 | damage | 가능 | 로컬 실행기 연결 (effect 3) |
| 442 | 아이언헤드 | damage | 가능 | 로컬 실행기 연결 (effect 32) |
| 443 | 마그넷봄 | damage | 가능 | 로컬 실행기 연결 (effect 18) |
| 444 | 스톤에지 | damage | 가능 | 로컬 실행기 연결 (effect 44) |
| 445 | 유혹 | unsupported | 미구현 | 타입·특성·성별 변환 또는 필드 의존 판정 필요 (effect 266) |
| 450 | 벌레먹기 | unsupported | 미구현 | 지닌 도구 및 소비 이력 모델 필요 (effect 225) |
| 451 | 차지빔 | damage | 가능 | 로컬 실행기 연결 (effect 277) |
| 452 | 우드해머 | damage | 가능 | 로컬 실행기 연결 (effect 199) |
| 453 | 아쿠아제트 | damage | 가능 | 로컬 실행기 연결 (effect 104) |
| 458 | 더블어택 | double | 가능 | 로컬 실행기 연결 (effect 45) |
