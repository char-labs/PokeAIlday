import Foundation
import PetDomain

/// The Lounge's walkable grid (docs/specs/2026-11-30-lounge-v1.md), from `lounge-layout.json` written by
/// scripts/convert-hgss-lounge-scenes.py. Tiles are global per floor; '.' floor, 'S' stairs or door, 'M' doormat
/// (WARP_ENTRANCE_SOUTH: stood on, left by pressing down), '#' blocked.
struct LoungeLayout: Decodable {
    struct Floor: Decodable {
        let rows: [String]
        let heights: [[Float]]
    }
    let floors: [String: Floor]

    static func load(bundle: Bundle) -> LoungeLayout? {
        guard let url = HGSSLoungeArtwork.url("lounge-layout", "json", bundle: bundle),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func cell(_ floor: LoungeFloor, _ tile: LoungeTile) -> Character {
        guard let rows = floors[floor.rawValue]?.rows, rows.indices.contains(tile.z) else { return "#" }
        let row = rows[tile.z]
        guard tile.x >= 0, tile.x < row.count else { return "#" }
        return row[row.index(row.startIndex, offsetBy: tile.x)]
    }

    func isFloor(_ floor: LoungeFloor, _ tile: LoungeTile) -> Bool {
        cell(floor, tile) == "." || isMat(floor, tile)
    }

    func isStairs(_ floor: LoungeFloor, _ tile: LoungeTile) -> Bool { cell(floor, tile) == "S" }
    func isMat(_ floor: LoungeFloor, _ tile: LoungeTile) -> Bool { cell(floor, tile) == "M" }

    func height(_ floor: LoungeFloor, _ tile: LoungeTile) -> Float {
        guard let heights = floors[floor.rawValue]?.heights, heights.indices.contains(tile.z),
              heights[tile.z].indices.contains(tile.x) else { return 0 }
        return heights[tile.z][tile.x]
    }
}

enum LoungeFloor: String, Equatable {
    case first = "1F", basement = "B1F"

    /// Every room uses the Center's camera (type 4), as the spec decides for the joined 1F.
    var camera: HGSSLoungeCamera { .center }
}

struct LoungeTile: Hashable {
    var x, z: Int
    func moved(_ facing: LoungeFacing) -> LoungeTile { LoungeTile(x: x + facing.dx, z: z + facing.dz) }
}

/// Sheet rows of the field actors: back, front, left, right.
enum LoungeFacing: Int, CaseIterable {
    case up, down, left, right
    var dx: Int { self == .left ? -1 : self == .right ? 1 : 0 }
    var dz: Int { self == .up ? -1 : self == .down ? 1 : 0 }
    var opposite: LoungeFacing { [.down, .up, .right, .left][rawValue] }
    init?(_ key: GameKey) {
        switch key {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        default: return nil
        }
    }
}

enum LoungeService: Equatable {
    case heal, shop, drinks, pc, trade, battle, exchange(BattlePointCounter), guide(LoungeGuide), reception(FrontierReception)
}

/// The Battle Tower lobby's three receptionists (D31R0201). The challenges are not open yet, so each only greets.
enum FrontierReception: CaseIterable {
    case singleDouble, multi, wifi

    /// The greeting and room line of msg_0096_D31R0201_00000 / 00020 / 00036 with the app's facility name, then
    /// the app's notice that the challenge is not ready.
    var pages: [String] {
        let room = switch self {
        case .singleDouble: L10n.t("저는 싱글배틀룸과 더블배틀룸의\n안내를 맡고 있습니다.")
        case .multi: L10n.t("저는 멀티배틀룸의\n안내를 맡고 있습니다.")
        case .wifi: L10n.t("저는 Wi-Fi 배틀룸의\n안내를 맡고 있습니다.")
        }
        return [L10n.t("배틀프런티어에 어서 오세요!"), room,
                L10n.t("죄송합니다. 배틀프런티어 도전은\n아직 준비 중입니다. 다음에 다시 와 주십시오.")]
    }
}

/// Someone or something to use from one tile, facing one way; across a counter where the original has one.
struct LoungeSpot: Equatable {
    let floor: LoungeFloor
    /// The staff member's or PC's own tile (what a click hits).
    let target: LoungeTile
    let stand: LoungeTile
    let facing: LoungeFacing
    let service: LoungeService
    /// Actor sheet in `HGSSLoungeArtwork/scenes`, nil for a PC, the drink cooler or a staff member's second stand.
    let sheet: String?
    let staffFacing: LoungeFacing

