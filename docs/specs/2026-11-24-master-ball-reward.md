# 마지막 관장 보상과 포획

2026-11-24 사용자 요청으로 승인. 로컬 모험에서 비주기를 처음 이기면 기존 승리 대화와 보상 뒤에 비주기의 선물 대사와 “마스터볼을 얻었다!”를 표시한다. 배지와 같은 저장에서 마스터볼 한 개를 볼 포켓에 지급한다. 기존 관장 보상의 소급 지급 정책을 따른다.

- 가방의 마스터볼을 야생 포켓몬에게 던지면 한 개를 소비하고 반드시 포획한다. 기존 포획 대상과 보관 공간 검사는 적용한다.
- 가방 아이콘과 전투 셀 10장은 고정된 pret/pokeheartgold 원본에서 추출한다. 일반 모션에서 회전과 열림은 마스터볼 NANR의 셀 순서와 시간을 따른다. 가방에서 볼을 식별할 수 있고 전투에서 투척, 열림, 포획 완료가 이어진다.
- 기존 세이브도 진화의 돌 조건을 충족하면 첫 프렌들리숍 방문에서 구매 가능 안내를 한 번 받는다. 확인 이력은 로컬에서 유지한다.

검증 범위는 관장별 최초 승리와 저장 복원, 가방 사용과 확정 포획, 상점 재방문과 연출 자산이다.

## 원본 에셋 재현

Pillow가 설치된 Python으로 `python3 scripts/export-hgss-master-ball.py`를 실행하면 고정 커밋의 아이콘과 포획 셀, NANR 시퀀스를 `MasterBallArt/`에 다시 생성한다. 일반 모션의 회전·열림 셀은 `HGSSCaptureTimelineTests`에서 원본 시퀀스의 매 틱과 비교한다. 투척 궤적과 낙하는 앱의 기존 포획 타임라인을 따른다.

관장전 투척 대화는 [HGSS 한국판 메시지 197번 뱅크](https://github.com/abcboy101/poke-corpus/blob/1df697e384e7d3ef5994c011151e6820f9fd839e/corpus/HeartGoldSoulSilver/ko_msg.txt#L10730-L10731)의 859·860번과 [GetPokemon 태스크](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/battle/battle_command.c#L7059-L7088)의 순서를 따른다. 볼 소비는 야생전에서만 처리한다.
