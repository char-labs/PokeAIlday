import Foundation

/// Native33 writes selected16-colour banks in PLTTBUF_MAIN_BG, not an arbitrary screen plane.
/// Source23EB4/23E94, context defaultbank mask C36C, palette.c BeginPaletteFade.
struct HGSSMovePaletteTracks {
    struct Sample: Equatable {
        let bankMask: Int
        let rgb555: Int
        let amount: Int
        let completed: Bool
        var yieldsToPaletteCycle = false
        func affects(bank: Int) -> Bool { (0..<16).contains(bank) && bankMask & (1 << bank) != 0 }
    }
    static func duration33(args: [Int]) -> Int? {
        guard args.count >= 5, (0...2).contains(args[0]) else { return nil }
        let wait = Int(Int8(truncatingIfNeeded: args[1])), step = wait < 0 ? abs(wait) + 2 : 2
        let delta = abs((args[3] & 255) - (args[2] & 255))
        let advances = max(1, (delta + step - 1) / step)
        // The initialcolour is synchronous. First palette callback is nextframe;
        // the native task observes its completion one callback later.
        return 3 + (advances - 1) * (max(0, wait) + 1)
    }
    static func sample33(args: [Int], at age: Int, normalBankMask: Int = 0xff) -> Sample? {
        guard age >= 0, let duration = duration33(args: args) else { return nil }
        let wait = Int(Int8(truncatingIfNeeded: args[1])), step = wait < 0 ? abs(wait) + 2 : 2
        let start = args[2] & 255, end = args[3] & 255
        let advances = age == 0 ? 0 : 1 + (age - 1) / (max(0, wait) + 1)
        let moved = min(abs(end - start), advances * step)
        let mask = args[0] == 0 ? normalBankMask & 65535 : 1 << (args[0] == 1 ? 8 : 9)
        return Sample(bankMask: mask, rgb555: args[4] & 32767,
                      amount: start + (end >= start ? moved : -moved), completed: age >= duration - 1, yieldsToPaletteCycle: age == 0 || age >= duration)
    }

    /// Native74 nonzero: grayscale the CURRENT faded mainBG colours0…127.
    /// Zero restores original unfaded mainBG colours0…127 (256 bytes), not OBJ/3D.
    /// Source26C90→22FC4/22FF4 and22F7C. Keep this operation ordered with palette loads/fades.
    static func grayscaleRGB555(_ color: Int) -> Int {
        let r = color & 31, g = (color >> 5) & 31, b = (color >> 10) & 31
        let value = (76 * r + 151 * g + 29 * b) >> 8
        return value | (value << 5) | (value << 10)
    }
}
