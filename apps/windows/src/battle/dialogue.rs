//! macOS `JohtoDialogue.swift` (spec docs/specs/2026-12-17-johto-dialogue.md): what the Johto Gym Leaders, the
//! Elite Four, Lance and Silver say. Korean is the approved script; English comes from the macOS
//! `localization-en.json`. One string per two-line dialogue page. Generated from the Swift file; keep in step.

use super::Cx;
use super::johto::{JohtoBoss, JohtoGymBadge};

/// `TrainerScript`.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct TrainerScript {
    /// Field dialogue before the battle.
    pub opening: Vec<String>,
    /// `TRMSG_LAST_POKE`, once when the last Pokémon comes out.
    pub last: Vec<String>,
    /// `TRMSG_LAST_POKE_HALF`, once when that Pokémon is at half HP or less.
    pub half: Vec<String>,
    /// `TRMSG_LOSE`, after the win announcement.
    pub lose: Vec<String>,
    /// Field dialogue after the battle; a Gym Leader then hands over the Badge.
    pub reaction: Vec<String>,
    /// `TRMSG_WIN`, when the player loses. Silver only.
    pub win: Vec<String>,
    /// Reaction pages that hand over the Badge; a rematch leaves them out.
    pub badge_pages: Vec<usize>,
}