    /// Global tiles: Battle Tower lobby (0, 2), Pokémon Center (31, 0), Poké Mart (48, 4); B1F communication room (0, 0).
    /// Original events: Center nurse PCWOMAN1 (8, 11); Mart SHOPM1 (2, 6); B1F PCWOMAN2 (8, 4) and (12, 4); PCs from
    /// the terrain behaviour 0x83 at Center (11, 12) and B1F (15, 5). The BP clerks are the app's: the original D32
    /// exchange clerks (BFSW2) stand in the Pokéathlon Dome shop booths set into the lobby on both sides of its
    /// emblem, where the dome's clerks stand in theirs (D49R0101 (11, 8) and (36, 8), behind the counter row).
    /// The Mart's drink cooler is prop 48 (shelf_fs04, the bottle texture fs_s02), placed twice on the back wall at
    /// room tiles (4–7, 2–3); D32FS0101 has no event there, so talking to it is the app's (same spec). The glass
    /// coolers drawn into the back wall to its right, room (8–11, 2), are the same machine. Both run HGSS's vending
    /// machine (docs/specs/2026-12-01-lounge-vending-machine.md).
    /// The lobby receptionists are D31R0201's BFSW1 (11, 5), BFSM (15, 5) and WIFISF (19, 5), facing down.
    static let all: [LoungeSpot] = [
        .init(floor: .first, target: .init(x: 39, z: 11), stand: .init(x: 39, z: 13), facing: .up, service: .heal,
              sheet: "lounge-actor-nurse", staffFacing: .down),
        .init(floor: .first, target: .init(x: 42, z: 12), stand: .init(x: 42, z: 13), facing: .up, service: .pc,
              sheet: nil, staffFacing: .down),
        .init(floor: .first, target: .init(x: 50, z: 10), stand: .init(x: 52, z: 10), facing: .left, service: .shop,
              sheet: "lounge-actor-mart-clerk", staffFacing: .right),
        // The same clerk across the counter (50, 11) from below; the app's choice (spec 2026-11-30-lounge-frontier-mart-additions).
        .init(floor: .first, target: .init(x: 50, z: 10), stand: .init(x: 50, z: 12), facing: .up, service: .shop,
              sheet: nil, staffFacing: .right),
        .init(floor: .basement, target: .init(x: 8, z: 4), stand: .init(x: 8, z: 6), facing: .up, service: .trade,
              sheet: "lounge-actor-link-reception", staffFacing: .down),
        .init(floor: .basement, target: .init(x: 12, z: 4), stand: .init(x: 12, z: 6), facing: .up, service: .battle,
              sheet: "lounge-actor-link-reception", staffFacing: .down),
        .init(floor: .basement, target: .init(x: 15, z: 5), stand: .init(x: 15, z: 6), facing: .up, service: .pc,
              sheet: nil, staffFacing: .down),
        // D32 exchange service corner: scr_seq_D32_022 (items) left and scr_seq_D32_024 (TMs) right.
        .init(floor: .first, target: .init(x: 11, z: 15), stand: .init(x: 11, z: 17), facing: .up, service: .exchange(.items),
              sheet: "lounge-actor-bp-clerk", staffFacing: .down),
        .init(floor: .first, target: .init(x: 20, z: 15), stand: .init(x: 20, z: 17), facing: .up,
              service: .exchange(.technicalMachines), sheet: "lounge-actor-bp-clerk", staffFacing: .down),
        .init(floor: .first, target: .init(x: 11, z: 7), stand: .init(x: 11, z: 8), facing: .up, service: .reception(.multi),
              sheet: "lounge-actor-frontier-female", staffFacing: .down),
        .init(floor: .first, target: .init(x: 15, z: 7), stand: .init(x: 15, z: 8), facing: .up,
              service: .reception(.singleDouble), sheet: "lounge-actor-frontier-male", staffFacing: .down),
        .init(floor: .first, target: .init(x: 19, z: 7), stand: .init(x: 19, z: 8), facing: .up, service: .reception(.wifi),
              sheet: "lounge-actor-wifi-reception", staffFacing: .down),
    ] + (52...55).map {
        .init(floor: .first, target: .init(x: $0, z: 7), stand: .init(x: $0, z: 8), facing: .up, service: .drinks,
              sheet: nil, staffFacing: .down)
    } + (56...59).map {
        .init(floor: .first, target: .init(x: $0, z: 6), stand: .init(x: $0, z: 7), facing: .up, service: .drinks,
              sheet: nil, staffFacing: .down)
    }
}

/// Where the player stands: floor, tile and facing. Services return to it unchanged.
struct LoungePlace: Equatable {
    var floor: LoungeFloor
    var tile: LoungeTile
    var facing: LoungeFacing

