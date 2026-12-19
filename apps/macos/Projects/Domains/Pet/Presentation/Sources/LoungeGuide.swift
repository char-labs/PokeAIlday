import PetDomain

/// Lounge guests who pass on a tip the way HGSS bystanders do: as something that happened to them.
enum LoungeGuide: CaseIterable {
    case centerStroll, centerLead, centerBox
    case martSleep, martHeartScale
    case frontierSash, frontierBP
    case tradeEvolve, tradeAlert
    case battleFlat, battleRecord
    /// The two who come every visit: the boy at the TV (docs/specs/2026-12-01-lounge-one-room.md D9) and the gentleman
    /// by the PC (D14).
    case tvWatcher, pcHelper
    /// The girl on a front-row seat who shows the pet's right-click menu, every visit
    /// (docs/specs/2026-12-17-pet-menu-discoverability.md).
    case petMenuHelper
    /// The egg keeper standing by the entrance (Johto stage 6): his lines come from `HGSSLoungeView.eggDialogue`.
    case eggKeeper

    /// The eleven who take turns visiting, five at a time (spec D6, D13).
    static let guests: [LoungeGuide] = allCases.filter { ![.tvWatcher, .pcHelper, .petMenuHelper, .eggKeeper].contains($0) }

    var pages: [String] {
        switch self {
        case .eggKeeper:
            [L10n.t("나는 포켓몬 알을 맡아 두고 있단다."), L10n.t("배지를 3개 모으면\n알을 하나 맡기마.")]
        case .centerStroll:
            [
                L10n.t("우리 애는 바탕화면에만 나가면\n그렇게 산책을 좋아한단다."),
                L10n.t("펫을 우클릭해서 「펫 고정」을 풀었더니\nAI가 일할 때 창 위를 걷더구나."),
                L10n.t("회사에선 나도 내 일에 집중해야지.\n산책은 그 녀석한테 맡기고 말이야."),
            ]
        case .centerLead:
            [
                L10n.t("우리 애가 기절해서 쉬는 동안\n바탕화면엔 다른 아이가 나와 있었어요."),
                L10n.t("파티 두 번째 칸 아이였죠.\n1번 칸 아이가 나으니까 다시 바뀌더라고요."),
            ]
        case .centerBox:
            [
                L10n.t("여섯 마리를 데리고 다니다가\n또 한 마리를 잡았지 뭔가."),
                L10n.t("어디 갔나 했더니\nPC 박스에 얌전히 들어가 있더구먼."),
            ]
        case .martSleep:
            [
                L10n.t("몬스터볼을 이렇게나 샀는데\n또 뚫고 나오면 어쩌지?"),
                L10n.t("참, 지난번엔 잠든 사이에 던졌더니\n한결 잡기 쉬웠지!"),
            ]
        case .martHeartScale:
            [
                L10n.t("야생 포켓몬을 쓰러뜨렸더니\n하트비늘을 하나 떨어뜨리더구나."),
                L10n.t("그걸 우리 아이한테 써 줬더니\n잊었던 기술을 떠올리지 뭐니."),
            ]
        case .frontierSash:
            [
                L10n.t("친구랑 대전해서 딴 BP로\n왼쪽 위 BP 창구에서 기합의띠를 바꿨거든."),
                L10n.t("피카츄한테 매어 줬지. 체력이 가득할 때\n큰 기술을 맞고도 HP가 1 남은 거야!"),
                L10n.t("그 한 번을 버틴 덕에\n마지막 전광석화로 이겼다니까!"),
            ]
        case .frontierBP:
            [
                L10n.t("BP가 어디서 나오냐고?\n안쪽 통신 카운터에서 친구랑 붙어 보라고."),
                L10n.t("이기기만 하면 BP가 들어오지.\n난 아직 한 번도 못 받았지만 말이야!"),
            ]
        case .tradeEvolve:
            [
                L10n.t("친구랑 같은 Wi-Fi에 접속해서\n둘이 왼쪽 교환 창구에 갔어요."),
                L10n.t("분명 고우스트를 받았거든요?\n제게 오자마자 팬텀이 된 거예요!"),
                L10n.t("제가 보낸 윤겔라는 어떻게 됐냐고요?\n후딘이 됐다고 연락이 왔어요!"),
            ]
        case .tradeAlert:
            [
                L10n.t("교환 창구에 가 놓고\n잠깐 패널을 닫았거든."),
                L10n.t("그랬더니 친구 신청이\n알림으로 바로 오더라고!"),
                L10n.t("알림을 누르니까\n교환 화면이 그대로 열렸어."),
            ]
        case .battleFlat:
            [
                L10n.t("오른쪽 창구에서 친구랑 붙을 땐\n같은 Wi-Fi에서 플랫배틀을 신청해."),
                L10n.t("친구 망나뇽은 레벨 70인데\n싸울 때만 50이 되거든."),
                L10n.t("내 꼬부기는? 레벨 30 그대로야.\n이런, 50까지 올려 주는 줄 알았지!"),
            ]
        case .battleRecord:
            [
                L10n.t("친구랑 붙은 대전 결과는\n트레이너 카드 뒷면에 남는다고."),
                L10n.t("몇 번 이겼냐고? 그건 비밀이야.\n카드를 뒤집어 보면 들키겠지만!"),
            ]
        case .tvWatcher:
            [
                L10n.t("TV에서 포켓몬 뉴스를 하고 있어!"),
                L10n.t("새로 바뀐 게 생기면\n여기서 제일 먼저 알려 준대!"),
            ]
        case .pcHelper:
            [
                L10n.t("포켓몬을 맡기거나 찾을 때는\n간호사 옆 PC를 쓰면 된다네."),
                L10n.t("회복을 마치고 그 자리에서\n파티를 바꿀 수 있어 편하지!"),
            ]
        case .petMenuHelper:
            [
                L10n.t("바탕화면에 있는 펫을\n우클릭해 본 적 있어?"),
                L10n.t("「펫 고정」으로 한자리에 앉히고\n「미니 펫」으로 작게 만들 수도 있어!"),
                L10n.t("크기나 이름 표시도 거기서 바꿔.\n메뉴의 「펫」에서도 똑같이 되더라!"),
            ]
        }
    }