/// `JohtoGymBadge.script(player:)`.
pub fn gym_script(cx: &Cx, badge: JohtoGymBadge, name: &str) -> TrainerScript {
    let t = |s: &str| cx.t(s, &[("name", name)]);
    match badge {
        JohtoGymBadge::Zephyr => TrainerScript {
            opening: vec![
                t("비상: 나는 비상\n도라지시티 체육관의 관장이다!"),
                t("비행타입의 날개 따위\n전기로 꺾으면 그만이라고..."),
                t("사람들은 쉽게 말하지만\n새포켓몬을 얕보지 마!"),
                t("하늘을 화려하게 나는\n새포켓몬의 진짜 힘을 보여 주지!"),
            ],
            last: vec![t("드디어 바람이\n우리 편이 됐어!")],
            half: vec![t("우리는 아직\n날 수 있어!")],
            lose: vec![t("알겠어...\n깨끗이 물러나지")],
            reaction: vec![
                t("비상: ...분하다!\n아버지가 아끼시던 새포켓몬이..."),
                t("하지만 진 건 진 거야\n좋아! 윙배지를 가져가!"),
                t("나는 더 단련해서\n최고의 새 조련사가 되겠어!"),
            ],
            badge_pages: vec![1],
            ..TrainerScript::default()
        },
        JohtoGymBadge::Hive => TrainerScript {
            opening: vec![
                t("호일: 나는 호일!\n벌레포켓몬이라면 지지 않아"),
                t("벌레포켓몬 연구로\n최고의 권위자가 될 몸이거든!"),
                t("그동안 연구한 성과를\n너에게 보여 줄게!"),
            ],
            last: vec![t("마지막 한 마리지만\n벌레포켓몬은 끈질기다고!")],
            half: vec![t("버텨 줘!\n조금만 더!")],
            lose: vec![t("아아\n여기까지인가...")],
            reaction: vec![
                t("호일: 대단해!\n너 포켓몬을 정말 잘 아는구나!"),
                t("내 연구는 아직 멀었네\n좋아 인섹트배지를 가져가!"),
                t("벌레포켓몬은 심오해\n아직 모르는 게 잔뜩 있어!"),
            ],
            badge_pages: vec![1],
            ..TrainerScript::default()
        },
        JohtoGymBadge::Plain => TrainerScript {
            opening: vec![
                t("꼭두: 안녕! 나는 꼭두!"),
                t("관동의 배지를 다 모은 사람이\n바로 너지?"),
                t("다들 포켓몬을 하길래\n나도 시작해 봤는데"),
                t("포켓몬 완전 귀엽더라!\n배틀하러 왔지?"),
                t("미리 말해 두는데\n나 엄청 강해!"),
            ],
            last: vec![t("어 어라? 한 마리 남았어?\n그래도... 절대 안 질 거야!")],
            half: vec![t("너무해!\n나 불쌍하잖아!")],
            lose: vec![t("으으...")],
            reaction: vec![
                t("꼭두: 훌쩍...\n...으아아아앙! 너무해!"),
                t("그렇게까지 진심으로\n할 건 없잖아! 이 바보야!"),
                t("으아아앙!\n...훌쩍 ...심술쟁이!"),
                t("훌쩍... 뭐야?\n무슨 볼일인데? 아 배지?"),
                t("맞다 깜빡했네\n자 레귤러배지야"),
                t("아 실컷 울었더니 개운해!\n또 놀러 와! 바이바이!"),
            ],
            badge_pages: vec![3, 4],
            ..TrainerScript::default()
        },
        JohtoGymBadge::Fog => TrainerScript {
            opening: vec![
                t("유빈: 잘 와 주었어"),
                t("이곳 인주시티에서는 예부터\n포켓몬을 신성하게 받들어 왔지"),
                t("진정한 실력을 가진 트레이너 앞에\n무지개색 포켓몬이 내려온다..."),
                t("나는 그 전설을 믿고\n이곳에서 남몰래 수행해 왔어"),
                t("그 덕분에 남에게는\n보이지 않는 것이 보이게 됐지"),
                t("내 눈에는 그 포켓몬을\n부르는 사람의 그림자가 보여"),
                t("나는 그게\n나 자신이라고 믿고 있어!"),
                t("그 경지에 오르기 위해\n너의 힘을 빌리겠어!"),
            ],
            last: vec![t("아니 아직 끝나지 않았어\n우리는 해낼 수 있어!")],
            half: vec![t("우리가 쌓아 온 수행은\n누구에게도 뒤지지 않아!")],
            lose: vec![t("어떻게 이런 일이...")],
            reaction: vec![
                t("유빈: 너와 나의 힘은\n그리 다르지 않을 텐데..."),
                t("너에게는 그 이상의\n무언가가 있는 것 같아..."),
                t("알겠어\n이 팬텀배지는 네 것이야"),
            ],
            badge_pages: vec![2],
            ..TrainerScript::default()
        },
        JohtoGymBadge::Storm => TrainerScript {
            opening: vec![
                t("사도: 으랴아아압!\n폭포가 머리를 때리는구나!"),
                t("뭐냐! 왜 말을 걸어서\n내 수행을 방해하는 거냐!"),
                t("말해 두겠는데 나는 강하다!\n매일 폭포를 맞으며 단련하니까!"),
                t("뭐라고?\n포켓몬이랑은 상관없다고?"),
                t("...... ...... ......\n그건 그렇군!"),
                t("...... ...... ......\n자 승부다!"),
            ],
            last: vec![t("우리는 아직\n지지 않았다!")],
            half: vec![t("아직...\n아직이다...")],
            lose: vec![t("우리가...\n졌다고...")],
            reaction: vec![
                t("사도: 으음... 내가 진 건가?\n이거 놀랍군!"),
                t("좋다! 너는 쇼크배지를\n가질 자격이 있다!"),
                t("와하하하!\n너와 싸워서 즐거웠다!"),
                t("하지만 진 건 진 거다!\n이제부터 하루 24시간 수행이다!"),
            ],
            badge_pages: vec![1],
            ..TrainerScript::default()
        },
        JohtoGymBadge::Mineral => TrainerScript {
            opening: vec![
                t("규리: 저...\n먼 곳까지 와 주셔서 고마워요"),
                t("다시 인사드릴게요\n저는 관장 규리예요"),
                t("사용하는 타입은...\n챙! 강철이에요!"),
                t("...강철타입을 아시나요?"),
                t("아주 단단하고 차갑고\n날카롭고... 정말 강해요!"),
                t("저...\n거짓말이 아니에요"),
            ],
            last: vec![t("잘 단련된 강철은\n이 정도로 녹슬지 않아요!")],
            half: vec![t("강철은 끝까지\n버텨 낼 거예요!")],
            lose: vec![t("훌륭해요...")],
            reaction: vec![
                t("규리: ...당신은 저보다\n기술도 마음씨도 뛰어나시네요"),
                t("포켓몬리그의 규칙에 따라\n이 스틸배지를 드릴게요"),
                t("저...\n뭐라고 말하면 좋을지..."),
                t("힘내세요..."),
            ],
            badge_pages: vec![1],
            ..TrainerScript::default()
        },
        JohtoGymBadge::Glacier => TrainerScript {
            opening: vec![
                t("류옹: 포켓몬도 사람도\n살다 보면 많은 일을 겪지"),
                t("나 또한 살면서\n많은 것을 보고 괴로워했다네"),
                t("인생의 선배로서\n그것을 보여 주도록 하지"),
                t("나는 자네가 태어나기 전부터\n포켓몬과 함께해 왔네"),
                t("그리 쉽게 지지는 않아"),
                t("겨울의 류옹이라 불리는\n나의 힘을 보여 주겠네!"),
            ],
            last: vec![t("흠...\n자네 제법이로군")],
            half: vec![
                t("버드나무는 부드러워서\n쉽게 부러지지 않는 법"),
                t("나는 아직\n포기하지 않았네"),
            ],
            lose: vec![t("흠...\n내 운도 다한 모양이군")],
            reaction: vec![
                t("류옹: 자네의 실력에 감탄했네"),
                t("그 굳은 의지라면\n어떤 어려움도 이겨 내겠지"),
                t("자네라면 이 아이스배지를\n가질 자격이 있네!"),
                t("눈과 얼음이 녹으면\n봄이 온다네"),
                t("자네와 포켓몬은 앞으로도\n오랜 세월을 함께하겠지"),
                t("그 시간을\n소중히 여기게나!"),
            ],
            badge_pages: vec![2],
            ..TrainerScript::default()
        },
        JohtoGymBadge::Rising => TrainerScript {
            opening: vec![
                t("이향: 내가 이향이야"),
                t("세계 제일의\n드래곤 조련사지!"),
                t("포켓몬리그의 사천왕과도\n대등하게 싸울 수 있어"),
                t("그래도 나와 싸우겠다고?"),
                t("...좋아 시작하자!"),
                t("관장으로서 상대가 누구든\n전력을 다하겠어!"),
            ],
            last: vec![t("한 마리 남았다고?\n진짜 승부는 지금부터야!")],
            half: vec![t("농담이지? 내가 이길 거야!\n그렇게 정해져 있다고!")],
            lose: vec![t("내가 졌다고?"), t("...믿을 수 없어\n뭔가 잘못된 거야...")],
            reaction: vec![
                t("이향: 난 인정 못 해!"),
                t("나한테 이겼다고 해서\n포켓몬리그에 통할 줄 알아?"),
                t("...... ...... ......"),
                t("...아 알고 있어!\n진 건 진 거니까..."),
                t("자 라이징배지야...\n빨리 받으라니까!"),
                t("이제부터 만날 상대는\n나보다 훨씬 만만치 않을 거야"),
                t("그래도 포기하면 안 돼!"),
                t("네가 포기하면\n너한테 진 내가 더 비참하잖아!"),
                t("...온 힘을 다하고 와!"),
            ],
            badge_pages: vec![4],
            ..TrainerScript::default()
        },
    }
}