    /// A fresh entry: on the Center's doormat, facing the counter, as the original's building arrival leaves you.
    static let entrance = LoungePlace(floor: .first, tile: .init(x: 39, z: 19), facing: .up)

    /// The Center stair (14, 17) and the B1F stair (14, 10) lead to each other; you arrive beside the stair,
    /// so the next step does not take you straight back.
    static func arrival(from floor: LoungeFloor) -> LoungePlace {
        floor == .first ? .init(floor: .basement, tile: .init(x: 13, z: 10), facing: .left)
                        : .init(floor: .first, tile: .init(x: 44, z: 17), facing: .left)
    }
}

/// Walking state, advanced one 60 Hz frame at a time so the camera and the sprite move with the same progress.
struct LoungeWalker: Equatable {
    /// HGSS walks one tile in 16 frames at 60 Hz (assumed; see the spec's unverified list).
    static let framesPerStep = 16
    /// Running shoes: the dash (MapObjectMovementCmd088…091) moves 4 units a frame for 4 frames at 30 Hz.
    static let framesPerRunStep = 8

    /// A turn starts the walking and running cycle again, as the original's draw does on a new facing.
    var place: LoungePlace { didSet { if place.facing != oldValue.facing { cycle = 0 } } }
    /// The step in progress: its start tile and frames done.
    private(set) var stepFrom: LoungeTile?
    private(set) var stepFrame = 0
    /// The original's 16-frame walking and running cycle in its 4-frame pictures, 0...3: a walk step moves it two
    /// pictures (standing, then the left or right foot), a dash step one (ov01_021F7FC8, ov01_021F829C).
    private var cycle = 0
    /// The step in progress is a dash; the run key is read when a step starts.
    private(set) var running = false
    private var runRequested = false
    /// Directions still to walk, and the spot to use at the end.
    private(set) var plan: [LoungeFacing] = []
    private(set) var goal: LoungeSpot?
    /// Where a click route ends, to find a way around a guide that steps into it.
    private var destination: LoungeTile?
    /// The guides of both floors, each walking about its start tile; a floor's guides stay where they were left.
    var guides = LoungeWanderer.all
    /// LCRandom's state for the guides.
    private var random: UInt32

    init(place: LoungePlace, seed: UInt32 = 0) {
        self.place = place
        random = seed
        for index in guides.indices {
            guides[index].wait = LoungeWanderer.waits[LoungeWanderer.roll(&random) % LoungeWanderer.waits.count]
        }
    }

    /// Opening the Lounge from the menu: on the entrance mat while the field fades in (sub_020565FC → ov01_021EA128).
    static var entry: LoungeWalker {
        var walker = LoungeWalker(place: .entrance, seed: .random(in: .min ... .max))
        walker.arriving = 0
        return walker
    }

