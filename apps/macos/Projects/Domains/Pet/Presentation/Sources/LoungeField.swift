import Foundation
import PetDomain

/// The Lounge's walkable grid (docs/specs/2026-12-01-lounge-one-room.md), from `lounge-layout.json` written by
/// scripts/convert-hgss-lounge-scenes.py. '.' floor, 'M' doormat (WARP_ENTRANCE_SOUTH: stood on, left by pressing
/// down), '#' blocked.
struct LoungeLayout: Decodable {
    struct Floor: Decodable {
        let rows: [String]
        let heights: [[Float]]
    }
    let floors: [String: Floor]
    /// Each link counter's gate and back door origins in scene units, keyed "trade" and "battle".
    struct Doors: Decodable {
        let gate: [Float]
        let door: [Float]
    }
    var doors: [String: Doors] = [:]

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

    func isMat(_ floor: LoungeFloor, _ tile: LoungeTile) -> Bool { cell(floor, tile) == "M" }

    func height(_ floor: LoungeFloor, _ tile: LoungeTile) -> Float {
        guard let heights = floors[floor.rawValue]?.heights, heights.indices.contains(tile.z),
              heights[tile.z].indices.contains(tile.x) else { return 0 }
        return heights[tile.z][tile.x]
    }
}

/// The Lounge's one floor; the scene and layout files are keyed by it.
enum LoungeFloor: String, Equatable {
    case first = "1F"

    /// The Center's camera (type 4).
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
    case heal, shop, drinks, pc, tv, trade, battle, exchange(BattlePointCounter), guide(LoungeGuide)

    /// `lounge_facility_used`'s `facility` (spec 2026-12-11-lounge-usage-analytics); no counter or guest detail.
    var analyticsName: String {
        switch self {
        case .heal: "heal"
        case .shop: "shop"
        case .drinks: "drinks"
        case .pc: "pc"
        case .tv: "tv"
        case .trade: "trade"
        case .battle: "battle"
        case .exchange: "exchange"
        case .guide: "guide"
        }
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

    /// Room tiles (docs/specs/2026-12-01-lounge-one-room.md). The link receptionists are the original PCWOMAN2 and the
    /// nurse PCWOMAN1, each behind a counter; the BP clerks are the original D32 exchange clerks (BFSW2), across the
    /// Frontier counter on the left wall; the Mart clerk SHOPM1 stands across the Mart counter on the right wall.
    /// The drink cooler is prop 48 (shelf_fs04), which runs HGSS's vending machine
    /// (docs/specs/2026-12-01-lounge-vending-machine.md); the TV is checked facing north as std_tv is (field_control.c).
    static let all: [LoungeSpot] = [
        .init(floor: .first, target: .init(x: 15, z: 4), stand: .init(x: 15, z: 6), facing: .up, service: .heal,
              sheet: "lounge-actor-nurse", staffFacing: .down),
        // The PC beside the heal counter's end, a tile right of the nurse so it never hides her (spec D16).
        .init(floor: .first, target: .init(x: 17, z: 5), stand: .init(x: 17, z: 6), facing: .up, service: .pc,
              sheet: nil, staffFacing: .down),
        .init(floor: .first, target: .init(x: 7, z: 4), stand: .init(x: 7, z: 6), facing: .up, service: .trade,
              sheet: "lounge-actor-link-reception", staffFacing: .down),
        .init(floor: .first, target: .init(x: 11, z: 4), stand: .init(x: 11, z: 6), facing: .up, service: .battle,
              sheet: "lounge-actor-link-reception", staffFacing: .down),
        // D32 exchange service corner: scr_seq_D32_022 (items) above and scr_seq_D32_024 (TMs) below.
        .init(floor: .first, target: .init(x: 1, z: 6), stand: .init(x: 3, z: 6), facing: .left, service: .exchange(.items),
              sheet: "lounge-actor-bp-clerk", staffFacing: .right),
        .init(floor: .first, target: .init(x: 1, z: 8), stand: .init(x: 3, z: 8), facing: .left,
              service: .exchange(.technicalMachines), sheet: "lounge-actor-bp-clerk", staffFacing: .right),
        .init(floor: .first, target: .init(x: 18, z: 9), stand: .init(x: 16, z: 9), facing: .right, service: .shop,
              sheet: "lounge-actor-mart-clerk", staffFacing: .left),
    ] + (2...3).map {
        // The TV's two tiles (x 2…3, spec D15), both used from before the right one: the boy watching it stands before
        // the left.
        .init(floor: .first, target: .init(x: $0, z: 3), stand: .init(x: 3, z: 4), facing: .up, service: .tv,
              sheet: nil, staffFacing: .down)
    } + [
        // The vending machine against the east wall beside the PC (spec D16), used from before it.
        .init(floor: .first, target: .init(x: 18, z: 5), stand: .init(x: 18, z: 6), facing: .up, service: .drinks,
              sheet: nil, staffFacing: .down),
    ]
}

/// Where the player stands: floor, tile and facing. Services return to it unchanged.
struct LoungePlace: Equatable {
    var floor: LoungeFloor
    var tile: LoungeTile
    var facing: LoungeFacing