/// `JohtoBoss.script(player:silverStage:champion:)`.
pub fn boss_script(
    cx: &Cx,
    boss: JohtoBoss,
    name: &str,
    silver_stage: usize,
    champion: bool,
) -> TrainerScript {
    let t = |s: &str| cx.t(s, &[("name", name)]);
    match boss {
        JohtoBoss::Will => TrainerScript {
            opening: vec![
                t("포켓몬리그에 잘 왔다!\n나는 일목이라고 한다"),
                t("온 세상을 돌며\n에스퍼포켓몬을 단련해 왔지"),
                t("그리고 마침내\n사천왕의 자리에 올랐다!"),
                t("나는 더 강해질 뿐\n진다는 건 있을 수 없다!"),
            ],
            last: vec![
                t("에스퍼는 마지막 한 마리라도\n포기하지 않는다"),
                t("그것이 우리의\n무서운 점이지!"),
            ],
            half: vec![t("힘이 다하는 순간까지\n우리의 가능성은 무한하다!")],
            lose: vec![t("이... 이럴 수가...\n믿을 수 없군...")],
            reaction: vec![
                t("졌다고 해도\n내가 갈 길은 변하지 않는다"),
                t("모든 트레이너의 정점에\n설 때까지 싸울 뿐이다!"),
                t("자 앞으로 나아가\n사천왕의 진짜 무서움을 맛봐라!"),
            ],
            ..TrainerScript::default()
        },
        JohtoBoss::Koga => TrainerScript {
            opening: vec![
                t("후하하하하!\n사천왕 독수가 바로 나다!"),
                t("체육관에서 만났을 때의\n내가 아니다!"),
                t("그림자에 사는 닌자의\n변화무쌍한 기술에 빠져 보아라!"),
                t("혼란 잠 그리고 독...\n내 술법의 먹이가 되어라!"),
                t("후하하하하!\n포켓몬은 힘이 전부가 아니다"),
                t("곧 뼈저리게\n알게 될 것이다!"),
            ],
            last: vec![
                t("한 마리 남았다고?"),
                t("하하하! 처음부터\n이 녀석을 믿고 있었다!"),
            ],
            half: vec![t("크으으...")],
            lose: vec![t("크윽!\n훌륭한 실력이로다!")],
            reaction: vec![
                t("가진 기술을 모두 썼건만\n네게는 통하지 않았구나"),
                t("나도 기술을\n더 갈고닦아야겠군"),
                t("다음 상대에게 가서\n네 실력을 시험해 보아라!"),
            ],
            ..TrainerScript::default()
        },
        JohtoBoss::Bruno => TrainerScript {
            opening: vec![
                t("나는 사천왕 시바다!"),
                t("사람도 포켓몬도\n단련하면 끝없이 강해진다!"),
                t("우리는 그렇게 믿고\n극한까지 단련해 왔다!"),
                t("흠? 두려움이 없는\n좋은 눈을 하고 있군!"),
                t("준비됐나 {name}!"),
                t("우리의 압도적인 힘을\n견뎌 보아라! 우랴앗!"),
            ],
            last: vec![t("쓰러질 때까지\n온 힘을 다해 싸워라!")],
            half: vec![t("우리는 아직\n굳건히 서 있다!")],
            lose: vec![t("어째서냐!\n우리가 왜 졌단 말이냐!")],
            reaction: vec![t("패배한 내가\n할 말은 없다..."), t("다음 상대에게 가라!")],
            ..TrainerScript::default()
        },
        JohtoBoss::Karen => TrainerScript {
            opening: vec![
                t("나는 사천왕 카렌"),
                t("네가 {name}?\n후훗 재미있네"),
                t("나는 악타입 포켓몬을 사랑해"),
                t("이 거친 매력을\n네가 당해 낼 수 있을까?"),
                t("나를 즐겁게 해 줘\n그럼 시작할게"),
            ],
            last: vec![t("이 정도로는\n궁지에 몰린 것도 아니야!")],
            half: vec![t("여기까지 오다니\n평범한 트레이너는 아니구나")],
            lose: vec![t("어머 제법인걸\n그런 트레이너 마음에 들어")],
            reaction: vec![
                t("강한 포켓몬\n약한 포켓몬"),
                t("그런 건\n사람이 멋대로 정한 것일 뿐"),
                t("정말 강한 트레이너라면"),
                t("좋아하는 포켓몬으로\n이길 수 있게 노력해야지"),
                t("마음에 들었어\n소중한 게 뭔지 아는구나"),
                t("자 나아가렴\n챔피언이 기다리고 있어"),
            ],
            ..TrainerScript::default()
        },
        JohtoBoss::Lance => TrainerScript {
            opening: vec![
                t("목호: 기다리고 있었다\n{name}!"),
                t("너의 실력이라면\n언젠가 여기까지 올 줄 알았지"),
                t("이제 말은 필요 없다"),
                t("누가 더 강한지\n배틀로 정할 뿐이다!"),
                t("최강의 트레이너이자\n포켓몬리그의 챔피언"),
                t("드래곤 조련사 목호가\n너의 도전을 받아 주겠다!"),
            ],
            last: vec![t("좋아!\n이런 날이 올 줄은 몰랐군!")],
            half: vec![
                t("나는 무슨 일이 있어도\n포기하지 않는다"),
                t("너도 마찬가지겠지?"),
            ],
            lose: vec![
                t("...끝났군"),
                t("하지만 신기한 기분이다\n졌는데도 분하지가 않아"),
                t("오히려 기쁘군"),
                t("새로운 챔피언이 태어나는\n순간을 보았으니까!"),
            ],
            reaction: vec![
                t("...후우\n정말 강해졌구나 {name}"),
                t("네 포켓몬들이 너의 강하고\n올곧은 마음에 응답한 거다"),
                t("너는 앞으로도 포켓몬과 함께\n계속 강해질 것이다"),
            ],
            ..TrainerScript::default()
        },
        JohtoBoss::Silver => {
            let mut script = silver_script(cx, silver_stage, name);
            if silver_stage == 5 && champion {
                script.opening.splice(
                    1..=2,
                    [
                        t("챔피언이 됐다고\n우쭐해하지 마"),
                        t("그 자리는\n내가 가져갈 테니까"),
                    ],
                );
                if let Some(last) = script.reaction.last_mut() {
                    *last = t("다음 주에 다시 온다\n포켓몬이나 쉬게 해 둬!");
                }
            }
            script
        }
    }
}