    /// An HGSS bystander from the Frontier plaza (D32) export.
    var sheet: String {
        switch self {
        case .centerStroll: "lounge-actor-gsmiddleman1"
        case .centerLead: "lounge-actor-gswoman1"
        // The old man went to the egg keeper, the Day-Care Man's look; this guest is the plaza's unused fisherman.
        case .centerBox: "lounge-actor-fishing-2"
        case .martSleep: "lounge-actor-gsboy1"
        case .martHeartScale: "lounge-actor-gsoldwoman1"
        case .frontierSash: "lounge-actor-cowgirl"
        case .frontierBP: "lounge-actor-gsfighter"
        case .tradeEvolve: "lounge-actor-picnicgirl-2"
        case .tradeAlert: "lounge-actor-gsman2"
        case .battleFlat: "lounge-actor-gsman3"
        case .battleRecord: "lounge-actor-gsbigman"
        case .tvWatcher: "lounge-actor-gsbabyboy1"
        case .pcHelper: "lounge-actor-gsgentleman"
        case .petMenuHelper: "lounge-actor-gsbabygirl1"
        case .eggKeeper: "lounge-actor-gsoldman1"
        }
    }
}

/// A guide walking about its start tile like an HGSS type-3 field object (MV_RND, sub_020613A0 → sub_020613F8):
/// wait 16, 32, 48 or 64 frames (_020FD7B8), turn one of the four ways (_020FD740), then step that way unless the
/// tile leaves the range (sub_02060D94) or is taken; a turn without a step waits again. Those counts are the field's
/// 30 Hz frames; the Lounge ticks at 60 Hz, so each doubles.
struct LoungeWanderer: Equatable {
    /// Walk normal, MapObjectMovementCmd012_Step0: 2 units a frame for 8 frames at 30 Hz.
    static let framesPerStep = 16
    static let waits = [32, 64, 96, 128]
    /// xRange and yRange 1, the commonest among HGSS walkers (73 of 177 events), the Center guests' included.
    static let range = 1

    /// The guests' start tiles in the plaza (docs/specs/2026-12-01-lounge-one-room.md D6): no counter stand, doormat,
    /// escort tile or other guest within range.
    static let slots: [LoungeTile] = [.init(x: 5, z: 7), .init(x: 6, z: 10), .init(x: 9, z: 9), .init(x: 13, z: 8)]
    /// A fifth guest sits on the front row's seats facing up and stays there (spec D13), outside every walker's range.
    static let seat = LoungeTile(x: 9, z: 11)
    static let homes = slots + [seat]

    /// One visit's guests: five guides from `round` × 5 on, wrapping round the eleven, in the homes' order.
    static func visitors(round: Int) -> [LoungeWanderer] {
        let guides = LoungeGuide.guests
        return homes.indices.map { index in
            let guide = guides[((round * homes.count + index) % guides.count + guides.count) % guides.count]
            var guest = LoungeWanderer(guide: guide, floor: .first, home: homes[index], sheet: guide.sheet)
            if homes[index] == seat { guest.facing = .up; guest.wanders = false }
            return guest
        }
    }

    /// The two who come every visit: the boy before the TV's left tile, watching it and standing still (spec D9), and
    /// the gentleman walking about before the PC and the vending machines like the guests (spec D14).
    static let residents: [LoungeWanderer] = {
        var boy = LoungeWanderer(guide: .tvWatcher, floor: .first, home: .init(x: 2, z: 4), sheet: LoungeGuide.tvWatcher.sheet)
        boy.facing = .up
        boy.wanders = false
        return [boy, LoungeWanderer(guide: .pcHelper, floor: .first, home: .init(x: 17, z: 7), sheet: LoungeGuide.pcHelper.sheet)]
    }()

