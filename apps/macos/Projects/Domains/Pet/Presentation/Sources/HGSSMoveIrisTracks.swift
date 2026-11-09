import Foundation

/// Native41 FakeOut252: WIN0 closes over BG3 while main BG palettes fade white and back.
/// Source30600/3049C,31EC0 and PaletteData_BeginPaletteFade (main BG, priority UInt32.max-1).
struct HGSSMoveIrisTracks {
    struct Sample: Equatable {
        let windowEnabled: Bool
        let left: Int
        let right: Int
        let top = 0
        let bottom = 191
        let insidePlanes = 0x1f
        let outsidePlanes = 0x37
        /// Main BG palette buffer only: affects BG1/2/3, not3D Pokémon/OBJ.
        let palettePlanes = 0x0e
        let paletteRGB555 = 32767
        let paletteAmount: Int
        let completed: Bool
    }
    static func duration(taskID: Int) -> Int? { taskID == 41 ? 29 : nil }
    static func sample(taskID: Int, at age: Int) -> Sample? {
        guard taskID == 41, age >= 0 else { return nil }
        let enabled = age < 18
        let left: Int, right: Int
        if age < 9 { left = 0; right = 255 }
        else {
            let steps = min(8, age - 8)
            let fixed = 127 * 4096 + HGSSMoveFixedMath.increment(delta: -127, count: 8) * steps
            let value = fixed >> 12
            left = 127 - value; right = 128 + value
        }
        let amount: Int
        if age < 9 { amount = 0 }
        else if age < 20 { amount = min(16, (age - 9) * 2) }
        else { amount = max(0, 16 - (age - 19) * 2) }
        return Sample(windowEnabled: enabled, left: left, right: right, paletteAmount: amount, completed: age >= 28)
    }
}
