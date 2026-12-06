import Foundation

/// Decides whether to show the bundled "what's new" notes once after the app version increases.
/// Only the last acknowledged version string is stored, locally.
public enum AppVersionNotice {
    public static let lastSeenVersionKey = "app-version-notice-last-seen-v1"
    /// Saves from before this notice existed were made by 0.1.0, which never recorded a version.
    static let untrackedVersion = "0.1.0"

    public enum Decision: Equatable, Sendable {
        case none
        /// Store `current` without showing anything (fresh install, or no notes for this version).
        case record
        case show([String])
    }

    public static func decide(current: String, lastSeen: String?, hasAdventure: Bool,
                              notes: (String) -> [String]? = notes(for:)) -> Decision {
        guard let baseline = lastSeen ?? (hasAdventure ? untrackedVersion : nil) else { return .record }
        guard isVersion(current, newerThan: baseline) else { return .none }
        guard let lines = notes(current), !lines.isEmpty else { return .record }
        return .show(lines)
    }

    /// Dotted numeric comparison; missing or non-numeric components count as 0.
    static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let left = components(lhs), right = components(rhs)
        for index in 0..<max(left.count, right.count) {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0) ?? 0 }
    }

    /// The Lounge TV's news (docs/specs/2026-12-01-lounge-interactions-and-news.md): the newest entry no later than
    /// `current`, nil before the first.
    public static func news(upTo current: String) -> [String]? {
        newsByVersion.filter { !isVersion($0.key, newerThan: current) }
            .max { isVersion($1.key, newerThan: $0.key) }?.value
    }

    /// What changed in each version, told as Pokémon-world news: no numbers, no app words. The tone follows HGSS's
    /// Pokégear radio shows (msg_0412–msg_0420): a catchphrase that names the show, a host who talks to the listener, "Ta-da!",
    /// and "Tune in next time". Add one with the notes
    /// when bumping `MARKETING_VERSION`.
    static var newsByVersion: [String: [String]] {
        [
            "0.3.6": [
                L10n.t("관동과 성도의 새 소식을 한자리에!\n포켓몬 뉴스 시간입니다!"),
                L10n.t("첫 소식은 갈색시티에서 전해 드립니다!\n마티스 관장을 처음 꺾은 트레이너에게는…"),
                L10n.t("짜잔! 학습장치를 준다고 하네요!\n지니게 하면 싸우지 않아도 쑥쑥 자란답니다!"),
                L10n.t("다음은 라운지 소식입니다!\n사람들에게 말을 걸어 보셨나요?"),
                L10n.t("상점과 PC가 어디 있는지는 물론,\n쏠쏠한 꿀팁까지 알려 준다고 합니다!"),
                L10n.t("다음 소식도 기대해 주세요!\n이상, 포켓몬 뉴스였습니다!"),
            ],
            "0.3.0": [
                L10n.t("포켓몬 뉴스 속보를\n전해 드리겠습니다!"),
                L10n.t("가까운 곳의 트레이너끼리\n배틀을 겨룰 수 있게 되었다고 합니다."),
                L10n.t("체육관 관장에게 도전하기 전에\n한 번 더 마음을 다잡게 되었다고 합니다."),
                L10n.t("진화한 포켓몬은 새 기술을\n곧바로 익힐 수 있게 되었다고 합니다."),
                L10n.t("가방 속 도구들도 한층\n선명해졌다고 합니다."),
                L10n.t("이상, 포켓몬 뉴스였습니다!"),
            ],
        ]
    }

    /// Localized notes per released version. Add an entry when bumping `MARKETING_VERSION`.
    public static func notes(for version: String) -> [String]? {
        switch version {
        case "0.1.1":
            [
                L10n.t("영어 화면과 언어 설정을 추가했어요."),
                L10n.t("게임 창을 옮기거나 크기를 바꿀 수 있고, ⌘+/⌘−로 포켓몬 크기를 조절할 수 있어요."),
                L10n.t("야생 포켓몬이 너무 자주 나오지 않도록 출현 기준을 높였어요."),
                L10n.t("포켓몬이 없을 때 가방이 바로 열리고, 빠르게 끌어도 펫 위치가 흔들리지 않아요."),
            ]
        case "0.1.7":
            [
                L10n.t("파티에서 포켓몬을 고르고 '순서 바꾸기'로 순서를 바꿀 수 있어요. 1번 칸으로 옮긴 포켓몬은 대표 펫이 돼요."),
                L10n.t("게임 창을 모든 가장자리에서 자연스럽게 크기 조절할 수 있고, 창 위치를 기억해요."),
                L10n.t("배틀 사이 대기 화면을 배틀과 같은 모습으로 바꿨어요."),
                L10n.t("포켓몬 상세 화면의 아래 버튼도 방향키로 고를 수 있어요."),
            ]
        case "0.1.8":
            [
                L10n.t("관장에게 이기면 배지를 받는 장면이 나오고, 관장 선택이나 메뉴로 바로 갈 수 있어요."),
                L10n.t("교대해서 이겼을 때 벤치 포켓몬은 원작처럼 경험치 문구만 나오고, 상태 창은 필드 포켓몬 그대로예요."),
            ]
        case "0.1.9":
            [
                L10n.t("PC 보관함이 생겼어요. 포켓몬을 맡기고, 꺼내고, 옮기고, 박스 이름과 배경을 바꿀 수 있어요."),
                L10n.t("포켓몬 상세 화면을 원작처럼 정보·능력·싸울 기술 화면으로 나누고, 특성 설명을 보여 줘요."),
                L10n.t("배틀에서 기술을 고를 때 마지막에 쓴 기술에 커서가 있어요."),
                L10n.t("앱을 켜기 전에 시작한 Claude 작업에도 펫이 움직여요."),
            ]
        case "0.1.10":
            [
                L10n.t("포켓몬에게 닉네임을 지어 줄 수 있어요. 원작의 이름 입력 화면에서 정해요."),
                L10n.t("레벨이 올라 진화할 수 있게 되면 원작 진화 장면이 바로 나와요."),
                L10n.t("펫 아래에 이름과 경험치가 보이고, ⌘Q로 앱을 끌 수 있어요."),
                L10n.t("야생 포켓몬 느낌표가 포켓몬 크기에 맞춰 가까이 떠요."),
            ]
        case "0.1.14":
            [
                L10n.t("상점 화면을 원작 터치스크린 그림으로 새로 그렸어요."),
                L10n.t("도구를 쓰는 동안에는 계속 춤추고, 권한이나 답을 기다리는 동안에는 펫이 쉬어요."),
                L10n.t("연속 공격의 타격 횟수를 알려 주고, 급소는 불리한 능력치 변화를 무시해요."),
                L10n.t("도망친 뒤 메인 메뉴로 돌아오고, 긴 별명도 배틀 화면에 다 보여요."),
            ]
        case "0.1.13":
            [
                L10n.t("앱을 어디에서 실행했든 업데이트 버튼 한 번으로 업데이트돼요."),
                L10n.t("설치 화면에 응용 프로그램 폴더 바로가기가 생겼어요."),
                L10n.t("배지 화면의 다음 관장이 더 크게 보이고, 걸린 배지가 함께 보여요."),
            ]
        case "0.1.12":
            [
                L10n.t("야생 포켓몬 알림이 전달되지 못했을 때 다시 보내요."),
                L10n.t("펫을 빠르게 눌러도 메뉴가 한 번씩 정확히 열리고 닫혀요."),
                L10n.t("포켓몬 정보에서 위·아래 방향키로 파티의 다른 포켓몬을 볼 수 있어요."),
                L10n.t("파티·PC 화면의 여백과 손가락 위치를 다듬었어요."),
            ]
        case "0.1.11":
            [
                L10n.t("파티에서 포켓몬을 고르고 '대표 펫으로'를 누르면 순서를 바꾸지 않고 대표 펫을 정할 수 있어요."),
            ]
        case "0.3.6":
            [
                L10n.t("마티스를 처음 이기면 학습장치를 받아요. 지니게 하면 배틀에 나가지 않아도 경험치를 받아요. 배지가 3개 이상이면 가방에 이미 들어 있어요."),
                L10n.t("라운지 첫 안내에 상점·BP 교환소·PC 위치와 사람들에게 말을 걸면 꿀팁을 들을 수 있다는 내용을 더했어요."),
                L10n.t("트레이너 등장 도중 패널을 닫았다 열어도 등장이 처음부터 다시 나와요."),
            ]
        case "0.3.5":
            [
                L10n.t("야생 포켓몬을 세 번 만나면 다음에는 반바지 꼬마나 엘리트트레이너 같은 트레이너가 승부를 걸어와요."),
                L10n.t("PC 박스에 맡긴 포켓몬은 24시간이 지나면 HP·상태·PP가 회복돼요."),
                L10n.t("업데이트를 '나중에'로 미루면 같은 버전은 다시 실행해도 또 묻지 않아요."),
            ]
        case "0.3.4":
            [
                L10n.t("라운지가 열렸어요. 회복·PC·상점·통신을 한 곳에서 이용하고, 설정에서 끌 수 있어요."),
                L10n.t("이로치 포켓몬이 원작 색과 반짝임으로 나오고, 미니 펫도 이로치 색으로 보여요."),
                L10n.t("야생 배틀이 원작 화면 전환과 발판 연출로 시작하고, 들판 하늘이 시간에 따라 바뀌어요."),
            ]
        case "0.3.3":
            [
                L10n.t("야생 포켓몬을 기다리는 화면이 들판으로 바뀌었어요. 설정에서 기존 화면으로 되돌릴 수 있어요."),
                L10n.t("위협 같은 등장 특성과 난동 같은 기술이 원작 순서와 연출로 진행돼요."),
                L10n.t("잡은 포켓몬의 이름을 대화창에서 정하고, 비전머신 기술을 배틀에서 쓸 수 있어요."),
            ]
        case "0.3.2":
            [
                L10n.t("가방의 도구 메뉴가 원작 화면으로 바뀌었어요. 도구를 버리거나 원하는 칸으로 옮길 수 있어요."),
            ]
        case "0.3.1":
            [
                L10n.t("파티 포켓몬에게 도구를 지니게 하거나 맡을 수 있어요. 탁쳐서떨구기로 떨어진 도구는 배틀 뒤 돌아오고, 픽업은 더 이상 도구를 줍지 않아요."),
                L10n.t("AI 작업으로 레벨이 오르면 알려 주고, 파티 화면에서 진화의 돌을 쓸 수 있어요."),
                L10n.t("두 턴 기술과 연속 기술이 원작처럼 진행되고, 예/아니요 창이 원작 틀로 바뀌었어요."),
            ]
        case "0.3.0":
            [
                L10n.t("근처 Mac의 트레이너와 원작 배틀 화면으로 대전할 수 있어요. 대전하려면 두 Mac 모두 업데이트해 주세요."),
                L10n.t("관장에게 도전하기 전에 한 번 더 묻고, 진화하면 새 기술을 바로 배울 수 있어요."),
                L10n.t("가방과 상점의 도구가 원작 아이콘으로 보이고, AI가 작업하는 동안 펫이 더 정확하게 움직여요."),
            ]
        case "0.2.14":
            [
                L10n.t("하트비늘로 잊은 기술을 떠올리고, 가방에서 기술머신을 써서 기술을 가르칠 수 있어요."),
                L10n.t("야생에서 전설·희귀 포켓몬을 만날 수 있고, 포켓몬을 잡으면 경험치를 받아요."),
                L10n.t("펫이 화면 아래 Dock 위를 걸어 다니고, Dock 끝에서는 점프해서 오르내려요."),
            ]
        case "0.2.13":
            [
                L10n.t("야생 포켓몬을 만나는 화면이 풀숲 게이지와 원작 같은 대화창으로 바뀌었어요."),
                L10n.t("야생 포켓몬이 기다리고 있어도 교환할 수 있고, 교환할 수 없을 때는 그 이유를 알려 줘요."),
                L10n.t("교환 목록에 내 트레이너 카드가 나오지 않고, 교환하는 포켓몬이 발판 가운데에 서요."),
            ]
        case "0.2.12":
            [
                L10n.t("야생 포켓몬이 나타나면 배틀할지 고를 수 있고, 기척이 쌓이는 모습도 볼 수 있어요."),
                L10n.t("야생 포켓몬을 쓰러뜨리면 경험치를 더 받고, 관장에게 이기면 파티가 모두 회복돼요."),
                L10n.t("PC에서 박스의 포켓몬을 이동하면 지닌 포켓몬 목록이 바로 열려요."),
                L10n.t("배지 8개를 모으면 요일과 시간대에 따라 관장과 재대결할 수 있어요."),
            ]
        case "0.2.11":
            [
                L10n.t("PC에서 포켓몬을 마우스로 끌어 박스와 파티 사이로 옮길 수 있어요."),
                L10n.t("데스크톱 포켓몬을 우클릭해 크기를 바꿀 수 있고, 업데이트해도 메뉴창 크기가 유지돼요."),
                L10n.t("네 번째 배지를 받고 Lv.25 이상인 포켓몬이 있으면 프렌들리숍에서 진화의 돌을 살 수 있어요."),
                L10n.t("여덟 번째 배지를 받으면 마스터볼도 함께 받아요."),
            ]
        case "0.2.10":
            [
                L10n.t("pokeailday.com이 막힌 네트워크에서도 업데이트 알림을 받을 수 있어요."),
            ]
        case "0.2.9":
            [
                L10n.t("배틀이 원작처럼 시작돼요. 트레이너가 몬스터볼을 던지고, 체육관에서는 관장 컷인이 나와요."),
                L10n.t("근처 교환에서 규칙에 맞지 않는 포켓몬은 받지 않고, 그런 포켓몬을 보낸 트레이너는 차단해요."),
                L10n.t("회복 도구를 쓰기 전에 한 번 더 물어봐요."),
                L10n.t("기술 이름을 하트골드 한국판 이름으로 바꿨어요."),
            ]
        case "0.2.8":
            [
                L10n.t("근처 교환에서 상대가 고르고 있는 포켓몬이 미리 보여요. 교환하려면 두 Mac 모두 업데이트해 주세요."),
                L10n.t("AI가 백그라운드 명령을 실행하는 동안에도 펫이 춤춰요."),
                L10n.t("Lv.100 포켓몬의 요약 화면 경험치 바를 바로잡았어요."),
            ]
        case "0.2.7":
            [
                L10n.t("설치 화면의 화살표를 따라 PokeAIlday를 응용 프로그램 폴더에 끌어 놓을 수 있어요."),
                L10n.t("DMG에서 앱을 바로 열면 설치 안내가 나와요."),
                L10n.t("업데이트 화면의 버튼 아래 여백을 다듬었어요."),
            ]
        case "0.2.6":
            [
                L10n.t("교환 장면에서 포켓몬이 Mac에서 나가고 Mac으로 들어와요."),
            ]
        case "0.2.5":
            [
                L10n.t("근처 교환이 생겼어요. 같은 Wi‑Fi의 트레이너와 메뉴의 교환에서 포켓몬을 바꿀 수 있어요."),
                L10n.t("교환하면 원작 교환 장면이 나오고, 윤겔라·근육몬·데구리·고우스트는 교환으로 진화해요."),
                L10n.t("교환 중에 펫 화면을 닫아도 교환이 이어지고, 상대의 소식은 알림으로 와요."),
                L10n.t("펫 고정을 풀면 AI가 일하는 동안 펫이 창 위를 걸어 다녀요."),
            ]
        case "0.2.4":
            [
                L10n.t("트레이너 카드가 생겼어요. 메뉴에서 원작 트레이너 카드와 배지 케이스를 볼 수 있어요."),
                L10n.t("트레이너의 모습과 이름을 정해요. 이미 모험 중이라면 메뉴를 열 때 물어봐요."),
                L10n.t("배틀 중 펫의 경험치 바와 기절 표시가 배틀 장면에 맞춰 바뀌어요."),
                L10n.t("Claude 서브에이전트가 일하는 동안에도 펫이 춤추고 경험치를 얻어요."),
            ]
        case "0.2.3":
            [
                L10n.t("PP를 회복하는 도구는 원작처럼 기술을 골라 쓰고, 회복한 PP가 올라가는 모습이 보여요."),
                L10n.t("기절한 포켓몬의 기술 PP도 도구로 회복할 수 있어요."),
                L10n.t("배틀 중 포켓몬을 바꿀 때 원작과 같은 포켓몬 선택 화면이 열려요."),
            ]
        case "0.2.2":
            [
                L10n.t("펫 크기를 키워도 포켓몬과 이름, 경험치 바가 흐려지지 않고 선명하게 보여요."),
                L10n.t("상대를 쓰러뜨리면 원작처럼 경험치를 먼저 받고, 배틀이 끝나면 독 같은 턴 끝 피해를 받지 않아요."),
                L10n.t("새 모험은 5,000원으로 시작해요."),
            ]
        case "0.2.1":
            [
                L10n.t("배틀을 기다리는 화면에서 다음 야생 포켓몬이 얼마나 가까이 왔는지 풀숲 게이지로 볼 수 있어요."),
                L10n.t("게임 창 크기를 바꿔도 화면 밖으로 나가지 않고, 앱을 다시 켜면 기본 크기와 위치로 열려요."),
            ]
        case "0.2.0":
            [
                L10n.t("배틀 대사는 아래 화면을 눌러도 다음으로 넘어가요."),
                L10n.t("배틀 중에는 상점에서 살 수 없는 이유를 알려 주고, 메뉴에서 고른 화면은 처음 상태로 열려요."),
                L10n.t("야생 포켓몬 레벨이 조금 올라, 이기거나 잡으면 받는 돈도 늘었어요."),
            ]
        case "0.1.19":
            [
                L10n.t("저장·설정에서 업데이트를 직접 확인할 수 있어요."),
                L10n.t("응용 프로그램 폴더에 새 버전이 있으면 이전 사본에서 '설치된 앱 열기'로 바로 열 수 있어요."),
            ]
        case "0.1.18":
            [
                L10n.t("야생 포켓몬이 토큰 40,000개를 쓰거나 5분 동안 활동하면 나타나요."),
                L10n.t("배틀이 끝나면 메인 메뉴로 돌아가요."),
                L10n.t("야생 배틀의 교체 화면에서 기권 대신 도망치기를 고를 수 있어요."),
                L10n.t("배틀 대사가 반복되던 문제와 배틀 뒤 메뉴 위치가 바뀌던 문제를 고쳤어요."),
            ]
        case "0.1.17":
            [
                L10n.t("메뉴 버튼과 제목의 아이콘·글자 간격을 고르게 맞추고 아이콘을 가운데에 놓았어요."),
            ]
        case "0.1.16":
            [
                L10n.t("Mac을 다시 켜거나 로그인하면 펫이 자동으로 함께 켜져요."),
                L10n.t("씨뿌리기·독·화상 같은 턴 끝 효과가 원작처럼 애니메이션과 체력 변화로 보여요."),
                L10n.t("긴 글자도 화면의 상자 안에 맞춰 보여요."),
            ]
        case "0.1.15":
            [
                L10n.t("Claude Desktop, ChatGPT, Codex Desktop을 쓰는 동안에도 펫이 춤추고 야생 포켓몬 게이지가 차요."),
                L10n.t("가방에서 기술머신·비전머신을 받고 포켓몬에게 가르칠 수 있어요."),
                L10n.t("야생 포켓몬이 1/8192 확률로 색이 다르게 나오고 별 표시가 붙어요."),
                L10n.t("우클릭 메뉴에서 작은 데스크톱 펫으로 바꿀 수 있어요."),
                L10n.t("상대와 관장이 상황에 맞는 기술을 고르고, 관장은 포켓몬을 교체하기도 해요."),
                L10n.t("원작처럼 파티 1번 칸이 대표예요. 배틀 중 교체한 포켓몬은 배틀이 끝나면 돌아가요."),
            ]
        default: nil
        }
    }
}
