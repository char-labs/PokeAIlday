import Foundation
import Testing
@testable import PetPresentation

struct EvolutionSpriteSizingTests {
    @Test func evolvedSpriteNeverOccupiesLessAreaAcrossDifferentShapes() {
        let metrics: [String: SpriteDisplayMetrics] = [
            "Charmander": .init(size: .init(width: 40, height: 42), opaquePixels: 820),
            "Charmeleon": .init(size: .init(width: 68, height: 56), opaquePixels: 1_357),
            "Charizard": .init(size: .init(width: 89, height: 91), opaquePixels: 3_666),
            "Zubat": .init(size: .init(width: 53, height: 44), opaquePixels: 956),
            "Golbat": .init(size: .init(width: 111, height: 44), opaquePixels: 2_052)
        ]
        let canvas = CGSize(width: 112, height: 88)

        func displayedArea(_ name: String, opaque: Bool) -> CGFloat {
            let metric = metrics[name]!
            let size = metric.size
            let fit = min(canvas.width / size.width, canvas.height / size.height)
            let scale = EvolutionSpriteSizing.scale(for: name, canvas: canvas) { metrics[$0] }
            let pixels = opaque ? CGFloat(metric.opaquePixels) : size.width * size.height
            return pixels * fit * fit * scale * scale
        }

        for (from, to) in [("Charmander", "Charmeleon"), ("Charmeleon", "Charizard"), ("Zubat", "Golbat")] {
            #expect(displayedArea(to, opaque: false) >= displayedArea(from, opaque: false) * 1.09)
            #expect(displayedArea(to, opaque: true) >= displayedArea(from, opaque: true) * 1.09)
        }
    }
}
