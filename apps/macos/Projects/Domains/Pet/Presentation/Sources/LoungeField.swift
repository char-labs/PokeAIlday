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

enum LoungeService: Equatable { case heal, shop, pc, trade, battle, exchange(BattlePointCounter) }

/// Someone or something to use from one tile, facing one way; across a counter where the original has one.
struct LoungeSpot: Equatable {
    let floor: LoungeFloor
    /// The staff member's or PC's own tile (what a click hits).
    let target: LoungeTile
    let stand: LoungeTile
    let facing: LoungeFacing
    let service: LoungeService
    /// Actor sheet in `HGSSLoungeArtwork/scenes`, nil for a PC.
    let sheet: String?
    let staffFacing: LoungeFacing

    /// Global tiles: Battle Tower lobby (0, 2), Pokémon Center (31, 0), Poké Mart (48, 4); B1F communication room (0, 0).
    /// Original events: Center nurse PCWOMAN1 (8, 11); Mart SHOPM1 (2, 6); B1F PCWOMAN2 (8, 4) and (12, 4); PCs from
    /// the terrain behaviour 0x83 at Center (11, 12) and B1F (15, 5). The BP clerks are the app's: the original D32
    /// exchange clerks (BFSW2) stand in the Pokéathlon Dome shop booths set into the lobby on both sides of its
    /// emblem, where the dome's clerks stand in theirs (D49R0101 (11, 8) and (36, 8), behind the counter row).
    static let all: [LoungeSpot] = [
        .init(floor: .first, target: .init(x: 39, z: 11), stand: .init(x: 39, z: 13), facing: .up, service: .heal,
              sheet: "lounge-actor-nurse", staffFacing: .down),
        .init(floor: .first, target: .init(x: 42, z: 12), stand: .init(x: 42, z: 13), facing: .up, service: .pc,
              sheet: nil, staffFacing: .down),
        .init(floor: .first, target: .init(x: 50, z: 10), stand: .init(x: 52, z: 10), facing: .left, service: .shop,
              sheet: "lounge-actor-mart-clerk", staffFacing: .right),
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
    ]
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

    var place: LoungePlace
    /// The step in progress: its start tile and frames done.
    private(set) var stepFrom: LoungeTile?
    private(set) var stepFrame = 0
    /// Alternates the left and right foot between steps.
    private(set) var steps = 0
    /// Directions still to walk, and the spot to use at the end.
    private(set) var plan: [LoungeFacing] = []
    private(set) var goal: LoungeSpot?

    init(place: LoungePlace) { self.place = place }

    /// Opening the Lounge from the menu: on the entrance mat while the field fades in (sub_020565FC → ov01_021EA128).
    static var entry: LoungeWalker {
        var walker = LoungeWalker(place: .entrance)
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
    var progress: Float { stepFrom == nil ? 0 : Float(stepFrame) / Float(Self.framesPerStep) }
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

    /// Whether the view should keep ticking frames: a step, a fade or the arrow's nudge.
    func needsFrames(layout: LoungeLayout) -> Bool {
        stepFrom != nil || leaving != nil || arriving != nil || exitArrow(layout: layout) != nil
    }

    /// An arrow press: face it and step if the tile is open; a step already under way finishes first.
    mutating func press(_ facing: LoungeFacing, layout: LoungeLayout) {
        guard !isWarping else { return }
        plan = [facing]; goal = nil
        if !isWalking { startNext(layout: layout) }
    }

    /// A click: walk around obstacles to the tile, or to a spot's stand tile and use it once there.
    /// Mid-step the route starts from the tile being entered, so the current step finishes first.
    mutating func walk(to tile: LoungeTile, layout: LoungeLayout) -> Event? {
        guard !isWarping else { return nil }
        let spot = LoungeSpot.all.first { $0.floor == place.floor && $0.target == tile }
        guard let route = Self.route(from: place.tile, to: spot?.stand ?? tile, floor: place.floor, layout: layout) else { return nil }
        plan = route
        goal = spot
        return isWalking ? nil : startNext(layout: layout)
    }

    /// One frame. Returns what happened when a step ends.
    mutating func advance(layout: LoungeLayout, held: (LoungeFacing) -> Bool = { _ in false }) -> Event? {
        if let frame = leaving {
            guard frame + 1 == Self.fadeOut.count else { leaving = frame + 1; return nil }
            leaving = nil
            if layout.isMat(place.floor, place.tile) { hasLeft = true; return .left }
            // Black: the other floor loads with the player on its stair, then walks one tile out.
            arriving = 0
            place = LoungePlace.arrival(from: place.floor)
            stepFrom = place.tile.moved(place.facing.opposite)
            return .changedFloor
        }
        // The last level is full brightness, so input returns on the frame that shows it.
        if let frame = arriving { arriving = frame + 2 < Self.fadeIn.count ? frame + 1 : nil }
        guard stepFrom != nil else { stillFrames += 1; return nil }
        stepFrame += 1
        guard stepFrame >= Self.framesPerStep else { return nil }
        stepFrom = nil; stepFrame = 0; steps += 1
        if layout.isStairs(place.floor, place.tile) {
            plan = []; goal = nil; leaving = 0
            return nil
        }
        if plan.isEmpty, held(place.facing) { plan = [place.facing] }
        return startNext(layout: layout)
    }

    /// Starts the next planned step, or uses the goal when the plan is done.
    @discardableResult
    private mutating func startNext(layout: LoungeLayout) -> Event? {
        guard !plan.isEmpty else {
            guard let spot = goal else { return nil }
            goal = nil
            guard place.floor == spot.floor, place.tile == spot.stand else { return nil }
            place.facing = spot.facing
            return .use(spot)
        }
        let facing = plan.removeFirst()
        if facing != place.facing { stillFrames = 0 }
        place.facing = facing
        // Any south press on a doormat leaves through it, whichever way the player faced (field_control.c).
        if facing == .down, layout.isMat(place.floor, place.tile) {
            plan = []; goal = nil; leaving = 0
            return nil
        }
        let next = place.tile.moved(facing)
        guard layout.isFloor(place.floor, next) || layout.isStairs(place.floor, next) else {
            plan = []; goal = nil
            return nil
        }
        stepFrom = place.tile
        place.tile = next
        stillFrames = 0
        return nil
    }

    /// Enter: the spot in front of the player, if this is its stand tile.
    var facingSpot: LoungeSpot? {
        LoungeSpot.all.first { $0.floor == place.floor && $0.stand == place.tile && $0.facing == place.facing }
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

    /// The sheet column: stand, or one of the two step frames in the first half of a step.
    var frameColumn: Int {
        guard stepFrom != nil, progress < 0.5 else { return 0 }
        return steps % 2 == 0 ? 1 : 3
    }

    /// Breadth-first over floor tiles; a stair may only end the route, since stepping on it changes floors.
    static func route(from start: LoungeTile, to end: LoungeTile, floor: LoungeFloor, layout: LoungeLayout) -> [LoungeFacing]? {
        guard start != end else { return [] }
        guard layout.isFloor(floor, end) || layout.isStairs(floor, end) else { return nil }
        var previous: [LoungeTile: (LoungeTile, LoungeFacing)] = [:]
        var queue = [start], head = 0
        while head < queue.count {
            let tile = queue[head]; head += 1
            for facing in LoungeFacing.allCases {
                let next = tile.moved(facing)
                guard next != start, previous[next] == nil else { continue }
                guard next == end || layout.isFloor(floor, next) else { continue }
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