    /// A warp fades both screens to black and back in 6 one-frame master-brightness steps (FieldMap_FadeScreen →
    /// BeginNormalPaletteFade(…, 6, 1)); the values are the engine's 1/16 levels with its truncating fixed-point step.
    /// The arrival walks off the stair while it fades in (sub_020566F8). A doormat fades out on a south press without
    /// a step (sub_02056004), then stays black and reports `.left`: every doormat leaves the Lounge.
    static let fadeOut = [2, 5, 7, 10, 13, 16]
    static let fadeIn = [13, 10, 8, 5, 2, 0]
    private(set) var leaving: Int?
    private(set) var arriving: Int?
    private(set) var hasLeft = false
    /// Frames since the player last stepped or turned, for the exit arrow's 16-frame nudge.
    private(set) var stillFrames = 0

    /// The warp is under way: input waits, as the original's transition task holds the field.
    var isWarping: Bool { leaving != nil || arriving != nil || hasLeft }
    var isWalking: Bool { stepFrom != nil || leaving != nil }
    var progress: Float { stepFrom == nil ? 0 : Float(stepFrame) / Float(stepFrames) }
    private var stepFrames: Int { running ? Self.framesPerRunStep : Self.framesPerStep }
    /// How dark the field is this frame, 0...1.
    var darkness: Double {
        if hasLeft { return 1 }
        if let leaving { return Double(Self.fadeOut[leaving]) / 16 }
        if let arriving { return Double(Self.fadeIn[arriving]) / 16 }
        return 0
    }

    enum Event: Equatable { case use(LoungeSpot), changedFloor, left }

    /// The arrow over the doorway while the player stands on a doormat facing out (ov01_02200A08): the tile ahead,
    /// and whether this 16-frame phase nudges it 2 units further out (ov01_02209354).
    func exitArrow(layout: LoungeLayout) -> (tile: LoungeTile, nudged: Bool)? {
        guard !isWarping, stepFrom == nil, place.facing == .down, layout.isMat(place.floor, place.tile) else { return nil }
        return (place.tile.moved(.down), stillFrames / 16 % 2 == 1)
    }

    /// Whether the view should keep ticking frames: a step, a fade, the arrow's nudge or a guide on this floor.
    func needsFrames(layout: LoungeLayout) -> Bool {
        stepFrom != nil || leaving != nil || arriving != nil || exitArrow(layout: layout) != nil
            || !hasLeft && guides.contains { $0.floor == place.floor }
    }

    /// What a frame draws, so the frames that only count a wait down are not drawn again.
    var look: [Float] {
        [position.x, position.z, Float(frameRow), Float(frameColumn), Float(darkness), Float(stillFrames / 16)]
            + guides.filter { $0.floor == place.floor }
                .flatMap { [$0.position.x, $0.position.z, Float($0.facing.rawValue), Float($0.frameColumn)] }
    }

    /// The guide talked to from `spot` turns to the player, as the original's scripts face the player first.
    mutating func turnGuide(toward spot: LoungeSpot) {
        guard case .guide(let guide) = spot.service, let index = guides.firstIndex(where: { $0.guide == guide }) else { return }
        guides[index].facing = spot.staffFacing
    }

    private func guideTiles(on floor: LoungeFloor) -> Set<LoungeTile> {
        Set(guides.filter { $0.floor == floor }.map(\.tile))
    }

    private func route(to end: LoungeTile, layout: LoungeLayout) -> [LoungeFacing]? {
        Self.route(from: place.tile, to: end, floor: place.floor, layout: layout,
                   blocked: guideTiles(on: place.floor).subtracting([end]))
    }

    /// An arrow press: face it and step if the tile is open; a step already under way finishes first.
    mutating func press(_ facing: LoungeFacing, layout: LoungeLayout, running: Bool = false) {
        guard !isWarping else { return }
        plan = [facing]; goal = nil; destination = nil; runRequested = running
        if !isWalking { startNext(layout: layout) }
    }

