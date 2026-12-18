import AppKit
import CoreText
import PetDomain
import SwiftUI

/// Small name and EXP bar drawn under the desktop pet, in the pet's unscaled surface.
struct PetNameplate: View {
    let pokemon: GamePokemon
    let showsName: Bool
    let showsExperience: Bool
    /// Screen pixels per pet point after the user's zoom, so the name and bar land on whole pixels.
    var pixelsPerPoint: CGFloat = 0
    /// EXP to keep showing until the battle reaches this Pokémon's EXP page (normalized: level × 100 + progress).
    var heldExperience: Int? = nil

    static let nameHeight: CGFloat = 12
    /// Points per Galmuri9 font pixel before snapping (the former 8pt text).
    static let namePixel: CGFloat = 0.8
    static let barHeight: CGFloat = 4
    static let barWidth: CGFloat = 52

    /// The desktop sprite sits this far below the surface centre: 8pt plus the whole alert headroom
    /// (half moves the centre, half the sprite), so the sprite keeps its distance from the bottom edge.
    static let spriteDrop: CGFloat = 8 + PetSurfaceMetrics.alertHeadroom / 2
    static let footGap: CGFloat = 4
    static let bottomMargin: CGFloat = 2

    static func height(showsName: Bool, showsExperience: Bool) -> CGFloat {
        (showsName ? nameHeight : 0) + (showsExperience ? barHeight : 0) + (showsName && showsExperience ? 1 : 0)
    }

    /// The nameplate sits just under the sprite's visible feet instead of the window bottom, so small
    /// sprites keep their name close. Only when it would run off the surface does the sprite move up.
    static func placement(footY: CGFloat, height: CGFloat, surfaceHeight: CGFloat) -> (spriteLift: CGFloat, top: CGFloat) {
        guard height > 0 else { return (0, surfaceHeight) }
        let top = footY + footGap
        let overflow = max(0, top + height - (surfaceHeight - bottomMargin))
        return (overflow, top - overflow)
    }

    /// Where the lowest opaque row of a sprite lands after `scaledToFit` into `canvas`, `scaleEffect(scale)`
    /// around the canvas centre, and centring the canvas in the surface moved down by `offset`.
    static func footY(imageSize: CGSize, footRow: CGFloat, scale: CGFloat, canvas: CGSize,
                      surfaceHeight: CGFloat, offset: CGFloat) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return surfaceHeight / 2 + canvas.height / 2 + offset }
        let fit = min(canvas.width / imageSize.width, canvas.height / imageSize.height)
        let imageTop = (canvas.height - imageSize.height * fit) / 2
        let centre = canvas.height / 2
        let foot = centre + (imageTop + footRow * fit - centre) * scale
        return (surfaceHeight - canvas.height) / 2 + offset + foot
    }

    var body: some View {
        VStack(spacing: 1) {
            if showsName, let image = Self.nameImage(PokemonDisplayName.name(of: pokemon, language: L10n.language)) {
                let unit = PetPixelGrid.unit(Self.namePixel, pixelsPerPoint: pixelsPerPoint)
                Image(nsImage: image).interpolation(.none).resizable()
                    .frame(width: image.size.width * unit, height: image.size.height * unit)
                    .frame(height: Self.nameHeight)
            } else if showsName {
                Text(PokemonDisplayName.name(of: pokemon, language: L10n.language))
                    .font(.custom("Galmuri9", fixedSize: 8))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .shadow(color: HGSS.ink, radius: 0, x: 1, y: 0)
                    .shadow(color: HGSS.ink, radius: 0, x: -1, y: 0)
                    .shadow(color: HGSS.ink, radius: 0, x: 0, y: 1)
                    .shadow(color: HGSS.ink, radius: 0, x: 0, y: -1)
                    .frame(height: Self.nameHeight)
            }
            if showsExperience {
                PetExperienceGauge(pokemon: pokemon, unit: PetPixelGrid.unit(1, pixelsPerPoint: pixelsPerPoint), held: heldExperience)
                    .id(pokemon.id)
            }
        }
        .accessibilityHidden(true)
    }

    @MainActor private static var nameImages: [String: NSImage] = [:]

    /// The name as Galmuri9 pixel art: one bitmap pixel per font pixel, no anti-aliasing, a 1-pixel ink outline.
    /// Drawn as an image so zooming scales whole pixels instead of re-smoothing glyph outlines. Nil without the font.
    @MainActor static func nameImage(_ name: String) -> NSImage? {
        if let cached = nameImages[name] { return cached }
        let font = CTFontCreateWithName("Galmuri9" as CFString, 10, nil)
        guard (CTFontCopyFamilyName(font) as String).hasPrefix("Galmuri9"), !name.isEmpty else { return nil }
        func line(_ color: NSColor) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: color]))
        }
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = Int(CTLineGetTypographicBounds(line(.white), &ascent, &descent, nil).rounded(.up)) + 2
        let height = Int((ascent + descent).rounded(.up)) + 2
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setShouldAntialias(false)
        context.setAllowsFontSmoothing(false)
        let ink = line(NSColor(HGSS.ink)), baseline = 1 + descent.rounded(.up)
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            context.textPosition = CGPoint(x: CGFloat(1 + dx), y: baseline + CGFloat(dy))
            CTLineDraw(ink, context)
        }
        context.textPosition = CGPoint(x: 1, y: baseline)
        CTLineDraw(line(.white), context)
        guard let full = context.makeImage(), let cropped = full.cropping(to: inkBounds(full)) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cropped)
        let image = NSImage(size: NSSize(width: cropped.width, height: cropped.height))
        image.addRepresentation(rep)
        nameImages[name] = image
        return image
    }

    /// Centre the visible outline, excluding the font's side bearings and spare vertical space.
    private static func inkBounds(_ image: CGImage) -> CGRect {
        let rep = NSBitmapImageRep(cgImage: image)
        var left = image.width, right = -1, top = image.height, bottom = -1
        for y in 0..<image.height {
            for x in 0..<image.width where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                left = min(left, x); right = max(right, x)
                top = min(top, y); bottom = max(bottom, y)
            }
        }
        guard right >= left else { return CGRect(x: 0, y: 0, width: image.width, height: image.height) }
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }
}