/// Silver's lines for each badge stage of `silver_stage`.
fn silver_script(cx: &Cx, stage: usize, name: &str) -> TrainerScript {
    let t = |s: &str| cx.t(s, &[("name", name)]);
    match stage {
        0 => TrainerScript {
            opening: vec![
                t("실버: 나는 약한 녀석이 싫어"),
                t("포켓몬이든 트레이너든\n누구든 마찬가지야"),
                t("약한 주제에 몰려다니는\n녀석들도 꼴 보기 싫어"),
                t("내 앞을 막지 마\n막으면 너도 가만두지 않겠어!"),
            ],
            last: vec![t("흥 여기까지 오다니\n배짱 하나는 좋군")],
            half: vec![t("말도 안 돼\n내가 너 같은 약골에게 지다니!")],
            lose: vec![
                t("...흥!\n쓸모없는 포켓몬 같으니!"),
                t("잘 들어 네가 이긴 건\n내 포켓몬이 약해서야"),
            ],
            win: vec![t("...흥!\n역시 그럴 줄 알았어")],
            ..TrainerScript::default()
        },
        1 => TrainerScript {
            opening: vec![
                t("실버: ...... ......\n......뭐야 너였나"),
                t("전설의 포켓몬을 잡아서\n강한 척이라도 하려고?"),
                t("그건 꿈일 뿐이야"),
                t("최강의 트레이너가 될\n나에게나 어울리는 포켓몬이지!"),
            ],
            last: vec![t("약한 녀석도 궁지에 몰리면\n가끔은 반격을 하는군")],
            half: vec![t("내가 봐주고 있다는 걸\n모르겠어?")],
            lose: vec![
                t("...흥! 약한 녀석과는\n두 번 다시 싸우지 않겠어"),
                t("이건 그냥\n장난 같은 거니까!"),
            ],
            reaction: vec![
                t("실버: ...뭐 됐어"),
                t("어차피 너한테\n전설의 포켓몬은 무리야"),
            ],
            win: vec![
                t("...흥! 약한 녀석과는\n두 번 다시 싸우지 않겠어"),
                t("그런 데 쓸\n시간은 없으니까"),
            ],
            ..TrainerScript::default()
        },
        2 => TrainerScript {
            opening: vec![
                t("실버: ...... ......\n또 너냐"),
                t("드래곤포켓몬을 쓰는\n망토 두른 녀석을 알아?"),
                t("내 포켓몬으로는\n상대도 되지 않았어"),
                t("진 건 상관없어\n더 강해져서 이기면 되니까"),
                t("마음에 안 드는 건\n그 녀석이 한 말이야"),
                t("포켓몬을 향한 사랑과\n믿음이 부족하다고?"),
                t("...흥!\n너한테 화풀이를 해 주지!"),
            ],
            last: vec![t("이봐 이봐\n왜 그렇게 진지해?")],
            half: vec![t("말도 안 돼...")],
            lose: vec![
                t("...왜\n왜 지는 거지?"),
                t("강한 포켓몬만 모았어\n조금도 봐주지 않았다고"),
                t("그런데\n왜 이길 수 없는 거야..."),
            ],
            win: vec![
                t("흥 이게 내 진짜 실력이야\n약골 녀석"),
                t("언젠가 그 망토 녀석도\n짓밟아 주겠어"),
            ],
            ..TrainerScript::default()
        },
        3 => TrainerScript {
            opening: vec![
                t("실버: 기다려"),
                t("...포켓몬리그에\n도전할 생각이냐?"),
                t("여기까지 오면서\n제대로 된 트레이너는 있었어?"),
                t("하나같이\n근성 없는 녀석들뿐이었지!"),
                t("뭐 여기까지 온 걸 보면\n너는 다른 모양이지만"),
                t("하지만!\n네 여행은 여기서 끝이야!"),
                t("지금 여기서\n내가 널 쓰러뜨릴 테니까!"),
            ],
            last: vec![t("그렇군 운만으로\n여기까지 온 건 아닌 모양이네")],
            half: vec![t("흥!\n너무 강하잖아...")],
            lose: vec![
                t("...이길 수 없었어...\n전력을 다했는데..."),
                t("너에게 있고\n나에게 없는 것..."),
                t("그 드래곤 조련사가 한 말을\n이제 조금은 알 것 같아..."),
            ],
            reaction: vec![
                t("실버: ...... ......\n최강의 꿈은 버리지 않았어"),
                t("왜 이길 수 없는지 알아내서\n더 강해지겠어"),
                t("그때 다시 도전하지\n온 힘으로 널 쓰러뜨리겠어"),
                t("...흥!\n그때까지 잘하고 있어라"),
            ],
            win: vec![
                t("...흥! 역시 그랬어\n힘이 전부야"),
                t("다른 건\n아무래도 좋아"),
            ],
            ..TrainerScript::default()
        },
        4 => TrainerScript {
            opening: vec![
                t("실버: 여어 {name}\n너도 관동에 와 있었나"),
                t("이곳 트레이너 중엔\n강한 녀석도 꽤 있어서"),
                t("포켓몬을 단련하기에\n딱 좋아!"),
                t("{name}!\n네가 강한 건 알고 있어..."),
                t("하지만...\n도전하지 않고는 못 배기겠어!"),
            ],
            last: vec![t("그렇군 관동에\n뽐내러 온 건 아닌 모양이네")],
            half: vec![t("너도\n진심인 모양이군...")],
            lose: vec![t("흥!\n이번엔 어쩔 수 없지...")],
            reaction: vec![
                t("실버: 아직\n수행이 부족한 건가...?"),
                t("포켓몬들이 약해서\n답답하지만..."),
                t("싸울 때마다 조금씩\n나아지는 게 느껴져"),
                t("...... ...... ......\n쳇! 아직도 부족해!"),
                t("더 단련해야겠어\n잘 있어라 {name}!"),
            ],
            win: vec![t("음 내 포켓몬도\n꽤 하는군")],
            ..TrainerScript::default()
        },
        _ => TrainerScript {
            opening: vec![
                t("실버: 기다려"),
                t("이제부터\n포켓몬리그에 도전할 거냐?"),
                t("그건 포기하는 게 좋을걸"),
                t("몰라보게 단련된 내 포켓몬이\n널 쓰러뜨릴 테니까"),
                t("지금 여기서\n승부다!"),
            ],
            last: vec![t("뭐라고?!\n아직 한 마리 남았어!")],
            half: vec![t("벌써\n이겼다고 생각해?")],
            lose: vec![t("...... ...... ......\n그래 내가 졌다...")],
            reaction: vec![
                t("실버: ...이럴 수가...\n그렇게 단련했는데도..."),
                t("내... 내 포켓몬들을\n더 믿어야만 해..."),
                t("...신경 쓰지 마\n길을 막아서 미안했다"),
                t("챔피언과 싸우기 전에\n포켓몬을 쉬게 해 둬!"),
            ],
            win: vec![
                t("...... ...... ......\n후우..."),
                t("내 파트너들과 함께\n챔피언이 되겠어!"),
            ],
            ..TrainerScript::default()
        },
    }
}