    /// A click: walk around obstacles to the tile, or to a spot's stand tile and use it once there.
    /// Mid-step the route starts from the tile being entered, so the current step finishes first.
    mutating func walk(to tile: LoungeTile, layout: LoungeLayout) -> Event? {
        guard !isWarping else { return nil }
        runRequested = false
        // A guide: up to the tile before it, which stays put until the talk.
        if let guide = guides.first(where: { $0.floor == place.floor && $0.tile == tile }) {
            guard var route = route(to: tile, layout: layout), !route.isEmpty else { return nil }
            route.removeLast()
            plan = route
            goal = guide.spot(talkedFrom: place)
            destination = route.reduce(place.tile) { $0.moved($1) }
            return isWalking ? nil : startNext(layout: layout)
        }
        // A spot used from more than one stand (the Mart clerk) is walked to by the shorter route.
        let reachable = LoungeSpot.all.filter { $0.floor == place.floor && $0.target == tile }
            .compactMap { spot in route(to: spot.stand, layout: layout).map { (spot: spot, route: $0) } }
        let spot = reachable.min { $0.route.count < $1.route.count }?.spot
        guard let route = route(to: spot?.stand ?? tile, layout: layout) else { return nil }
        plan = route
        goal = spot
        destination = spot?.stand ?? tile
        return isWalking ? nil : startNext(layout: layout)
    }

    /// One frame. Returns what happened when a step ends.
    mutating func advance(layout: LoungeLayout, held: (LoungeFacing) -> Bool = { _ in false },
                          running: () -> Bool = { false }) -> Event? {
        advanceGuides(layout: layout)
        if let frame = leaving {
            guard frame + 1 == Self.fadeOut.count else { leaving = frame + 1; return nil }
            leaving = nil
            if layout.isMat(place.floor, place.tile) { hasLeft = true; return .left }
            // Black: the other floor loads with the player on its stair, then walks one tile out.
            arriving = 0
            place = LoungePlace.arrival(from: place.floor)
            stepFrom = place.tile.moved(place.facing.opposite)
            self.running = false; cycle &= ~1
            return .changedFloor
        }
        // The last level is full brightness, so input returns on the frame that shows it.
        if let frame = arriving { arriving = frame + 2 < Self.fadeIn.count ? frame + 1 : nil }
        guard stepFrom != nil else { stillFrames += 1; return nil }
        stepFrame += 1
        guard stepFrame >= stepFrames else { return nil }
        stepFrom = nil; stepFrame = 0; cycle = (cycle + (self.running ? 1 : 2)) % 4
        if layout.isStairs(place.floor, place.tile) {
            plan = []; goal = nil; destination = nil; leaving = 0
            return nil
        }
        if plan.isEmpty, held(place.facing) { plan = [place.facing]; runRequested = running() }
        let event = startNext(layout: layout)
        // A stop rounds the cycle down to 8 frames, a standing picture (ov01_021F8C30).
        if stepFrom == nil { cycle &= ~1 }
        return event
    }

    /// Starts the next planned step, or uses the goal when the plan is done.
    @discardableResult
    private mutating func startNext(layout: LoungeLayout) -> Event? {
        guard !plan.isEmpty else {
            destination = nil
            guard let spot = goal else { return nil }
            goal = nil
            if case .guide(let guide) = spot.service {
                guard let found = guides.first(where: { $0.guide == guide && $0.floor == place.floor }),
                      let facing = LoungeFacing.allCases.first(where: { place.tile.moved($0) == found.tile }) else { return nil }
                if facing != place.facing { stillFrames = 0 }
                place.facing = facing
                return .use(found.spot(talkedFrom: place))
            }
            guard place.floor == spot.floor, place.tile == spot.stand else { return nil }
            place.facing = spot.facing
            return .use(spot)
        }
        let facing = plan.removeFirst()
        if facing != place.facing { stillFrames = 0 }
        place.facing = facing
        // Any south press on a doormat leaves through it, whichever way the player faced (field_control.c).
        if facing == .down, layout.isMat(place.floor, place.tile) {
            plan = []; goal = nil; destination = nil; leaving = 0
            return nil
        }
        let next = place.tile.moved(facing)
        // A guide stepped into a click route: find a way around it from here.
        if guideTiles(on: place.floor).contains(next), let end = destination, let around = route(to: end, layout: layout),
           !around.isEmpty, place.tile.moved(around[0]) != next {
            plan = around
            return startNext(layout: layout)
        }
        guard layout.isFloor(place.floor, next) || layout.isStairs(place.floor, next),
              !guideTiles(on: place.floor).contains(next) else {
            plan = []; goal = nil; destination = nil
            return nil
        }
        stepFrom = place.tile
        place.tile = next
        self.running = runRequested
        // A walk after a dash keeps the cycle at a whole step (ov01_021F8C64).
        if !runRequested { cycle &= ~1 }
        stillFrames = 0
        return nil
    }