    /// A fresh entry: on the doormat, facing the heal counter, as the original's building arrival leaves you.
    static let entrance = LoungePlace(floor: .first, tile: .init(x: 15, z: 11), facing: .up)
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
    /// This visit's guests, each walking about its start tile.
    var guides: [LoungeWanderer]
    /// LCRandom's state for the guides.
    private var random: UInt32
    /// The link counters' walk in or out (LoungeEscort.swift); nil in the field.
    var escort: LoungeEscort?
    /// The nurse's heal while it plays (LoungeHealing); the field waits.
    var healing: LoungeHealing?

    init(place: LoungePlace, seed: UInt32 = 0, guides: [LoungeWanderer] = LoungeWanderer.visitors(round: 0)) {
        self.place = place
        self.guides = guides
        random = seed
        for index in self.guides.indices {
            self.guides[index].wait = LoungeWanderer.waits[LoungeWanderer.roll(&random) % LoungeWanderer.waits.count]
        }
    }

    /// Opening the Lounge from the menu: on the entrance mat while the field fades in (sub_020565FC → ov01_021EA128).
    /// `round` counts the visits, so each brings the next five guests (spec D6, D13); the two residents and the pet menu
    /// girl on a random free seat always come.
    static func entry(round: Int, johto: Bool = JohtoRelease.isEnabled) -> LoungeWalker {
        let seat = LoungeWanderer.helperSeats.randomElement() ?? LoungeWanderer.helperSeats[0]
        var walker = LoungeWalker(place: .entrance, seed: .random(in: .min ... .max),
                                  guides: LoungeWanderer.visitors(round: round) + LoungeWanderer.residents
                                      + [LoungeWanderer.petMenuHelper(seat: seat)] + (johto ? [LoungeWanderer.eggKeeper] : []))
        walker.arriving = 0
        return walker
    }

    /// A warp fades both screens to black and back in 6 one-frame master-brightness steps (FieldMap_FadeScreen →
    /// BeginNormalPaletteFade(…, 6, 1)); the values are the engine's 1/16 levels with its truncating fixed-point step.
    /// A doormat fades out on a south press without a step (sub_02056004), then stays black and reports `.left`.
    static let fadeOut = [2, 5, 7, 10, 13, 16]
    static let fadeIn = [13, 10, 8, 5, 2, 0]
    private(set) var leaving: Int?
    private(set) var arriving: Int?
    private(set) var hasLeft = false
    /// Frames since the player last stepped or turned, for the exit arrow's 16-frame nudge.
    private(set) var stillFrames = 0

    /// The warp is under way: input waits, as the original's transition task holds the field.
    var isWarping: Bool { leaving != nil || arriving != nil || hasLeft || escort != nil }
    var isWalking: Bool { stepFrom != nil || leaving != nil }
    var progress: Float { stepFrom == nil ? 0 : Float(stepFrame) / Float(stepFrames) }
    private var stepFrames: Int { running ? Self.framesPerRunStep : Self.framesPerStep }
    /// How dark the field is this frame, 0...1.
    var darkness: Double {
        if hasLeft { return 1 }
        if let escort { return escort.darkness }
        if let leaving { return Double(Self.fadeOut[leaving]) / 16 }
        if let arriving { return Double(Self.fadeIn[arriving]) / 16 }
        return 0
    }

