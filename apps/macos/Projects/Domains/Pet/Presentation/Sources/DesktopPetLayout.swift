import AppKit
import PetDomain

/// Desktop pet pixel art (sprite, name, EXP bar) is drawn in pet points and then zoomed. When one art pixel
/// covers a fractional number of screen pixels, columns come out 4 and 5 pixels wide and the edges blur.
/// `unit` nudges the points per art pixel so it covers whole screen pixels, changing the size by at most a third.
enum PetPixelGrid {
    /// Below this many screen pixels per art pixel, snapping would change the size too much; leave it.
    static let minimumSnap: CGFloat = 1.5

    /// Screen pixels one art pixel covers at `zoom`. Two zooms with the same value draw the same picture.
    static func pixels(_ design: CGFloat, zoom: CGFloat, displayScale: CGFloat) -> CGFloat {
        unit(design, pixelsPerPoint: zoom * displayScale) * zoom * displayScale
    }

    static func unit(_ design: CGFloat, pixelsPerPoint: CGFloat) -> CGFloat {
        let pixels = design * pixelsPerPoint
        guard pixelsPerPoint > 0, pixels >= minimumSnap else { return design }
        return pixels.rounded() / pixelsPerPoint
    }
}

/// The sprite, nameplate and alerts share one coordinate system before the user's zoom is applied.
struct DesktopPetLayout {
    static func mirrorsSprite(species: String, miniIcon: Bool, walkingRight: Bool?) -> Bool {
        guard let walkingRight, let number = KantoSpecies.species(named: species)?.dexNumber else { return false }
        // The first atlas frames for Metapod and Hitmonlee face right.
        // Of their separate menu icons, only Metapod faces right.
        let originalFacesRight = number == 11 || (!miniIcon && number == 106)
        return walkingRight != originalFacesRight
    }

    static func mirrorColumns(_ columns: [CGPoint], imageWidth: CGFloat) -> [CGPoint] {
        columns.reversed().map { CGPoint(x: imageWidth - 1 - $0.x, y: $0.y) }
    }

    let mini: Bool
    let imageSize: CGSize
    let imageScale: CGFloat
    let footRow: CGFloat
    let nameplateHeight: CGFloat

    var canvas: CGSize { PetSurfaceMetrics.canvas(mini: mini) }
    var surface: CGSize { PetSurfaceMetrics.size(hasPokemon: true, mini: mini) }
    private var spriteDrop: CGFloat { mini ? 6 : PetNameplate.spriteDrop }

    @MainActor static func visibleSize(_ image: NSImage, canvas: CGSize, scale: CGFloat) -> CGSize {
        guard image.size.width > 0, image.size.height > 0 else { return .zero }
        let fit = min(canvas.width / image.size.width, canvas.height / image.size.height) * scale
        let columns = HGSSBattleSpriteStore.columnTops(image)
        guard let left = columns.first?.x, let right = columns.last?.x, let top = columns.map(\.y).min() else {
            return CGSize(width: image.size.width * fit, height: image.size.height * fit)
        }
        return CGSize(width: (right - left + 1) * fit, height: (HGSSBattleSpriteStore.footRow(image) - top) * fit)
    }

    static func halfSizeScale(original: CGSize, icon: CGSize) -> CGFloat {
        guard min(original.width, original.height, icon.width, icon.height) > 0 else { return 1 }
        return min(1, original.width / (2 * icon.width), original.height / (2 * icon.height))
    }

    var nameplate: (spriteLift: CGFloat, top: CGFloat) {
        let foot = PetNameplate.footY(imageSize: imageSize, footRow: footRow, scale: imageScale,
                                     canvas: canvas, surfaceHeight: surface.height, offset: spriteDrop)
        return PetNameplate.placement(footY: foot, height: nameplateHeight, surfaceHeight: surface.height)
    }

    var spriteOffset: CGFloat { spriteDrop - nameplate.spriteLift }
    private var spriteCenterY: CGFloat { surface.height / 2 + spriteOffset }
    private var fit: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 0 }
        return min(canvas.width / imageSize.width, canvas.height / imageSize.height) * imageScale
    }

    private func pointOnSurface(_ point: CGPoint) -> CGPoint {
        CGPoint(x: surface.width / 2 + (point.x - imageSize.width / 2) * fit,
                y: spriteCenterY + (point.y - imageSize.height / 2) * fit)
    }

    /// Sprite bounds in AppKit panel coordinates, with the lower edge at its feet.
    func walkingBounds(columnTops: [CGPoint], zoom: CGFloat) -> CGRect? {
        guard let first = columnTops.first, let last = columnTops.last,
              let top = columnTops.map(\.y).min(), fit > 0 else { return nil }
        let left = pointOnSurface(first).x
        let feet = pointOnSurface(CGPoint(x: 0, y: footRow)).y
        return CGRect(x: left * zoom, y: (surface.height - feet) * zoom,
                      width: (last.x - first.x + 1) * fit * zoom,
                      height: (footRow - top) * fit * zoom)
    }

    /// Empty room between the lowest visible content (the nameplate, or the feet without one) and the window's lower edge.
    func bottomContentInset(zoom: CGFloat) -> CGFloat {
        let bottom = nameplateHeight > 0 ? nameplate.top + nameplateHeight : pointOnSurface(CGPoint(x: 0, y: footRow)).y
        return max(0, surface.height - bottom) * zoom
    }

    func topContentInset(columnTops: [CGPoint], alertTop: CGFloat?, zoom: CGFloat) -> CGFloat {
        let head = columnTops.map { pointOnSurface($0).y }.min() ?? (spriteCenterY - canvas.height / 2)
        // Reserve room for the pet's bounce and tilt, even while it is idle.
        let petTop = max(0, head - (mini ? 5 : 10))
        return min(petTop, alertTop ?? petTop) * zoom
    }

    func encounterOrigin(columnTops: [CGPoint], bodyColumns: [CGPoint] = []) -> CGPoint {
        let pixel = columnTops.count > 1 ? columnTops[1].x - columnTops[0].x : 1
        return HGSSFieldExclamation.origin(silhouette: columnTops.map(pointOnSurface), body: bodyColumns.map(pointOnSurface),
                                          columnWidth: max(1, pixel) * fit, surfaceWidth: surface.width,
                                          gap: mini ? 9 : HGSSFieldExclamation.gap)
    }

    var evolutionAlertScale: CGFloat { mini ? 0.7 : 1 }

    /// The bubble's top and right edges. Keep enough room for the localized text on narrow sprites.
    func evolutionAnchor(columnTops: [CGPoint]) -> CGPoint {
        let pixels = columnTops.map(pointOnSurface)
        let head = pixels.map(\.y).min() ?? (spriteCenterY - canvas.height / 2)
        let right = pixels.last?.x ?? (surface.width + canvas.width) / 2
        return CGPoint(x: min(surface.width - 6, max(64 * evolutionAlertScale, right + 12 * evolutionAlertScale)),
                       y: max(6, (head - 28 * evolutionAlertScale).rounded(.down)))
    }
}