/// Fills toward the new EXP over 0.6s; a level-up fills to the end, then refills from empty.
private struct PetExperienceGauge: View {
    let pokemon: GamePokemon
    /// Points per bar pixel (border, fill step), snapped to whole screen pixels.
    let unit: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double

    let held: Int?

    init(pokemon: GamePokemon, unit: CGFloat = 1, held: Int? = nil) {
        self.pokemon = pokemon
        self.unit = unit
        self.held = held
        _shown = State(initialValue: Double(held ?? pokemon.progression.profile.experience))
    }

    /// A held value rests like the battle HUD would at that point: its progress inside the level, empty at Lv.100.
    private var restFraction: Double {
        guard let held else { return HGSSBattleHUDMetrics.experienceFraction(pokemon) }
        return held >= 10_000 ? 0 : Double(held % 100) / 100
    }

    var body: some View {
        let target = held ?? pokemon.progression.profile.experience
        ZStack(alignment: .leading) {
            Rectangle().fill(HGSS.ink)
            Rectangle().fill(Color(white: 0.48)).padding(unit)
            PetExperienceFill(experience: shown, target: target,
                              restFraction: restFraction, unit: unit)
                .fill(Color(red: 48 / 255, green: 112 / 255, blue: 224 / 255))
                .padding(unit)
        }
        .frame(width: PetNameplate.barWidth * unit, height: PetNameplate.barHeight * unit)
        .onChange(of: target) { old, new in
            if new > old, !reduceMotion {
                withAnimation(.easeOut(duration: 0.6)) { shown = Double(new) }
            } else {
                shown = Double(new)
            }
        }
    }
}

/// Animates the total EXP, so the bar wraps through a full gauge when a level boundary is crossed.
struct PetExperienceFill: Shape {
    var experience: Double
    let target: Int
    let restFraction: Double
    var unit: CGFloat = 1

    var animatableData: Double {
        get { experience }
        set { experience = newValue }
    }

    /// At rest the bar matches the battle HUD (empty at Lv.100, full while evolution waits).
    /// Mid-animation it shows progress inside the level being passed through (100 EXP per level).
    static func fraction(experience: Double, target: Int, restFraction: Double) -> Double {
        if abs(experience - Double(target)) < 0.5 { return restFraction }
        return experience.truncatingRemainder(dividingBy: 100) / 100
    }

    func path(in rect: CGRect) -> Path {
        let fraction = min(1, max(0, Self.fraction(experience: experience, target: target, restFraction: restFraction)))
        return Path(CGRect(x: rect.minX, y: rect.minY, width: (rect.width / unit * fraction).rounded(.down) * unit, height: rect.height))
    }
}
