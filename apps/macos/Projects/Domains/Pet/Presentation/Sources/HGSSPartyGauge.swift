import PetDomain
import SwiftUI

/// The trainer-battle party gauge (src/battle/party_gauge.c, start-of-battle type, middle position): an arrow bar
/// and six balls that roll in, overshoot and settle, then leave while fading. Positions are DS pixels; `frame`
/// counts original 30 Hz frames from the show or hide command.
enum HGSSPartyGauge {
    enum Ball: Equatable { case healthy, statused, fainted, empty }

    struct Side: Equatable {
        let isPlayer: Bool
        var arrowX: CGFloat
        var alpha = 1.0
        var balls: [(x: CGFloat, cell: Int)]
        static func == (a: Side, b: Side) -> Bool {
            a.isPlayer == b.isPlayer && a.arrowX == b.arrowX && a.alpha == b.alpha
                && a.balls.map(\.x) == b.balls.map(\.x) && a.balls.map(\.cell) == b.balls.map(\.cell)
        }
    }

    static func balls(for party: [GamePokemon], count: Int? = nil) -> [Ball] {
        let filled = count.map { Array(repeating: Ball.healthy, count: min(6, $0)) }
            ?? party.prefix(6).map { $0.hp == 0 ? .fainted : $0.status != nil ? .statused : .healthy }
        return filled + Array(repeating: .empty, count: 6 - filled.count)
    }

    static func arrowY(isPlayer: Bool) -> CGFloat { isPlayer ? 120 : 56 }
    static func ballY(isPlayer: Bool) -> CGFloat { arrowY(isPlayer: isPlayer) - 6 }

    /// NANR sequences 0–5: theirs roll 0,7,6…1, ours 0,1…7; statused +8, fainted +16; empty is cell 24.
    static func cell(_ ball: Ball, isPlayer: Bool, roll: Int) -> Int {
        let base: Int
        switch ball {
        case .empty: return 24
        case .healthy: base = 0
        case .statused: base = 8
        case .fainted: base = 16
        }
        let step = ((roll % 8) + 8) % 8
        return base + (isPlayer ? step : (8 - step) % 8)
    }

    private static func ceilDiv(_ a: Int, _ b: Int) -> Int { (a + b - 1) / b }
    private static func overflow(_ slot: Int, isPlayer: Bool) -> Int { isPlayer ? 156 + 15 * slot : 100 - 15 * slot }
    private static func end(_ slot: Int, isPlayer: Bool) -> Int { isPlayer ? 162 + 16 * slot : 94 - 16 * slot }
    private static func delay(_ slot: Int) -> Int { 3 * slot + 5 }
    private static func arrival(_ slot: Int, isPlayer: Bool) -> Int {
        let distance = isPlayer ? 276 - overflow(slot, isPlayer: true) : overflow(slot, isPlayer: false) + 20
        return delay(slot) - 1 + ceilDiv(distance, 18)
    }
    /// The last ball to arrive releases all six back toward their places, 6 px per frame.
    static func settled(isPlayer: Bool) -> Int {
        let all = (0..<6).map { arrival($0, isPlayer: isPlayer) }.max() ?? 0
        return all + 1 + (0..<6).map { ceilDiv(abs(end($0, isPlayer: isPlayer) - overflow($0, isPlayer: isPlayer)), 6) }.max()!
    }

    /// Task_ShowArrow and Task_ShowPokeballs_StartOfBattle.
    static func show(_ party: [Ball], isPlayer: Bool, frame: Int) -> Side {
        let arrow = isPlayer ? max(224, 352 - 18 * (frame + 1)) : min(32, -96 + 18 * (frame + 1))
        let released = (0..<6).map { arrival($0, isPlayer: isPlayer) }.max()! + 1
        let balls = party.enumerated().map { slot, ball -> (x: CGFloat, cell: Int) in
            let moved = frame - delay(slot) + 1
            let start = isPlayer ? 276 : -20
            guard moved > 0 else { return (CGFloat(start), cell(ball, isPlayer: isPlayer, roll: 0)) }
            let peak = overflow(slot, isPlayer: isPlayer), rest = end(slot, isPlayer: isPlayer)
            if frame < released {
                let x = isPlayer ? max(peak, start - 18 * moved) : min(peak, start + 18 * moved)
                return (CGFloat(x), cell(ball, isPlayer: isPlayer, roll: moved))
            }
            let back = frame - released + 1
            let x = isPlayer ? min(rest, peak + 6 * back) : max(rest, peak - 6 * back)
            let resting = x == rest
            return (CGFloat(x), resting ? cell(ball, isPlayer: isPlayer, roll: 0) : cell(ball, isPlayer: !isPlayer, roll: back))
        }
        return Side(isPlayer: isPlayer, arrowX: CGFloat(arrow), balls: balls)
    }

    /// Task_HidePartyArrow and Task_HidePokeballs_StartOfBattle; nil once the arrow has faded out.
    static func hide(_ party: [Ball], isPlayer: Bool, frame: Int) -> Side? {
        let shown = show(party, isPlayer: isPlayer, frame: 1000)
        let steps = max(0, frame - 3)
        guard steps < 16 else { return nil }
        let direction: CGFloat = isPlayer ? -1 : 1
        var side = shown
        side.arrowX += direction * CGFloat(4 * steps)
        side.alpha = Double(16 - steps) / 16
        side.balls = party.enumerated().map { slot, ball in
            let moved = max(0, frame - (4 + 3 * slot) + 1)
            return (shown.balls[slot].x + direction * CGFloat(12 * moved), cell(ball, isPlayer: isPlayer, roll: moved))
        }
        return side
    }
}

struct HGSSPartyGaugeView: View {
    let side: HGSSPartyGauge.Side
    let bundle: Bundle

    var body: some View {
        if let gauge = HGSSGymLeaderArtwork.load(bundle: bundle)?.partyGauge {
            let arrowCell = side.isPlayer ? 26 : 25
            ZStack(alignment: .topLeading) {
                if arrowCell < gauge.cells.count {
                    HGSSArtworkCell(cell: gauge.cells[arrowCell], x: side.arrowX, y: HGSSPartyGauge.arrowY(isPlayer: side.isPlayer), bundle: bundle)
                }
                ForEach(Array(side.balls.enumerated()), id: \.offset) { _, ball in
                    if ball.cell < gauge.cells.count {
                        HGSSArtworkCell(cell: gauge.cells[ball.cell], x: ball.x, y: HGSSPartyGauge.ballY(isPlayer: side.isPlayer), bundle: bundle)
                    }
                }
            }
            .frame(width: 512, height: 288, alignment: .topLeading)
            .opacity(side.alpha)
            .allowsHitTesting(false)
        }
    }
}
