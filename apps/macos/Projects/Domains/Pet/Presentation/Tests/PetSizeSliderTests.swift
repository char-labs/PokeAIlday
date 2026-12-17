import Testing
@testable import PetPresentation

struct PetSizeSliderTests {
    /// The slider snaps to the 크게/작게 steps and never leaves 50%–300%.
    @Test func dragPositionsSnapToTheStepsInsideTheRange() {
        #expect(PetSizeSlider.snapped(fraction: 0) == 0.5)
        #expect(PetSizeSlider.snapped(fraction: 1) == 3)
        #expect(PetSizeSlider.snapped(fraction: -0.4) == 0.5)
        #expect(PetSizeSlider.snapped(fraction: 1.7) == 3)
        #expect(PetSizeSlider.snapped(fraction: 0.2) == 1) // 0.5 + 0.2 × 2.5 = 1.0
        #expect(PetSizeSlider.snapped(fraction: 0.23) == 1) // 1.075 rounds to the 1.0 step
        #expect(PetSizeSlider.snapped(fraction: 0.26) == 1.25) // 1.15 rounds to the 1.25 step
    }
}