    /// Enter: the spot in front of the player, if this is its stand tile, or a guide standing in front.
    var facingSpot: LoungeSpot? {
        if let spot = LoungeSpot.all.first(where: { $0.floor == place.floor && $0.stand == place.tile && $0.facing == place.facing }) {
            return spot
        }
        let ahead = place.tile.moved(place.facing)
        return guides.first { $0.floor == place.floor && $0.tile == ahead && !$0.isWalking }?.spot(talkedFrom: place)
    }

    private mutating func advanceGuides(layout: LoungeLayout) {
        var held: LoungeGuide?
        if case .guide(let guide) = goal?.service { held = guide }
        for index in guides.indices {
            let floor = guides[index].floor
            var taken = Set(guides.indices.filter { $0 != index && guides[$0].floor == floor }.map { guides[$0].tile })
            if place.floor == floor { taken.insert(place.tile) }
            var guide = guides[index]
            guide.advance(layout: layout, taken: taken, holds: guide.guide == held, random: &random)
            guides[index] = guide
        }
    }

    /// Where the feet are this frame, in tiles (fractional mid-step).
    var position: (x: Float, z: Float) {
        guard let from = stepFrom else { return (Float(place.tile.x), Float(place.tile.z)) }
        let t = progress
        return (Float(from.x) + Float(place.tile.x - from.x) * t, Float(from.z) + Float(place.tile.z - from.z) * t)
    }

    func height(layout: LoungeLayout) -> Float {
        let here = layout.height(place.floor, place.tile)
        guard let from = stepFrom else { return here }
        let there = layout.height(place.floor, from)
        return there + (here - there) * progress
    }

    /// The sheet row: the facing's walking row, or its running row (4 below) during a dash.
    var frameRow: Int { place.facing.rawValue + (running && stepFrom != nil ? 4 : 0) }

    /// The sheet column: stand, a walk step's standing picture then its foot, or a dash step's picture.
    var frameColumn: Int {
        guard stepFrom != nil else { return 0 }
        return running || progress < 0.5 ? cycle : cycle + 1
    }

    /// Breadth-first over floor tiles; a stair may only end the route, since stepping on it changes floors.
    static func route(from start: LoungeTile, to end: LoungeTile, floor: LoungeFloor, layout: LoungeLayout,
                      blocked: Set<LoungeTile> = []) -> [LoungeFacing]? {
        guard start != end else { return [] }
        guard layout.isFloor(floor, end) || layout.isStairs(floor, end) else { return nil }
        var previous: [LoungeTile: (LoungeTile, LoungeFacing)] = [:]
        var queue = [start], head = 0
        while head < queue.count {
            let tile = queue[head]; head += 1
            for facing in LoungeFacing.allCases {
                let next = tile.moved(facing)
                guard next != start, previous[next] == nil else { continue }
                guard next == end || (layout.isFloor(floor, next) && !blocked.contains(next)) else { continue }
                previous[next] = (tile, facing)
                if next == end {
                    var path: [LoungeFacing] = []
                    var cursor = end
                    while cursor != start, let (back, step) = previous[cursor] { path.append(step); cursor = back }
                    return path.reversed()
                }
                queue.append(next)
            }
        }
        return nil
    }
}
