import CoreGraphics

/// Sprite native8, constructor2E020/callback2DEEC, path2DE30.
/// Pokepic palette updates occur after the native owner in DrawAll; fade endpoints
/// are rendered before ResumePaletteFade observes completion on the next callback.
enum HGSSMoveForesightTracks {
    static let duration = 107
    struct Frame: Equatable {
        let offset: CGPoint
        let spriteVisible: Bool
        let alphaA: Int?
        let alphaB: Int?
        let targetWhite: Int
    }
    static func frame(at age: Int) -> Frame? {
        guard (0..<duration).contains(age) else { return nil }
        let segments = [(40,40),(0,-80),(-80,80),(0,-80),(80,80),(-40,-40)]
        let segment = min(5, age / 14), local = age % 14
        var x = 0, y = 0
        for index in 0..<segment { x += segments[index].0; y += segments[index].1 }
        let step = age >= 84 ? 8 : min(8, max(0, local - 4))
        x += segments[segment].0 * step / 8; y += segments[segment].1 * step / 8
        let fadeStep = max(0, min(16, age - 82))
        let white = age < 84 ? 0 : age < 95 ? min(10, age - 84) : max(0, 10 - (age - 95))
        return Frame(offset: CGPoint(x: x * 2, y: y * 2), spriteVisible: age < 100,
            alphaA: age < 83 ? nil : 16 - fadeStep, alphaB: age < 83 ? nil : fadeStep, targetWhite: white)
    }
}