    /// `enteredLink` once the escort has faded out behind a link counter's door.
    /// `healTaken` once the balls are handed over, `healDone` when the machine stops, `healBowed` after the bow.
    enum Event: Equatable { case use(LoungeSpot), left, enteredLink(LoungeService), healTaken, healDone, healBowed }

    /// The arrow over the doorway while the player stands on a doormat facing out (ov01_02200A08): the tile ahead,
    /// and whether this 16-frame phase nudges it 2 units further out (ov01_02209354).
    func exitArrow(layout: LoungeLayout) -> (tile: LoungeTile, nudged: Bool)? {
        guard !isWarping, stepFrom == nil, place.facing == .down, layout.isMat(place.floor, place.tile) else { return nil }
        return (place.tile.moved(.down), stillFrames / 16 % 2 == 1)
    }

    /// Whether the view should keep ticking frames: a step, a fade, the arrow's nudge or a guide on this floor.
    func needsFrames(layout: LoungeLayout) -> Bool {
        let isInside = escort?.stage == .inside
        return stepFrom != nil || leaving != nil || arriving != nil || exitArrow(layout: layout) != nil
            || escort != nil && !isInside || healing != nil || !hasLeft && !isInside && guides.contains { $0.floor == place.floor }
    }

    /// What a frame draws, so the frames that only count a wait down are not drawn again.
    var look: [Float] {
        [position.x, position.z, Float(frameRow), Float(frameColumn), Float(darkness), Float(stillFrames / 16),
         Float(gateAngle), Float(doorFrame), isPlayerVisible ? 1 : 0, Float(healing?.playerPicture ?? -1),
         Float(healing?.nursePicture ?? -1), Float(healing?.ballsShown ?? 0), Float(healing?.ballFrame ?? -1)]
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
        // The heal is a conversation: the guides wait with the rest of the field.
        if healing != nil { return advanceHealing() }
        advanceGuides(layout: layout)
        if escort != nil { return advanceEscort() }
        if let frame = leaving {
            guard frame + 1 == Self.fadeOut.count else { leaving = frame + 1; return nil }
            leaving = nil
            hasLeft = true
            return .left
        }
        // The last level is full brightness, so input returns on the frame that shows it.
        if let frame = arriving { arriving = frame + 2 < Self.fadeIn.count ? frame + 1 : nil }
        guard stepFrom != nil else { stillFrames += 1; return nil }
        stepFrame += 1
        guard stepFrame >= stepFrames else { return nil }
        stepFrom = nil; stepFrame = 0; cycle = (cycle + (self.running ? 1 : 2)) % 4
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
        guard layout.isFloor(place.floor, next),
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

    /// Drops any click route, arrow plan or step under way, for the escort taking over.
    mutating func clearRoute() {
        plan = []; goal = nil; destination = nil; runRequested = false
        stepFrom = nil; stepFrame = 0
    }

    /// An escort step: through the counter gate and the door, so it ignores the floor grid. `moves` false walks on
    /// the spot for a step's frames (WalkOnSpotNormalNorth).
    mutating func startEscortStep(_ facing: LoungeFacing, moves: Bool) {
        place.facing = facing
        stepFrom = place.tile
        if moves { place.tile = place.tile.moved(facing) }
        running = false
        cycle &= ~1
        stillFrames = 0
    }

    /// One frame of an escort step; true on the frame it ends.
    mutating func finishEscortStep() -> Bool {
        stepFrame += 1
        guard stepFrame >= Self.framesPerStep else { return false }
        stepFrom = nil; stepFrame = 0; cycle = (cycle + 2) % 4
        return true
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

    /// Breadth-first over floor tiles.
    static func route(from start: LoungeTile, to end: LoungeTile, floor: LoungeFloor, layout: LoungeLayout,
                      blocked: Set<LoungeTile> = []) -> [LoungeFacing]? {
        guard start != end else { return [] }
        guard layout.isFloor(floor, end) else { return nil }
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
