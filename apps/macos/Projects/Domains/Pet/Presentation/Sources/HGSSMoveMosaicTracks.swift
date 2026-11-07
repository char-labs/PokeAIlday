import Foundation

/// Native69: enable OBJ mosaic on a Pokémon-copy slot, then update hardware MOSAIC.
/// Source25F94/25F18. The constructor calls the first update synchronously.
struct HGSSMoveMosaicTracks {
    struct Sample: Equatable {
        let slot: Int
        /// Hardware MOSAIC stores dimensions minus one; the register persists after cleanup.
        let width: Int
        let height: Int
        let animationTick: Int
        let active: Bool
        let visible = true
        let mosaicEnabled = true
    }
    static func duration(taskID: Int, args: [Int]) -> Int? {
        guard taskID == 69, args.count >= 4 else { return nil }
        let step = Int(Int16(truncatingIfNeeded: args[1])), bound = step < 0 ? 0 : 15
        var x = args[2], y = args[3]
        for callback in 0...32 {
            if x == bound || y == bound { return callback + 1 }
            guard step != 0 else { return nil }
            let next = x + step
            if step < 0 ? next <= 0 : next >= 15 { x = bound; y = bound }
            else { x = next; y += step }
        }
        return nil
    }
    static func sample(taskID: Int, args: [Int], at age: Int) -> Sample? {
        guard age >= 0, let duration = duration(taskID: taskID, args: args) else { return nil }
        let step = Int(Int16(truncatingIfNeeded: args[1])), bound = step < 0 ? 0 : 15
        var x = args[2], y = args[3], ticks = 0
        for _ in 0...min(age, duration - 1) {
            if x == bound || y == bound { break }
            let next = x + step
            if step < 0 ? next <= 0 : next >= 15 { x = bound; y = bound }
            else { x = next; y += step }
            ticks += 1
        }
        // strb to0400004D truncates packed fields, including atypical cross-nibble input.
        let packed = ((y << 4) | x) & 255
        return Sample(slot: args[0], width: (packed & 15) + 1, height: (packed >> 4) + 1,
                      animationTick: ticks, active: age < duration - 1)
    }
}
