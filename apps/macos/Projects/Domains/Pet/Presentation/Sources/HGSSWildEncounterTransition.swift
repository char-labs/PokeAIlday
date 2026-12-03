import SwiftUI

/// HGSS's wild-battle transition in tall grass (pret/pokeheartgold e1d5a46, encounter effect 0 by day and 1 at night:
/// `ov01_021F0D20` picks it, `ov120_0225FA74` plays it). The screen flashes twice through master brightness
/// (`ov01_021EFD3C`: 0 → ±16 in three steps and back, white by day, black at night), then 24 pairs of 32 × 32 cells turn
/// black (`ov120_0225F318`): each frame one cell from the order table and its point-symmetric partner start a bar that
/// grows from the cell's centre to full width over four frames (`ov120_0225F08C`). Frames are game frames and
/// coordinates are on the 256 × 192 DS screen.
struct HGSSWildEncounterTransition: Equatable {
    struct Frame: Equatable {
        /// Master brightness, −16 (black) … 16 (white).
        var brightness: Int
        /// Black bars on the 256 × 192 screen.
        var bars: [CGRect]
    }

    /// `GF_RTC_GetTimeOfDayByHour`: 20:00–3:59 is night or late night, which take effect 1.
    static func isNight(hour: Int) -> Bool { hour >= 20 || hour < 4 }

    let night: Bool

    /// One game frame: the main loop waits for two V-blanks a frame (`src/main.c` `main`), so tasks and brightness
    /// steps run at 30 fps (user request 2026-12-03: the transition at the original 1.0× pace).
    static let frameNanoseconds: Int64 = 33_333_333

    /// Flash steps as the brightness task writes them (`ov01_021EFD3C`): an idle first frame, then for each of two flashes
    /// one set-up frame and four steps up, one set-up frame and four steps down. Set-up frames keep the last value.
    private static let flash = [0, 0, 0, 5, 10, 16, 16, 16, 11, 6, 0, 0, 0, 5, 10, 16, 16, 16, 11, 6, 0]
    /// The flash task reports done on the next frame, the effect task sees it one frame later and sets up the window a
    /// frame after that (`ov120_0225FA74` cases 2 and 3).
    private static let barsStart = flash.count + 3
    private static let pairs = 24
    private static let growFrames = 4
    /// Day order (`ov120_0226032C`) and night order (`ov120_022602FC`); the partner of cell `c` is `47 - c`.
    private static let dayOrder = [0, 1, 2, 3, 4, 5, 6, 7, 15, 14, 13, 12, 11, 10, 9, 8, 16, 17, 18, 19, 20, 21, 22, 23]
    private static let nightOrder = [7, 6, 5, 4, 3, 2, 1, 0, 8, 9, 10, 11, 12, 13, 14, 15, 23, 22, 21, 20, 19, 18, 17, 16]

    /// The last bar reaches full width on this frame; the screen is black from here on.
    static let totalFrames = barsStart + pairs - 1 + growFrames

    func frame(at tick: Int) -> Frame {
        let sign = night ? -1 : 1
        let brightness = tick < Self.flash.count ? Self.flash[max(0, tick)] * sign : 0
        let call = tick - Self.barsStart
        guard call >= 0 else { return Frame(brightness: brightness, bars: []) }
        let order = night ? Self.nightOrder : Self.dayOrder
        var bars: [CGRect] = []
        for pair in 0..<min(Self.pairs, call + 1) {
            let halfWidth = CGFloat(min(Self.growFrames, call - pair) * 4)
            guard halfWidth > 0 else { continue }
            for cell in [order[pair], 47 - order[pair]] {
                let centre = CGPoint(x: CGFloat(cell % 8 * 32 + 16), y: CGFloat(cell / 8 * 32 + 16))
                bars.append(CGRect(x: centre.x - halfWidth, y: centre.y - 16, width: halfWidth * 2, height: 32))
            }
        }
        return Frame(brightness: brightness, bars: bars)
    }
}

/// The transition over a screen twice the DS size (512 × 384): the bars at 2×, the brightness as a white or black veil.
struct HGSSWildEncounterTransitionView: View {
    let frame: HGSSWildEncounterTransition.Frame

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 256
            for bar in frame.bars {
                context.fill(Path(CGRect(x: bar.minX * scale, y: bar.minY * scale, width: bar.width * scale, height: bar.height * scale)),
                             with: .color(.black))
            }
            if frame.brightness != 0 {
                context.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .color((frame.brightness > 0 ? Color.white : .black).opacity(Double(abs(frame.brightness)) / 16)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
