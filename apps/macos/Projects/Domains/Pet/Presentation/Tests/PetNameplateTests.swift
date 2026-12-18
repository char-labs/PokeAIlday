import AppKit
import CoreText
import Testing
@testable import PetPresentation

private final class NameplateResources: NSObject {}

struct PetNameplateTests {
    private func key(_ characters: String, keyCode: UInt16, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                      context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                      isARepeat: false, keyCode: keyCode))
    }

    @Test func commandQOnThePhysicalQKeyIsTheOnlyQuitShortcut() throws {
        #expect(AppQuitShortcut.matches(try key("q", keyCode: 12, .command)))
        // Korean input source: the same physical key reports a Hangul character.
        #expect(AppQuitShortcut.matches(try key("ㅂ", keyCode: 12, .command)))
        #expect(AppQuitShortcut.matches(try key("q", keyCode: 12, [.command, .capsLock])))
        #expect(!AppQuitShortcut.matches(try key("q", keyCode: 12, [])))
        #expect(!AppQuitShortcut.matches(try key("q", keyCode: 12, [.command, .shift])))
        #expect(!AppQuitShortcut.matches(try key("q", keyCode: 12, [.command, .option])))
        #expect(!AppQuitShortcut.matches(try key("w", keyCode: 13, .command)))
    }

    @Test func experienceFillWrapsThroughALevelUpAndRestsOnTheHUDFraction() {
        // At rest the bar uses the battle HUD fraction (e.g. full while evolution waits).
        #expect(PetExperienceFill.fraction(experience: 540, target: 540, restFraction: 1) == 1)
        // Mid-animation inside one level.
        #expect(PetExperienceFill.fraction(experience: 520, target: 540, restFraction: 0.4) == 0.2)
        // Crossing Lv.5 → Lv.6: nearly full, then refills from empty.
        #expect(abs(PetExperienceFill.fraction(experience: 599.5, target: 620, restFraction: 0.2) - 0.995) < 0.0001)
        #expect(abs(PetExperienceFill.fraction(experience: 601, target: 620, restFraction: 0.2) - 0.01) < 0.0001)
    }

    @Test func nameplateSitsUnderTheFeetAndLiftsTheSpriteOnlyWhenItWouldOverflow() {
        let both = PetNameplate.height(showsName: true, showsExperience: true)
        #expect(both == PetNameplate.nameHeight + PetNameplate.barHeight + 1)
        #expect(PetNameplate.height(showsName: false, showsExperience: true) == PetNameplate.barHeight)
        // Feet well above the bottom: the plate follows them and the sprite stays put.
        let high = PetNameplate.placement(footY: 100, height: both, surfaceHeight: 144)
        #expect(high.spriteLift == 0 && high.top == 100 + PetNameplate.footGap)
        // Feet near the bottom: the sprite moves up just enough to fit the plate.
        let low = PetNameplate.placement(footY: 136, height: both, surfaceHeight: 144)
        #expect(low.top + both == 144 - PetNameplate.bottomMargin)
        #expect(low.spriteLift == 136 + PetNameplate.footGap + both - (144 - PetNameplate.bottomMargin))
        #expect(PetNameplate.placement(footY: 136, height: 0, surfaceHeight: 144).spriteLift == 0)
    }

    @Test func footFollowsTheLowestOpaqueRowAfterFittingAndScaling() {
        let canvas = CGSize(width: 120, height: 112)
        // An 80×80 sprite fits at 1.4× (112pt tall), feet at row 60 → 84pt into the canvas.
        let foot = PetNameplate.footY(imageSize: CGSize(width: 80, height: 80), footRow: 60, scale: 1,
                                      canvas: canvas, surfaceHeight: 144, offset: 8)
        #expect(abs(foot - (16 + 8 + 84)) < 0.001)
        // Scaling about the canvas centre pulls the feet toward it.
        let half = PetNameplate.footY(imageSize: CGSize(width: 80, height: 80), footRow: 60, scale: 0.5,
                                      canvas: canvas, surfaceHeight: 144, offset: 8)
        #expect(abs(half - (16 + 8 + 56 + 14)) < 0.001)
    }

    @Test func pixelArtLandsOnWholeScreenPixelsAtEveryPetScale() {
        for displayScale in [1.0, 2.0] {
            for step in 0...10 {
                let pixelsPerPoint = (0.5 + 0.25 * Double(step)) * displayScale
                for design in [0.8, 1, 1.4, 1.75, 2.1] {
                    let unit = PetPixelGrid.unit(design, pixelsPerPoint: pixelsPerPoint)
                    let pixels = unit * pixelsPerPoint
                    // Every art pixel covers whole screen pixels, at least one, also on a 1× display.
                    #expect(abs(pixels - pixels.rounded()) < 0.0001 && pixels >= 1, "design \(design) at \(pixelsPerPoint)")
                    if design * pixelsPerPoint >= 1.5 { #expect(abs(unit / design - 1) <= 1.0 / 3 + 0.0001) }
                }
            }
        }
    }

    @MainActor @Test(arguments: ["이상해씨", "리자드", "아보크", "Bulbasaur"])
    func nameBitmapHasNoEmptySideColumns(name: String) throws {
        let font = try #require(Bundle(for: NameplateResources.self).url(forResource: "Galmuri9", withExtension: "ttf"))
        CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        let image = try #require(PetNameplate.nameImage(name))
        let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
        let columns = (0..<bitmap.pixelsWide).filter { x in
            (0..<bitmap.pixelsHigh).contains { (bitmap.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.1 }
        }
        #expect(columns.first == 0)
        #expect(columns.last == bitmap.pixelsWide - 1)
    }

    @MainActor @Test func nameIsAHardEdgedPixelBitmapWithAnInkOutline() throws {
        let font = try #require(Bundle(for: NameplateResources.self).url(forResource: "Galmuri9", withExtension: "ttf"))
        CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil)
        let image = try #require(PetNameplate.nameImage("잉어킹"))
        let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
        // One bitmap pixel per font pixel: Galmuri9 Hangul is 9 pixels tall, plus a 1-pixel outline above and below.
        // Even when the 0.8pt font pixel snaps up by a third it fits the name row.
        #expect(CGFloat(bitmap.pixelsHigh) * PetNameplate.namePixel * 4 / 3 <= PetNameplate.nameHeight)
        var white = 0, ink = 0
        for y in 0..<bitmap.pixelsHigh { for x in 0..<bitmap.pixelsWide {
            let color = try #require(bitmap.colorAt(x: x, y: y))
            #expect(color.alphaComponent == 0 || color.alphaComponent == 1)
            if color.alphaComponent == 1 { if color.redComponent > 0.9 { white += 1 } else { ink += 1 } }
        } }
        #expect(white > 20 && ink > white)
    }
}