    /// Front-row seats no guest's range reaches (spec 2026-12-17-pet-menu-discoverability): (6, 10)'s range ends at
    /// x 7 and (9, 9)'s at z 10; the seated guest keeps (9, 11).
    static let helperSeats: [LoungeTile] = [.init(x: 8, z: 11), .init(x: 10, z: 11), .init(x: 11, z: 11)]

    /// The egg keeper two tiles right of the entrance on its row (the user's pick, 2026-12-19), facing it, outside every
    /// guest's range and off the counter stands: (13, 8)'s range ends at x 14 and the gentleman's at z 8.
    static let eggKeeper: LoungeWanderer = {
        var keeper = LoungeWanderer(guide: .eggKeeper, floor: .first, home: .init(x: 17, z: 11), sheet: LoungeGuide.eggKeeper.sheet)
        keeper.facing = .left
        keeper.wanders = false
        return keeper
    }()

    /// The pet menu girl on `seat`, facing up and staying there like the seated guest (spec D13).
    static func petMenuHelper(seat: LoungeTile) -> LoungeWanderer {
        var girl = LoungeWanderer(guide: .petMenuHelper, floor: .first, home: seat, sheet: LoungeGuide.petMenuHelper.sheet)
        girl.facing = .up
        girl.wanders = false
        return girl
    }

    let guide: LoungeGuide
    let floor: LoungeFloor
    let home: LoungeTile
    let sheet: String
    var tile: LoungeTile
    /// A turn starts the walking cycle again (ov01_021F79DC).
    var facing = LoungeFacing.down { didSet { if facing != oldValue { cycle = 0 } } }
    var wait = 0
    /// False for a resident or the seated guest, who only turns to whoever talks to it.
    private(set) var wanders = true
    private(set) var stepFrom: LoungeTile?
    private(set) var stepFrame = 0
    /// The original's 16-frame walking cycle in its 4-frame pictures, 0...3; a step moves it two (ov01_021F79DC).
    private var cycle = 0

    init(guide: LoungeGuide, floor: LoungeFloor, home: LoungeTile, sheet: String) {
        self.guide = guide; self.floor = floor; self.home = home; self.sheet = sheet; tile = home
    }

    var isWalking: Bool { stepFrom != nil }

    /// Where the feet are this frame, in tiles.
    var position: (x: Float, z: Float) {
        guard let from = stepFrom else { return (Float(tile.x), Float(tile.z)) }
        let t = Float(stepFrame) / Float(Self.framesPerStep)
        return (Float(from.x) + Float(tile.x - from.x) * t, Float(from.z) + Float(tile.z - from.z) * t)
    }

    /// The sheet column, as the player's: a step's standing picture, then its foot.
    var frameColumn: Int {
        guard stepFrom != nil else { return 0 }
        return stepFrame * 2 < Self.framesPerStep ? cycle : cycle + 1
    }

    /// Talking from `place`: the guide's tile is the target and the player's tile the stand.
    func spot(talkedFrom place: LoungePlace) -> LoungeSpot {
        LoungeSpot(floor: floor, target: tile, stand: place.tile, facing: place.facing, service: .guide(guide),
                   sheet: sheet, staffFacing: place.facing.opposite)
    }

    /// LCRandom: the state times 1103515245 plus 24691, its upper 16 bits.
    static func roll(_ state: inout UInt32) -> Int {
        state = state &* 1_103_515_245 &+ 24_691
        return Int(state >> 16)
    }

    /// One frame. `taken` holds the tiles of the player and the other guides on this floor; `holds` keeps it still.
    /// A guide never steps onto a counter's stand, so the gentleman's range can border the PC and vending machines.
    mutating func advance(layout: LoungeLayout, taken: Set<LoungeTile>, holds: Bool, random: inout UInt32) {
        if stepFrom != nil {
            stepFrame += 1
            guard stepFrame == Self.framesPerStep else { return }
            stepFrom = nil; stepFrame = 0; cycle = (cycle + 2) % 4
            wait = Self.waits[Self.roll(&random) % Self.waits.count]
            return
        }
        guard !holds, wanders else { return }
        wait -= 1
        guard wait <= 0 else { return }
        facing = LoungeFacing.allCases[Self.roll(&random) % LoungeFacing.allCases.count]
        let next = tile.moved(facing)
        if abs(next.x - home.x) <= Self.range, abs(next.z - home.z) <= Self.range, layout.isFloor(floor, next),
           !layout.isMat(floor, next), !taken.contains(next),
           !LoungeSpot.all.contains(where: { $0.floor == floor && $0.stand == next }) {
            stepFrom = tile
            tile = next
        } else {
            wait = Self.waits[Self.roll(&random) % Self.waits.count]
        }
    }
}
