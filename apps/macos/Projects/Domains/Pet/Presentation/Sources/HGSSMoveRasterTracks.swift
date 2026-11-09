import CoreGraphics
import Foundation

/// Native76: overlay07 27248/272D0 and unk_02014A08 14C60/14CBC.
/// HBlank changes BG3 scroll registers; Pokémon, HUD and other layers stay still.
struct HGSSMoveRasterTracks {
    struct Sample {
        let layer: Int
        /// One entry per original DS scanline, expressed in app pixels (2x).
        let offsets: [CGPoint]
        let active: Bool
    }
    static func duration(taskID: Int, args: [Int]) -> Int? {
        guard taskID == 76, let lifetime = args.first, (0...3600).contains(lifetime) else { return nil }
        return max(1, lifetime) + 1
    }
    static func sample(taskID: Int, args: [Int], at frame: Int) -> Sample? {
        guard let duration = duration(taskID: taskID, args: args), (0..<duration).contains(frame) else { return nil }
        var offsets = Array(repeating: CGPoint.zero, count: 192)
        guard frame >= 2, frame < duration - 1 else { return Sample(layer: 3, offsets: offsets, active: false) }
        // The first table becomes visible on the next frame. HBlank writes
        // after a scanline, so its value is visible on the following line.
        let phase = ((frame - 2) * 2) % 192
        for row in 1...160 {
            let index = (phase + row - 1) % 192
            let sine = HGSSParticleSimulation.sine((index * 341) & 65535)
            // Source14C60 rounds fx12, then arithmetic-shifts another12bits.
            let value = floor((sine * 131072 + 2048) / 16777216)
            offsets[row].x = value * 2
        }
        return Sample(layer: 3, offsets: offsets, active: true)
    }

    /// Background flag32: sixteen8-line strips, each with its own source speed.
    static func bands(at frame: Int, mirrored: Bool) -> [CGPoint] {
        let speeds = [32, 28, 24, 20, 16, 12, 8, 4, 4, 8, 12, 16, 20, 24, 28, 32]
        var result = Array(repeating: CGPoint.zero, count: 192)
        guard frame >= 0 else { return result }
        for row in 0..<128 {
            let value = Int16(truncatingIfNeeded: speeds[row / 8] * (frame + 1) * (mirrored ? -1 : 1))
            result[row].x = CGFloat(value) * 2
        }
        return result
    }
}
