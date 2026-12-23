import Foundation
import PetDomain

/// The nurse's heal as HGSS plays it (docs/specs/2026-12-01-lounge-center-heal-animation.md; pinned e1d5a46
/// scr_seq_0003 _01AA…_02B2 and asm/overlay_02_02248728.s PokecenterAnimRun): the heal pose hands the balls over, one
/// ball per Pokémon goes on the machine's tray, the balls and the monitor blink, the nurse faces back, and after the
/// result line the player takes the balls and the nurse bows. Frames are the field's 30 Hz ones, two Lounge ticks
/// each. No sound plays (spec D1 of docs/specs/2026-12-01-lounge-one-room.md); the wait keeps the jingle's place.
struct LoungeHealing: Equatable {
    enum Stage: Equatable {
        /// PlayerGive (MapObjectMovementCmd102: animation 0 for 21 frames).
        case give
        /// "OK, I'll take your Pokémon": the nurse faces west and a ball goes on the tray every 14 frames
        /// (PokecenterAnimRun states 1 and 2: place, then 13 frames).
        case balls
        /// The balls' pc_mb and the monitor's pc_moni texture patterns, and the jingle in the original.
        case machine
        /// The nurse faces south and the result line shows; waits for it to be read.
        case result
        /// PlayerReceive (MapObjectMovementCmd104: animation 1 for 21 frames).
        case receive
        /// NurseJoyBow (MapObjectMovementCmd100: the bow for 8 frames, then south) and Delay4.
        case bow
    }

    static let ticksPerFrame = 2
    static let poseFrames = 21
    static let framesPerBall = 14
    /// IsFanfarePlaying and both patterns' ends: pc_moni's 73 frames outlast pc_mb's 68 and SEQ_ME_ASA (223 ticks at
    /// tempo 132, about 64 frames).
    static let machineFrames = 73
    static let bowFrames = 8
    static let restFrames = 4
    /// Each heal pose picture holds 4 frames (mmodel_00000291: texture keys every 4 frames).
    static let framesPerPicture = 4
    /// pcwoman1.17, the bow (mmodel_00000288: frame 64 shows texture 8, the 17th by name).
    static let bowPicture = 16

    let balls: Int
    var stage: Stage = .give
    /// Ticks into the stage.
    var tick = 0

    init(balls: Int) { self.balls = min(max(balls, 0), 6) }

    /// pc_moni's picture on the idle heal machine's screen (docs/specs/2026-12-03-lounge-heal-machine-charge.md): dim
    /// under half the charge, the middle picture from half, and the brightest only when the heal is ready. It never
    /// shows off, so an empty charge still reads as a machine at work.
    static func idleMonitorPicture(_ progress: Double) -> Int { progress >= 1 ? 3 : progress >= 0.5 ? 2 : 1 }

    /// What the nurse says of a charge that is not full yet: how far it is in words, never the numbers behind it.
    static func chargeLine(_ progress: Double) -> String {
        switch progress {
        case ..<0.2: L10n.t("회복 기계가 이제 막\n충전을 시작했습니다.")
        case ..<0.5: L10n.t("회복 기계가 충전되고 있습니다.\n아직 절반은 되지 않았습니다.")
        case ..<0.8: L10n.t("회복 기계가\n절반 넘게 충전됐습니다.")
        default: L10n.t("회복 기계가 거의 다 충전됐습니다.\n조금만 더 기다려 주십시오.")
        }
    }

    var isRunning: Bool { stage != .result }
    private var frame: Int { tick / Self.ticksPerFrame }

    private var stageTicks: Int? {
        let frames = switch stage {
        case .give, .receive: Self.poseFrames
        case .balls: Self.framesPerBall * balls
        case .machine: Self.machineFrames
        case .bow: Self.bowFrames + Self.restFrames
        case .result: 0
        }
        return stage == .result ? nil : frames * Self.ticksPerFrame
    }

    /// The heal pose's picture (sheet index), or nil when the player shows the walking sheet again.
    var playerPicture: Int? {
        let shown = min(frame / Self.framesPerPicture, 5)
        switch stage {
        case .give: return shown
        case .balls, .machine, .result: return 5
        case .receive: return 6 + shown
        case .bow: return nil
        }
    }

    /// The nurse's picture: her facing's standing picture (row × 4) or the bow.
    var nursePicture: Int {
        switch stage {
        case .balls, .machine: LoungeFacing.left.rawValue * 4
        case .bow where frame < Self.bowFrames: Self.bowPicture
        default: LoungeFacing.down.rawValue * 4
        }
    }

    var ballsShown: Int {
        switch stage {
        case .balls: min(frame / Self.framesPerBall + 1, balls)
        case .machine: balls
        default: 0
        }
    }

    /// The pattern frames while the machine runs; nil shows the models' own first picture.
    var ballFrame: Int? { stage == .machine ? frame : nil }
    var monitorFrame: Int? { stage == .machine ? frame : nil }

    /// One tick; the event a stage's end brings.
    mutating func advance() -> LoungeWalker.Event? {
        guard let ticks = stageTicks else { return nil }
        tick += 1
        guard tick >= ticks else { return nil }
        tick = 0
        switch stage {
        case .give:
            stage = balls > 0 ? .balls : .machine
            return .healTaken
        case .balls: stage = .machine
        case .machine:
            stage = .result
            return .healDone
        case .receive: stage = .bow
        case .bow: return .healBowed
        case .result: break
        }
        return nil
    }
}

extension LoungeWalker {
    /// YES to the nurse: the heal pose hands over `balls` Pokémon.
    mutating func startHealing(balls: Int) {
        clearRoute()
        healing = LoungeHealing(balls: balls)
    }

    /// The result line was read: the player takes the balls back and the nurse bows.
    mutating func handBack() {
        guard healing?.stage == .result else { return }
        healing?.stage = .receive
        healing?.tick = 0
    }

    mutating func advanceHealing() -> Event? {
        let event = healing?.advance()
        if event == .healBowed { healing = nil }
        return event
    }
}

/// lounge-heal.json from scripts/convert-hgss-lounge-scenes.py: machine_pc02's place, the six ball spots
/// (ov02_02253D90) and the two texture patterns (a/1/0/6 members 7 and 8).
struct HGSSLoungeHeal: Decodable {
    struct Pattern: Decodable {
        let frames: Int
        /// [frame, texture index]: each texture holds until the next key.
        let keys: [[Int]]
        let textures: [String]
        /// The model's own material, which shows the first texture.
        let material: String

        func texture(at frame: Int) -> Int { keys.last { $0[0] <= frame }?[1] ?? 0 }
    }

    let anchor: [Float]
    let offsets: [[Float]]
    let ball: Pattern
    let monitor: Pattern

    static func load(bundle: Bundle) -> HGSSLoungeHeal? {
        guard let url = HGSSLoungeArtwork.url("lounge-heal", "json", bundle: bundle),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
