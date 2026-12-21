import AppKit
import PetDomain
import SwiftUI

/// Desktop pet pixel art (sprite, name, EXP bar) is drawn in pet points and then zoomed. When one art pixel
/// covers a fractional number of screen pixels, columns come out 4 and 5 pixels wide and the edges blur.
/// `unit` nudges the points per art pixel so it covers whole screen pixels, changing the size by at most a third.
enum PetPixelGrid {
    /// The sprite's points per art pixel at a 크게/작게 `zoom` on `screen` pixels per point. Like `unit`, it lands on
    /// whole screen pixels, unless a neighbouring 0.25 step would draw the same size and sits nearer that whole pixel:
    /// then it draws its exact size, so every step looks different (2026-12-20: 75% on a 2× display draws 1.5).
    static func spriteUnit(_ design: CGFloat, zoom: Double, screen: CGFloat) -> CGFloat {
        let pixelsPerPoint = CGFloat(zoom) * screen
        guard pixelsPerPoint > 0 else { return design }
        func exact(_ zoom: Double) -> CGFloat { design * CGFloat(zoom) * screen }
        let whole = max(1, exact(zoom).rounded())
        let taken = [zoom - PetDisplayPreferences.petScaleStep, zoom + PetDisplayPreferences.petScaleStep].contains {
            PetDisplayPreferences.petScaleRange.contains($0) && max(1, exact($0).rounded()) == whole
                && abs(exact($0) - whole) < abs(exact(zoom) - whole)
        }
        return (taken ? exact(zoom) : whole) / pixelsPerPoint
    }

