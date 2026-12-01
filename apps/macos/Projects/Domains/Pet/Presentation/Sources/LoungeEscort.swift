/// The link counters' escort (docs/specs/2026-12-01-lounge-one-room.md), as the original's wireless reception walks
/// the player in (scr_seq_0004 _0ABA…_0C04, pinned e1d5a46) and back out (_0222, _0288, _02A0): a sidestep to the
/// counter gate, the gate opens (c_pc04_op), two steps, it closes, a step, the back door opens (p_door_op), a step in,
/// the player hides, the door closes and the field fades out. The screen opens then; closing it plays the way out.
/// No sound plays (spec D1). The converter checks the door numbers against the original animations.
struct LoungeEscort: Equatable {
    enum Stage: Equatable {
        /// One walking step, or the turn on the spot (WalkOnSpotNormalNorth), each a walking step's frames.
        case step(LoungeFacing), turnOnSpot(LoungeFacing)
        case gateOpening, gateClosing, doorOpening, doorClosing
        /// The player hides or shows at once (SetInvisible, SetVisible).
        case hide, show
        case fadeOut, inside, fadeIn
    }

    /// Both door animations run 10 frames (a/1/0/6 219, 220, 35, 36).
    static let doorFrames = 10
    /// The gate turns 10° a frame (c_pc04_op).
    static let gateDegreesPerFrame = 10.0
    /// The back door's row; the escort walks the counter's column from the plaza row below the counter to it.
    static let doorRow = 2

    static let goingIn: [Stage] = [.step(.right), .turnOnSpot(.up), .gateOpening, .step(.up), .step(.up), .gateClosing,
                                   .step(.up), .doorOpening, .step(.up), .hide, .doorClosing, .fadeOut, .inside]
    static let comingOut: [Stage] = [.fadeIn, .doorOpening, .show, .step(.down), .step(.down), .doorClosing,
                                     .gateOpening, .step(.down), .step(.down), .gateClosing]

    let service: LoungeService
    /// The counter's gate and door column: one east of the stand, as the sidestep (_0BDC) goes.
    let column: Int
    var script: [Stage]
    var index = 0
    /// Frames into a door or fade stage.
    var frame = 0
    /// The gate's and the door's animation frame, 0 closed … 9 open; they hold between stages.
    var gateFrame = 0
    var doorFrame = 0
    var isHidden = false

    var stage: Stage { script[index] }
}

extension LoungeWalker {
    /// After the receptionist's line: walk in through this counter. Only the link counters escort.
    mutating func startEscort(_ spot: LoungeSpot) {
        guard escort == nil, spot.service == .trade || spot.service == .battle else { return }
        clearRoute()
        escort = LoungeEscort(service: spot.service, column: spot.stand.x + 1, script: LoungeEscort.goingIn)
        beginEscortStage()
    }

    /// The link screen closed: walk back out from the door, facing down. A walk-in cut short by a notification's screen
    /// walks out too, so it does not open the screen again. Without an escort, nothing changes (a screen opened from a
    /// notification returns to the Lounge as it was).
    mutating func comeOut() {
        guard var escort, escort.script == LoungeEscort.goingIn else { return }
        clearRoute()
        escort.script = LoungeEscort.comingOut
        escort.index = 0
        escort.frame = 0
        place = LoungePlace(floor: place.floor, tile: .init(x: escort.column, z: LoungeEscort.doorRow), facing: .down)
        self.escort = escort
        beginEscortStage()
    }

    var gateAngle: Double { Double(escort?.gateFrame ?? 0) * LoungeEscort.gateDegreesPerFrame }
    var doorFrame: Int { escort?.doorFrame ?? 0 }
    var isPlayerVisible: Bool { !(escort?.isHidden ?? false) }

    /// One frame of the escort; `.enteredLink` once the fade out ends.
    mutating func advanceEscort() -> Event? {
        guard var escort else { return nil }
        switch escort.stage {
        case .step, .turnOnSpot:
            guard finishEscortStep() else { return nil }
        case .gateOpening, .gateClosing, .doorOpening, .doorClosing:
            escort.frame += 1
            guard escort.frame >= LoungeEscort.doorFrames else {
                escort.pose()
                self.escort = escort
                return nil
            }
            self.escort = escort
        case .fadeOut, .fadeIn:
            escort.frame += 1
            self.escort = escort
            guard escort.frame >= LoungeWalker.fadeOut.count else { return nil }
        case .inside, .hide, .show:
            return nil
        }
        return nextEscortStage()
    }

    private mutating func nextEscortStage() -> Event? {
        guard var escort else { return nil }
        escort.index += 1
        escort.frame = 0
        guard escort.index < escort.script.count else {
            self.escort = nil
            return nil
        }
        self.escort = escort
        beginEscortStage()
        return self.escort?.stage == .inside ? .enteredLink(escort.service) : nil
    }

    /// Starts the current stage; the instant ones pass straight on.
    private mutating func beginEscortStage() {
        guard var escort else { return }
        switch escort.stage {
        case .step(let facing): startEscortStep(facing, moves: true)
        case .turnOnSpot(let facing): startEscortStep(facing, moves: false)
        case .gateOpening, .gateClosing, .doorOpening, .doorClosing:
            escort.pose()
            self.escort = escort
        case .hide, .show:
            escort.isHidden = escort.stage == .hide
            self.escort = escort
            _ = nextEscortStage()
        case .fadeOut, .inside, .fadeIn: break
        }
    }
}

extension LoungeEscort {
    /// The gate or door at this stage's frame: opening counts up, closing down.
    mutating func pose() {
        switch stage {
        case .gateOpening: gateFrame = frame
        case .gateClosing: gateFrame = Self.doorFrames - 1 - frame
        case .doorOpening: doorFrame = frame
        case .doorClosing: doorFrame = Self.doorFrames - 1 - frame
        default: break
        }
    }

    /// The escort's darkness this frame, 0...1, in the field fade's levels.
    var darkness: Double {
        switch stage {
        case .fadeOut: Double(LoungeWalker.fadeOut[min(frame, LoungeWalker.fadeOut.count - 1)]) / 16
        case .inside: 1
        case .fadeIn: Double(LoungeWalker.fadeIn[min(frame, LoungeWalker.fadeIn.count - 1)]) / 16
        default: 0
        }
    }
}
