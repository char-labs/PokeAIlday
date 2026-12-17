import Foundation
import Testing
@testable import PetDomain

struct LearningTextTests {
    @Test func allDisplayNamesUseTheCorrectNominative() {
        // Explicit Korean fixture, independent of the particle implementation.
        let expected = """
        이상해씨가 이상해풀이 이상해꽃이 파이리가 리자드가 리자몽이 꼬부기가 어니부기가 거북왕이 캐터피가 단데기가 버터플이 뿔충이가 딱충이가 독침붕이 구구가 피죤이 피죤투가 꼬렛이 레트라가 깨비참이 깨비드릴조가 아보가 아보크가 피카츄가 라이츄가 모래두지가 고지가 니드런♀이 니드리나가 니드퀸이 니드런♂이 니드리노가 니드킹이 삐삐가 픽시가 식스테일이 나인테일이 푸린이 푸크린이 주뱃이 골뱃이 뚜벅쵸가 냄새꼬가 라플레시아가 파라스가 파라섹트가 콘팡이 도나리가 디그다가 닥트리오가 나옹이 페르시온이 고라파덕이 골덕이 망키가 성원숭이 가디가 윈디가 발챙이가 슈륙챙이가 강챙이가 캐이시가 윤겔라가 후딘이 알통몬이 근육몬이 괴력몬이 모다피가 우츠동이 우츠보트가 왕눈해가 독파리가 꼬마돌이 데구리가 딱구리가 포니타가 날쌩마가 야돈이 야도란이 코일이 레어코일이 파오리가 두두가 두트리오가 쥬쥬가 쥬레곤이 질퍽이가 질뻐기가 셀러가 파르셀이 고오스가 고우스트가 팬텀이 롱스톤이 슬리프가 슬리퍼가 크랩이 킹크랩이 찌리리공이 붐볼이 아라리가 나시가 탕구리가 텅구리가 시라소몬이 홍수몬이 내루미가 또가스가 또도가스가 뿔카노가 코뿌리가 럭키가 덩쿠리가 캥카가 쏘드라가 시드라가 콘치가 왕콘치가 별가사리가 아쿠스타가 마임맨이 스라크가 루주라가 에레브가 마그마가 쁘사이저가 켄타로스가 잉어킹이 갸라도스가 라프라스가 메타몽이 이브이가 샤미드가 쥬피썬더가 부스터가 폴리곤이 암나이트가 암스타가 투구가 투구푸스가 프테라가 잠만보가 프리져가 썬더가 파이어가 미뇽이 신뇽이 망나뇽이 뮤츠가 뮤가
        치코리타가 베이리프가 메가니움이 브케인이 마그케인이 블레이범이 리아코가 엘리게이가 장크로다일이 꼬리선이 다꼬리가 부우부가 야부엉이 레디바가 레디안이 페이검이 아리아도스가 크로뱃이 초라기가 랜턴이 피츄가 삐가 푸푸린이 토게피가 토게틱이 네이티가 네이티오가 메리프가 보송송이 전룡이 아르코가 마릴이 마릴리가 꼬지모가 왕구리가 통통코가 두코가 솜솜코가 에이팜이 해너츠가 해루미가 왕자리가 우파가 누오가 에브이가 블래키가 니로우가 야도킹이 무우마가 안농이 마자용이 키링키가 피콘이 쏘콘이 노고치가 글라이거가 강철톤이 블루가 그랑블루가 침바루가 핫삼이 단단지가 헤라크로스가 포푸니가 깜지곰이 링곰이 마그마그가 마그카르고가 꾸꾸리가 메꾸리가 코산호가 총어가 대포무노가 딜리버드가 만타인이 무장조가 델빌이 헬가가 킹드라가 코코리가 코리갑이 폴리곤2가 노라키가 루브도가 배루키가 카포에라가 뽀뽀라가 에레키드가 마그비가 밀탱크가 해피너스가 라이코가 앤테이가 스이쿤이 애버라스가 데기라스가 마기라스가 루기아가 칠색조가 세레비가
        """.split(whereSeparator: \.isWhitespace).map(String.init)
        #expect(expected.count == 251)
        #expect(KantoSpecies.catalog.map { LearningText.nominative(PokemonDisplayName.name(for: $0.name)) } == expected)
    }

    @Test func allParticlePairsAndRieulDirectionException() {
        #expect(LearningText.subject("구구") == "구구는")
        #expect(LearningText.object("구구") == "구구를")
        #expect(LearningText.comitative("구구") == "구구와")
        #expect(LearningText.direction("구구") == "구구로")
        #expect(LearningText.subject("리자몽") == "리자몽은")
        #expect(LearningText.object("리자몽") == "리자몽을")
        #expect(LearningText.comitative("리자몽") == "리자몽과")
        #expect(LearningText.direction("리자몽") == "리자몽으로")
        #expect(LearningText.direction("코일") == "코일로")
        #expect(LearningText.direction("꼬렛") == "꼬렛으로")
        #expect(LearningText.object("상처약") == "상처약을")
        #expect(LearningText.object("PP에이드") == "PP에이드를")
        #expect(LearningText.comitative("이슬") == "이슬과")
        #expect(LearningText.nominative("마티스") == "마티스가")
    }

    @Test func genderSuffixesNormalizationAndNumericNames() {
        #expect(LearningText.nominative("니드런♀") == "니드런♀이")
        #expect(LearningText.nominative("니드런♂") == "니드런♂이")
        let decomposed = "코일".decomposedStringWithCanonicalMapping
        #expect(LearningText.direction(decomposed) == decomposed + "로")
        let expected = ["0이", "1이", "2가", "3이", "4가", "5가", "6이", "7이", "8이", "9가"]
        #expect((0...9).map { LearningText.nominative(String($0)) } == expected)
        #expect(LearningText.nominative("폴리곤2") == "폴리곤2가")
        #expect(LearningText.nominative("HP") == "HP가")
        #expect(LearningText.object("PP") == "PP를")
        #expect(LearningText.direction("URL") == "URL로")
        #expect(LearningText.nominative("") == "")
    }

    @Test func sleepingPokemonUsesLocalizedParticleInBattleLog() {
        var pet = GamePokemon(species: "Pidgey", level: 5)
        pet.status = .sleep
        var conditions = ["sleep": 3], random = LocalBattleRandom(state: 1), logs: [String] = []
        #expect(!LocalMoveEffects.canAct(&pet, conditions: &conditions, random: &random, logs: &logs))
        #expect(logs == ["구구는 잠들어 있다!"])
    }
}
