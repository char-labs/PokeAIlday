import AppKit
import Testing
@testable import PetPresentation

struct PetDisplayPreferencesTests {
    private func defaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "pet-display-\(UUID().uuidString)"))
    }

    @Test func petScaleStepsByQuarterAndStopsAtTheLimits() throws {
        let defaults = try defaults()
        #expect(PetDisplayPreferences.petScale(in: defaults) == 1)
        PetDisplayPreferences.stepPetScale(by: 1, in: defaults)
        #expect(PetDisplayPreferences.petScale(in: defaults) == 1.25)
        for _ in 0..<20 { PetDisplayPreferences.stepPetScale(by: 1, in: defaults) }
        #expect(PetDisplayPreferences.petScale(in: defaults) == 3)
        for _ in 0..<20 { PetDisplayPreferences.stepPetScale(by: -1, in: defaults) }
        #expect(PetDisplayPreferences.petScale(in: defaults) == 0.5)
        #expect(PetSurfaceMetrics.size(hasPokemon: true, scale: 3) == CGSize(width: 432, height: 432))
        #expect(PetSurfaceMetrics.size(hasPokemon: true, scale: 9) == CGSize(width: 432, height: 432))
    }

    @Test func commandPlusAndMinusAreTheOnlyScaleShortcuts() throws {
        func key(_ characters: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                          context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                          isARepeat: false, keyCode: 0))
        }
        typealias Presenter = PetDisplayShortcut
        #expect(Presenter.steps(for: try key("=", .command)) == 1)
        #expect(Presenter.steps(for: try key("+", [.command, .shift])) == 1)
        #expect(Presenter.steps(for: try key("-", .command)) == -1)
        #expect(Presenter.steps(for: try key("-", [])) == nil)
        #expect(Presenter.steps(for: try key("=", [.command, .option])) == nil)
    }

    @Test func panelZoomFitsTheScreenAndRemembersTheTopLeftCorner() throws {
        let defaults = try defaults()
        let unscaled = CGSize(width: 532, height: 432)
        // 14" MacBook Pro default: 1512×982pt, about 870pt left under the menu bar and Dock.
        let laptop = CGRect(x: 0, y: 70, width: 1512, height: 870)
        #expect(PetDisplayPreferences.clampedZoom(2.4, baseScale: 0.625, unscaled: unscaled, visibleFrame: laptop) == 2.4)
        let battle = CGSize(width: 532, height: 816)
        let fitted = PetDisplayPreferences.clampedZoom(2.4, baseScale: 0.5, unscaled: battle, visibleFrame: laptop)
        #expect(battle.height * 0.5 * fitted <= laptop.height)

        let frame = CGRect(x: 100, y: 300, width: 532 * 0.625 * 1.5, height: 432 * 0.625 * 1.5)
        PetDisplayPreferences.savePanel(frame: frame, baseScale: 0.625, unscaledWidth: 532, in: defaults)
        #expect(abs(PetDisplayPreferences.panelZoom(in: defaults) - 1.5) < 0.0001)
        let topLeft = try #require(PetDisplayPreferences.panelTopLeft(in: defaults))
        #expect(topLeft == CGPoint(x: frame.minX, y: frame.maxY))

        let restored = PetDisplayPreferences.frame(topLeft: topLeft, size: frame.size, visibleFrame: laptop)
        #expect(restored.origin == frame.origin)
        let offscreen = PetDisplayPreferences.frame(topLeft: CGPoint(x: 5_000, y: 5_000), size: frame.size, visibleFrame: laptop)
        #expect(laptop.contains(offscreen))
    }
}
