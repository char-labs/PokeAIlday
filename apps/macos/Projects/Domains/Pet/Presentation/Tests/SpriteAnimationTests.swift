import AppKit
import Testing
@testable import PetPresentation

@MainActor
struct SpriteAnimationTests {
    private final class Resources {}

    @Test func sharedDecoderPreservesNativeCanvasTimingAndReload() throws {
        let bundle = Bundle(for: Resources.self)
        let animation = try #require(SpriteAnimation.load(name: "hgss-front-animated-006", directory: "BattleSprites", bundle: bundle))
        #expect(animation.image(tick: -1).size == NSSize(width: 84, height: 84))
        #expect(animation === SpriteAnimation.load(name: "hgss-front-animated-006", directory: "BattleSprites", bundle: bundle))
        let initial = animation.image(tick: 0).tiffRepresentation
        SpriteAnimation.cache.removeAllObjects()
        let reloaded = try #require(SpriteAnimation.load(name: "hgss-front-animated-006", directory: "BattleSprites", bundle: bundle))
        #expect(reloaded !== animation)
        #expect(reloaded.image(tick: 0).tiffRepresentation == initial)
        #expect(SpriteAnimation.load(name: "absent", directory: "BattleSprites", bundle: bundle) == nil)
    }

    @Test func frameSelectionHonorsEachDelayAndWraps() {
        let first = NSImage(size: NSSize(width: 1, height: 1))
        let second = NSImage(size: NSSize(width: 2, height: 2))
        let animation = SpriteAnimation(frames: [first, second], durations: [0.1, 0.2])
        #expect(animation.image(tick: -1) === first)
        #expect(animation.image(tick: 5) === first)
        #expect(animation.image(tick: 6) === second)
        #expect(animation.image(tick: 17) === second)
        #expect(animation.image(tick: 19) === first)
    }
}