    static func unit(_ design: CGFloat, pixelsPerPoint: CGFloat) -> CGFloat {
        // At least one whole screen pixel, so a 1× display draws even pixels and readable text too.
        guard pixelsPerPoint > 0 else { return design }
        return max(1, (design * pixelsPerPoint).rounded()) / pixelsPerPoint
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
    /// Sideways move of the sprite and everything placed from it, so the body sits over the centred nameplate.
    var shift: CGFloat = 0
    /// The shown picture's body centre in image points, set with `shift`; the fainted plate sits over it.
    var bodyX: CGFloat?

    /// The active pet's dance (`desktopPetSprite`): it rises this far and tilts up to `tilt` degrees.
    static let tilt = 4.0
    static let danceRise: CGFloat = 6
    var bounce: CGFloat { mini ? Self.danceRise / 2 : Self.danceRise }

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

    /// Moves the picture's top edge onto a screen pixel (`centringBody`); the nameplate stays put.
    var pixelNudgeY: CGFloat = 0
    var spriteOffset: CGFloat { spriteDrop - nameplate.spriteLift + pixelNudgeY }
    private var spriteCenterY: CGFloat { surface.height / 2 + spriteOffset }
    /// The drawn picture's top-left on the surface.
    var spriteOrigin: CGPoint {
        CGPoint(x: surface.width / 2 + shift - imageSize.width * fit / 2, y: spriteCenterY - imageSize.height * fit / 2)
    }
    private var fit: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 0 }
        return min(canvas.width / imageSize.width, canvas.height / imageSize.height) * imageScale
    }

    /// The same layout with `shift` putting `bodyX` (the shown picture's body centre in image points, already
    /// mirrored) at the surface centre, in whole screen pixels, as far as the frame stays inside the surface. The
    /// picture's top-left then lands on a screen pixel, so its pixels stay even (2026-12-19).
    func centringBody(at bodyX: CGFloat?, pixelsPerPoint: CGFloat) -> DesktopPetLayout {
        var layout = self
        layout.bodyX = bodyX
        guard fit > 0, pixelsPerPoint > 0 else { return layout }
        func pixels(_ value: CGFloat, _ rule: FloatingPointRoundingRule) -> CGFloat { (value * pixelsPerPoint).rounded(rule) / pixelsPerPoint }
        if let bodyX {
            let room = pixels(max(0, (surface.width - imageSize.width * fit) / 2), .down)
            layout.shift = min(room, max(-room, pixels((imageSize.width / 2 - bodyX) * fit, .toNearestOrAwayFromZero)))
        }
        let origin = layout.spriteOrigin
        layout.shift += pixels(origin.x, .toNearestOrAwayFromZero) - origin.x
        layout.pixelNudgeY = pixels(origin.y, .toNearestOrAwayFromZero) - origin.y
        return layout
    }

    /// The feet within the sprite canvas, so a jump squashes the sprite onto the ground instead of its canvas edge.
    var footAnchor: UnitPoint {
        guard fit > 0, canvas.height > 0 else { return .bottom }
        return UnitPoint(x: 0.5, y: 0.5 + (footRow - imageSize.height / 2) * fit / canvas.height)
    }

    private func pointOnSurface(_ point: CGPoint) -> CGPoint {
        CGPoint(x: surface.width / 2 + shift + (point.x - imageSize.width / 2) * fit,
                y: spriteCenterY + (point.y - imageSize.height / 2) * fit)
    }

    /// Sprite bounds in AppKit panel coordinates, with the lower edge at its feet. They include the room the dance
    /// takes (rising `bounce`, turning `tilt` around the surface centre), so the panel keeps all of it on screen.
    func walkingBounds(columnTops: [CGPoint], zoom: CGFloat) -> CGRect? {
        guard let first = columnTops.first, let last = columnTops.last,
              let top = columnTops.map(\.y).min(), fit > 0 else { return nil }
        let left = pointOnSurface(first).x
        let right = left + (last.x - first.x + 1) * fit
        let head = pointOnSurface(CGPoint(x: 0, y: top)).y - bounce
        let feet = pointOnSurface(CGPoint(x: 0, y: footRow)).y
        // A turn moves a point sideways by at most sin × its height off the centre, and up by sin × its offset.
        let sine = sin(Self.tilt * .pi / 180)
        let side = sine * max(abs(head - surface.height / 2), abs(feet - surface.height / 2))
        let up = sine * max(abs(left - surface.width / 2), abs(right - surface.width / 2))
        return CGRect(x: (left - side) * zoom, y: (surface.height - feet) * zoom,
                      width: (right - left + 2 * side) * zoom,
                      height: (feet - head + up) * zoom)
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

    /// The fainted plate (`HGSSStatusBadge`) over the head, 4 pt above it and centred on the body (`bodyX`, else the
    /// visible sprite), in line with the nameplate however long the tail (2026-12-15 request). It is
    /// 60 % of the sprite's width, between `minimumFaintScale` and full size, so it follows each Pokémon's width in
    /// both pet sizes (the mini pet's sprites are half as wide).
    static let minimumFaintScale: CGFloat = 0.35

    func faintBadge(columnTops: [CGPoint]) -> (center: CGPoint, scale: CGFloat)? {
        guard let first = columnTops.first, let last = columnTops.last, let top = columnTops.map(\.y).min(), fit > 0 else { return nil }
        let left = pointOnSurface(first).x
        let right = left + (last.x - first.x + 1) * fit
        let head = pointOnSurface(CGPoint(x: 0, y: top)).y
        let scale = min(1, max(Self.minimumFaintScale, (right - left) * 0.6 / HGSSStatusBadge.size.width))
        let height = HGSSStatusBadge.size.height * scale
        let x = bodyX.map { pointOnSurface(CGPoint(x: $0, y: 0)).x } ?? (left + right) / 2
        return (CGPoint(x: x, y: max(height / 2, head - 4 - height / 2)), scale)
    }

    var evolutionAlertScale: CGFloat { mini ? 0.7 : 1 }
    /// `PetView.evolutionAlert` at full size: 24 pt frame plus the outer 1 pt of its centred 2 pt outline.
    static let evolutionBubbleHeight: CGFloat = 25

    /// The bubble's top and right edges. Keep enough room for the localized text on narrow sprites.
    /// Its outline sits the "!" gap above the head (2026-12-01 request).
    func evolutionAnchor(columnTops: [CGPoint]) -> CGPoint {
        let pixels = columnTops.map(pointOnSurface)
        let head = pixels.map(\.y).min() ?? (spriteCenterY - canvas.height / 2)
        let right = pixels.last?.x ?? (surface.width + canvas.width) / 2
        let gap = mini ? 9 : HGSSFieldExclamation.gap
        return CGPoint(x: min(surface.width - 6, max(64 * evolutionAlertScale, right + 12 * evolutionAlertScale)),
                       y: max(6, (head - gap - Self.evolutionBubbleHeight * evolutionAlertScale).rounded(.down)))
    }
}

/// The sprite's squash and stretch through one jump of the desktop pet window (2026-11-28 request for a natural
/// jump): it crouches before take-off, stretches while rising, settles at the top, and squashes briefly on landing.
public struct PetJump: Equatable {
    public let start: Date
    public let crouch: TimeInterval
    public let air: TimeInterval

    public init(start: Date, crouch: TimeInterval, air: TimeInterval) {
        self.start = start
        self.crouch = crouch
        self.air = air
    }

    public var end: Date { start + crouch + air + 0.18 }

    /// Height scale at each moment; the width is its inverse square root, keeping the area about the same.
    private var keys: [(time: TimeInterval, height: CGFloat)] {
        [(0, 1), (crouch, 0.82), (crouch + 0.07, 1.12), (crouch + air * 0.5, 1), (crouch + air, 1.03),
         (crouch + air + 0.06, 0.86), (crouch + air + 0.18, 1)]
    }

    public func scale(at date: Date) -> CGSize {
        let t = date.timeIntervalSince(start)
        guard t > 0, let next = keys.firstIndex(where: { $0.time >= t }), next > 0 else { return CGSize(width: 1, height: 1) }
        let (a, b) = (keys[next - 1], keys[next])
        let v = CGFloat((t - a.time) / (b.time - a.time))
        let height = a.height + (b.height - a.height) * v * v * (3 - 2 * v)
        return CGSize(width: 1 / height.squareRoot(), height: height)
    }
}
