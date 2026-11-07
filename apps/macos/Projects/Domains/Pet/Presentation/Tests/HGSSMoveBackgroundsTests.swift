import AppKit
import Testing
@testable import PetPresentation

private final class MoveBackgroundResources: NSObject {}

@MainActor
struct HGSSMoveBackgroundsTests {
    @Test func allOriginalTilemapsLoadWithTheirNativeDimensions() throws {
        let bundle = Bundle(for: MoveBackgroundResources.self)
        let catalog = try #require(HGSSMoveBackgrounds.load(bundle: bundle))
        #expect(catalog.resources.count == 50)
        for resource in catalog.resources.values {
            #expect(resource.variants.count == 3)
            for variant in resource.variants {
                let image = try #require(HGSSBackgroundImageCache.shared.image(name: variant.image, bundle: bundle))
                #expect(image.size.width == CGFloat(variant.width))
                #expect(image.size.height == CGFloat(variant.height))
            }
        }
    }
}
