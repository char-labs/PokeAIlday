import AppKit
import CoreText
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

struct PetDisplayPreferencesTests {
    @Test(arguments: [
        ("Bulbasaur", false, false), ("Bulbasaur", true, false),
        ("Metapod", false, true), ("Metapod", true, true),
        ("Ninetales", false, false), ("Ninetales", true, false),
        ("Hitmonlee", false, true), ("Hitmonlee", true, false),
    ])
    func walkingMirrorsEachSpriteAccordingToItsOriginalOrientation(species: String, mini: Bool, originalFacesRight: Bool) {
        #expect(DesktopPetLayout.mirrorsSprite(species: species, miniIcon: mini, walkingRight: true) == !originalFacesRight)
        #expect(DesktopPetLayout.mirrorsSprite(species: species, miniIcon: mini, walkingRight: false) == originalFacesRight)
        #expect(!DesktopPetLayout.mirrorsSprite(species: species, miniIcon: mini, walkingRight: nil))
    }

    @Test func mirroringMovesTheVisibleColumnsWithTheSprite() {
        let columns = [CGPoint(x: 3, y: 4), CGPoint(x: 5, y: 2)]
        let mirrored = DesktopPetLayout.mirrorColumns(columns, imageWidth: 12)
        #expect(mirrored == [CGPoint(x: 6, y: 2), CGPoint(x: 8, y: 4)])
        #expect(DesktopPetLayout.mirrorColumns(mirrored, imageWidth: 12) == columns)
    }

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
        #expect(PetSurfaceMetrics.size(hasPokemon: true, scale: 3) == CGSize(width: 432, height: 468))
        #expect(PetSurfaceMetrics.size(hasPokemon: true, scale: 9) == CGSize(width: 432, height: 468))
    }

    @Test func petWindowGrowsFromItsCenterAndStaysOnScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 945)
        let grown = PetDisplayPreferences.petFrame(current: CGRect(x: 500, y: 300, width: 144, height: 144),
                                                   size: CGSize(width: 180, height: 180), visibleFrame: screen)
        #expect(grown == CGRect(x: 482, y: 282, width: 180, height: 180))
        let shrunk = PetDisplayPreferences.petFrame(current: grown, size: CGSize(width: 144, height: 144), visibleFrame: screen)
        #expect(shrunk == CGRect(x: 500, y: 300, width: 144, height: 144))
        let nearCorner = PetDisplayPreferences.petFrame(current: CGRect(x: 1400, y: 0, width: 144, height: 144),
                                                        size: CGSize(width: 432, height: 432), visibleFrame: screen)
        #expect(nearCorner == CGRect(x: 1080, y: 0, width: 432, height: 432))
    }

    @Test func miniModeHalvesTheSpriteAndKeepsStarterAndWindowZoomRules() {
        let standard = PetSurfaceMetrics.canvas(mini: false)
        let mini = PetSurfaceMetrics.canvas(mini: true)
        #expect(mini.width * 2 == standard.width && mini.height * 2 == standard.height)
        let originalArt = CGSize(width: 42, height: 48), iconArt = CGSize(width: 36, height: 30)
        let iconScale = DesktopPetLayout.halfSizeScale(original: originalArt, icon: iconArt)
        #expect(abs(iconArt.width * iconScale - originalArt.width / 2) < 0.01)
        #expect(iconArt.height * iconScale <= originalArt.height / 2)
        #expect(PetSurfaceMetrics.size(hasPokemon: false, scale: 1.5, mini: true) ==
                PetSurfaceMetrics.size(hasPokemon: false, scale: 1.5))
        let screen = CGRect(x: 0, y: 40, width: 1512, height: 945)
        let normalSize = PetSurfaceMetrics.size(hasPokemon: true, scale: 1.5)
        let miniSize = PetSurfaceMetrics.size(hasPokemon: true, scale: 1.5, mini: true)
        #expect(miniSize == CGSize(width: 126, height: 162))
        let original = CGRect(origin: CGPoint(x: 200, y: 300), size: normalSize)
        let shrunk = PetDisplayPreferences.petFrame(current: original, size: miniSize, visibleFrame: screen)
        #expect(PetDisplayPreferences.petFrame(current: shrunk, size: normalSize, visibleFrame: screen) == original)
        let corner = CGRect(origin: CGPoint(x: screen.maxX - miniSize.width, y: screen.minY), size: miniSize)
        #expect(screen.contains(PetDisplayPreferences.petFrame(current: corner, size: normalSize, visibleFrame: screen)))
    }

    /// Report 2026-12-20: on the 펫 page ← went from 100% straight to 50%, because 75% snapped to 100%'s picture.
    /// Every 0.25 step is visited, and each draws a different size: the step nearest a whole screen pixel keeps it.
    @Test func everyPetScaleStepDrawsItsOwnSize() throws {
        let defaults = try defaults()
        defaults.set(1.0, forKey: PetDisplayPreferences.petScaleKey)
        PetDisplayPreferences.stepPetScale(by: -1, in: defaults)
        #expect(PetDisplayPreferences.petScale(in: defaults) == 0.75)
        let steps = Array(stride(from: 0.5, through: 3, by: PetDisplayPreferences.petScaleStep))
        // Chikorita's 1pt and a mini icon's 1.2pt per art pixel, on 2× and 1× displays.
        for design in [1.0, 1.2] as [CGFloat] {
            for screen in [2.0, 1.0] as [CGFloat] {
                let drawn = steps.map { PetPixelGrid.spriteUnit(design, zoom: $0, screen: screen) * $0 * screen }
                #expect(zip(drawn, drawn.dropFirst()).allSatisfy { $0 < $1 }, "\(design) \(screen) \(drawn)")
            }
        }
        // The default size on a 2× display stays on whole screen pixels; 75% draws its true 1.5.
        #expect(PetPixelGrid.spriteUnit(1, zoom: 1, screen: 2) * 2 == 2)
        #expect(PetPixelGrid.spriteUnit(1, zoom: 0.75, screen: 2) * 0.75 * 2 == 1.5)
    }

    @Test func emptyRoomBelowThePetEndsAtTheFeetOrTheNameplate() {
        for mini in [false, true] {
            let bare = DesktopPetLayout(mini: mini, imageSize: CGSize(width: 32, height: 32), imageScale: 0.75, footRow: 28, nameplateHeight: 0)
            let named = DesktopPetLayout(mini: mini, imageSize: CGSize(width: 32, height: 32), imageScale: 0.75, footRow: 28, nameplateHeight: 15)
            let feet = bare.walkingBounds(columnTops: [CGPoint(x: 10, y: 8), CGPoint(x: 20, y: 8)], zoom: 2)
            #expect(bare.bottomContentInset(zoom: 2) == feet?.minY)
            #expect(named.bottomContentInset(zoom: 1) == named.surface.height - named.nameplate.top - 15)
            #expect(named.bottomContentInset(zoom: 1) < bare.bottomContentInset(zoom: 1))
        }
    }

    /// 2026-11-28 report: the walking pet's body and head were cut off at the screen's sides and top. The panel keeps
    /// `walkingBounds` on screen, so they must hold the sprite through its whole dance, not only standing still.
    @Test func walkingBoundsHoldTheDancingSprite() throws {
        for mini in [false, true] {
            let layout = DesktopPetLayout(mini: mini, imageSize: CGSize(width: 32, height: 32), imageScale: 0.75, footRow: 28, nameplateHeight: 0)
            let zoom: CGFloat = 2
            let bounds = try #require(layout.walkingBounds(columnTops: [CGPoint(x: 4, y: 2), CGPoint(x: 27, y: 9)], zoom: zoom))
            let fit = min(layout.canvas.width, layout.canvas.height) / 32 * layout.imageScale
            func onSurface(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: layout.surface.width / 2 + (x - 16) * fit, y: layout.surface.height / 2 + layout.spriteOffset + (y - 16) * fit)
            }
            // The standing body's corners: columns 4...27, rows 2 (head) to 28 (feet).
            let corners = [onSurface(4, 2), onSurface(28, 2), onSurface(4, 28), onSurface(28, 28)]
            let centre = CGPoint(x: layout.surface.width / 2, y: layout.surface.height / 2)
            for bounce in stride(from: CGFloat(0), through: 1, by: 0.1) {
                for sign in [-1.0, 1.0] {
                    // `desktopPetSprite`: lifted by the bounce, then turned around the surface centre.
                    let angle = sign * Double(bounce) * DesktopPetLayout.tilt * .pi / 180
                    for corner in corners {
                        let dx = corner.x - centre.x, dy = corner.y - layout.bounce * bounce - centre.y
                        let x = centre.x + dx * cos(angle) - dy * sin(angle)
                        let y = centre.y + dx * sin(angle) + dy * cos(angle)
                        let panel = CGPoint(x: x * zoom, y: (layout.surface.height - y) * zoom)
                        #expect(panel.x >= bounds.minX - 0.01 && panel.x <= bounds.maxX + 0.01, "mini \(mini) x \(panel.x)")
                        #expect(panel.y <= bounds.maxY + 0.01, "mini \(mini) y \(panel.y)")
                    }
                }
            }
            // The feet stay where the pet stands.
            #expect(abs(bounds.minY - (layout.surface.height - onSurface(0, 28).y) * zoom) < 0.01)
        }
    }

    /// 2026-11-28 report: the fainted plate sat at the sprite's lower left and was wider than a small Pokémon. It sits
    /// over the head, centred on the visible sprite, sized to it.
    @Test func theFaintedPlateSitsOverTheHeadSizedToTheSprite() throws {
        for mini in [false, true] {
            let layout = DesktopPetLayout(mini: mini, imageSize: CGSize(width: 32, height: 32), imageScale: 0.75, footRow: 28, nameplateHeight: 15)
            let fit = min(layout.canvas.width, layout.canvas.height) / 32 * layout.imageScale
            func onSurface(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: layout.surface.width / 2 + (x - 16) * fit, y: layout.surface.height / 2 + layout.spriteOffset + (y - 16) * fit)
            }
            let narrow = (14...19).map { CGPoint(x: CGFloat($0), y: 10) }, wide = (2...29).map { CGPoint(x: CGFloat($0), y: 6) }
            let small = try #require(layout.faintBadge(columnTops: narrow)), large = try #require(layout.faintBadge(columnTops: wide))
            for (badge, columns) in [(small, narrow), (large, wide)] {
                let left = onSurface(columns.first!.x, 0).x, right = onSurface(columns.last!.x + 1, 0).x
                let head = onSurface(0, columns[0].y).y
                let size = CGSize(width: HGSSStatusBadge.size.width * badge.scale, height: HGSSStatusBadge.size.height * badge.scale)
                #expect(abs(badge.center.x - (left + right) / 2) <= 1, "mini \(mini): centred on the sprite")
                #expect(abs(badge.center.y + size.height / 2 - (head - 4)) <= 0.5, "mini \(mini): bottom 4 pt above the head")
                #expect(badge.center.y - size.height / 2 >= 0, "mini \(mini): inside the surface")
                #expect(badge.scale >= DesktopPetLayout.minimumFaintScale && badge.scale <= 1)
                #expect(size.width <= max((right - left) * 0.6, HGSSStatusBadge.size.width * DesktopPetLayout.minimumFaintScale) + 0.01)
            }
            #expect(small.scale < large.scale)
        }
    }

    /// 2026-12-15 request: the fainted plate follows the body, not the middle of body and tail, so it lines up with the
    /// body and nameplate. Where the shift is clamped, it stays over the body rather than the surface centre.
    @Test func theFaintedPlateSitsOverTheBody() throws {
        // Body over columns 4...11, a tail out to column 29: the frame's middle is far right of the body.
        let columns = (4...29).map { CGPoint(x: CGFloat($0), y: $0 < 12 ? 6 : 20) }
        for (mini, width) in [(false, CGFloat(32)), (false, 120), (true, 32)] {
            let layout = DesktopPetLayout(mini: mini, imageSize: CGSize(width: width, height: 32), imageScale: 0.75, footRow: 28, nameplateHeight: 15)
                .centringBody(at: 8, pixelsPerPoint: 2)
            let fit = min(layout.canvas.width / width, layout.canvas.height / 32) * layout.imageScale
            let body = layout.surface.width / 2 + layout.shift + (8 - width / 2) * fit
            let badge = try #require(layout.faintBadge(columnTops: columns))
            #expect(abs(badge.center.x - body) <= 0.01, "mini \(mini), width \(width): \(badge.center.x) vs body \(body)")
        }
    }

    /// 2026-11-28 request: jumps looked stiff. The sprite crouches, stretches as it leaves the ground and squashes on
    /// landing, changing smoothly and widening as it flattens.
    @Test func aJumpSquashesAndStretchesTheSprite() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let jump = PetJump(start: start, crouch: 0.08, air: 0.4)
        func height(_ t: TimeInterval) -> CGFloat { jump.scale(at: start + t).height }
        #expect(height(0.08) < 0.9) // Crouched at take-off.
        #expect(height(0.15) > 1.08) // Stretched while rising.
        #expect(height(0.54) < 0.9) // Squashed just after landing.
        #expect(jump.scale(at: start - 0.01) == CGSize(width: 1, height: 1))
        #expect(jump.scale(at: jump.end) == CGSize(width: 1, height: 1))
        let samples = stride(from: 0.0, through: jump.end.timeIntervalSince(start), by: 0.005).map { jump.scale(at: start + $0) }
        #expect(zip(samples.dropFirst(), samples).allSatisfy { abs($0.height - $1.height) < 0.04 }) // No step between 5 ms samples.
        #expect(samples.allSatisfy { ($0.width - 1) * ($0.height - 1) <= 0 }) // Wider when shorter, narrower when taller.
    }

    @Test func alertsTrackTheSpriteInBothModesAndLeaveRoomForTheNameplate() {
        let tall = (12...25).map { CGPoint(x: CGFloat($0), y: 4) }
        let short = tall.map { CGPoint(x: $0.x - 5, y: $0.y + 8) }
        for mini in [false, true] {
            let layout = DesktopPetLayout(mini: mini, imageSize: CGSize(width: 32, height: 32),
                imageScale: 0.75, footRow: 29, nameplateHeight: 15)
            let first = layout.encounterOrigin(columnTops: tall)
            let second = layout.encounterOrigin(columnTops: short)
            #expect(second.x < first.x && second.y > first.y)
            #expect(second.x >= 0 && second.x + HGSSFieldExclamation.side <= layout.surface.width)
            let fit = layout.canvas.height / 32 * layout.imageScale
            let spriteTop = layout.surface.height / 2 + layout.spriteOffset + (short[0].y - 16) * fit
            let alertBottom = second.y + HGSSFieldExclamation.side - HGSSFieldExclamation.margin
            let gap: CGFloat = mini ? 9 : 15
            #expect((gap..<(gap + 1)).contains(spriteTop - alertBottom))
            #expect(layout.evolutionAlertScale == (mini ? 0.7 : 1))
            let firstBubble = layout.evolutionAnchor(columnTops: tall)
            let secondBubble = layout.evolutionAnchor(columnTops: short)
            #expect(secondBubble.y > firstBubble.y && secondBubble.x <= firstBubble.x)
            // The bubble keeps the "!" gap above the head.
            let bubbleBottom = secondBubble.y + DesktopPetLayout.evolutionBubbleHeight * layout.evolutionAlertScale
            #expect((gap..<(gap + 1)).contains(spriteTop - bubbleBottom))
            #expect(firstBubble.y >= 6)
            #expect(layout.nameplate.top + layout.nameplateHeight <= layout.surface.height - PetNameplate.bottomMargin)
        }
    }

    @Test func topPaddingFollowsVisibleContentAtEachZoom() {
        let columns = (10...23).map { CGPoint(x: CGFloat($0), y: 8) }
        for mini in [false, true] {
            let layout = DesktopPetLayout(mini: mini, imageSize: CGSize(width: 32, height: 32),
                imageScale: 0.75, footRow: 28, nameplateHeight: 15)
            let padding = layout.topContentInset(columnTops: columns, alertTop: nil, zoom: 1)
            let alert = layout.encounterOrigin(columnTops: columns).y
            #expect(padding > alert)
            #expect(layout.topContentInset(columnTops: columns, alertTop: nil, zoom: 3) == padding * 3)
            #expect(layout.topContentInset(columnTops: columns, alertTop: alert, zoom: 3) == alert * 3)
        }
    }

    @MainActor @Test func theMiniScaleIgnoresTransparentPadding() throws {
        let context = try #require(CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 6, y: 8, width: 20, height: 10))
        let frame = try #require(context.makeImage())
        let image = NSImage(cgImage: frame, size: CGSize(width: 32, height: 32))
        #expect(DesktopPetLayout.visibleSize(image, canvas: CGSize(width: 64, height: 64), scale: 1) ==
                CGSize(width: 40, height: 20))
    }

    @Test func commandPlusMinusAndZeroZoomThePanel() throws {
        func key(_ characters: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                          context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                          isARepeat: false, keyCode: 0))
        }
        #expect(PanelZoomShortcut.command(for: try key("=", .command)) == .step(1))
        #expect(PanelZoomShortcut.command(for: try key("+", [.command, .shift])) == .step(1))
        #expect(PanelZoomShortcut.command(for: try key("-", .command)) == .step(-1))
        #expect(PanelZoomShortcut.command(for: try key("0", .command)) == .reset)
        #expect(PanelZoomShortcut.command(for: try key("-", [])) == nil)
        #expect(PanelZoomShortcut.command(for: try key("=", [.command, .option])) == nil)
    }

    /// One DS pixel covers whole screen pixels (spec 2026-12-19-pixel-perfect-panel-scale): the menu's 0.625 base on
    /// a 2× display drew 2.5 screen pixels per DS pixel. Screen pixels per DS pixel = 2 × base × zoom × backing.
    @Test func panelZoomSnapsToWholeScreenPixelsPerDSPixel() {
        func pixels(_ zoom: CGFloat, base: CGFloat, backing: CGFloat) -> CGFloat { 2 * base * zoom * backing }
        let wide: ClosedRange<CGFloat> = 0.8...2.4
        // Menu, 2×: 2.5 → 3 (about 399 pt wide); 2.25 → 2; the range holds 2…6.
        #expect(PetDisplayPreferences.pixelZoom(1, baseScale: 0.625, backing: 2, limits: wide) == 1.2)
        #expect(PetDisplayPreferences.pixelZoom(0.9, baseScale: 0.625, backing: 2, limits: wide) == 0.8)
        // Battle, 2×: already 2. Menu, 1×: 1.25 → 1.
        #expect(PetDisplayPreferences.pixelZoom(1, baseScale: 0.5, backing: 2, limits: wide) == 1)
        #expect(PetDisplayPreferences.pixelZoom(1, baseScale: 0.625, backing: 1, limits: wide) == 0.8)
        // No whole step inside a narrow screen range: the largest one under its upper bound.
        #expect(PetDisplayPreferences.pixelZoom(1.1, baseScale: 0.625, backing: 2, limits: 1.05...1.15) == 0.8)
        for zoom in stride(from: CGFloat(0.8), through: 2.4, by: 0.05) {
            let snapped = PetDisplayPreferences.pixelZoom(zoom, baseScale: 0.625, backing: 2, limits: wide)
            let value = pixels(snapped, base: 0.625, backing: 2)
            #expect(abs(value - value.rounded()) < 0.0001 && wide.contains(snapped), "\(zoom)")
        }
    }

    /// The sprite's top-left lands on a screen pixel too, not only its size (2026-12-19: Chikorita's 82×86 frame was
    /// drawn 83×87 between pixels). Sizes odd and even, with and without a body centre, at 2× and at zoom 1.25.
    @Test func theDesktopPetSpriteStartsOnAScreenPixel() {
        let canvas = PetSurfaceMetrics.canvas(mini: false)
        for (width, height) in [(42, 44), (41, 43), (37, 38), (44, 37), (29, 35)] {
            for pixelsPerPoint in [CGFloat(2), 2.5, 1] {
                let size = CGSize(width: width, height: height)
                let fit = min(canvas.width / size.width, canvas.height / size.height)
                let scale = PetPixelGrid.unit(fit, pixelsPerPoint: pixelsPerPoint) / fit
                for bodyX in [nil, CGFloat(width) / 2 - 3.3] {
                    let layout = DesktopPetLayout(mini: false, imageSize: size, imageScale: scale, footRow: CGFloat(height - 2),
                                                  nameplateHeight: PetNameplate.height(showsName: true, showsExperience: true))
                        .centringBody(at: bodyX, pixelsPerPoint: pixelsPerPoint)
                    let origin = layout.spriteOrigin
                    for value in [origin.x * pixelsPerPoint, origin.y * pixelsPerPoint] {
                        #expect(abs(value - value.rounded()) < 0.001, "\(width)×\(height) at \(pixelsPerPoint), body \(String(describing: bodyX)): \(origin)")
                    }
                }
            }
        }
    }

    @Test func panelZoomStepsOneScreenPixelPerDSPixelWithinTheScreenLimits() {
        let limits: ClosedRange<CGFloat> = 0.8...2.4
        func step(_ zoom: CGFloat, _ command: PanelZoomCommand) -> CGFloat {
            PetDisplayPreferences.steppedZoom(zoom, by: command, baseScale: 0.625, backing: 2, limits: limits)
        }
        #expect(step(1.2, .step(1)) == 1.6)
        #expect(step(1.2, .step(-1)) == 0.8)
        #expect(step(0.8, .step(-1)) == 0.8)
        #expect(step(2.4, .step(1)) == 2.4)
        // From an off-step zoom (a saved 1.0), + lands on the next step above the snapped 3 pixels.
        #expect(step(1, .step(1)) == 1.6)
        // ⌘0 is the default step, pulled into this screen's range.
        #expect(step(2, .reset) == 1.2)
        #expect(PetDisplayPreferences.steppedZoom(2, by: .reset, baseScale: 0.625, backing: 2, limits: 1.6...2.4) == 1.6)
    }

    @Test func panelZoomLimitsFollowTheScreenSize() {
        let menu = CGSize(width: 532, height: 432), battle = CGSize(width: 532, height: 816)
        // 14" MacBook Pro: the original 0.8–2.4× range already fits inside 90% of the screen.
        let laptop = CGRect(x: 0, y: 70, width: 1512, height: 870)
        #expect(PetDisplayPreferences.zoomLimits(baseScale: 0.625, unscaled: menu, visibleFrame: laptop) == 0.8...2.4)
        // A large display raises the minimum to 20% of its usable height, so the panel never becomes a speck.
        let large = CGRect(x: 0, y: 0, width: 2560, height: 1400)
        let largeLimits = PetDisplayPreferences.zoomLimits(baseScale: 0.625, unscaled: menu, visibleFrame: large)
        #expect(abs(menu.height * 0.625 * largeLimits.lowerBound - 280) < 0.001)
        // A portrait display takes the 20% from its shorter (width) side, so the menu can shrink to 288pt, not 507pt.
        let portrait = CGRect(x: 0, y: 0, width: 1440, height: 2535)
        let portraitLimits = PetDisplayPreferences.zoomLimits(baseScale: 0.625, unscaled: menu, visibleFrame: portrait)
        #expect(abs(menu.height * 0.625 * portraitLimits.lowerBound - 288) < 0.001)
        // A small display lowers the maximum so the whole panel stays within 90% of the usable area.
        let small = CGRect(x: 0, y: 0, width: 1280, height: 700)
        let smallLimits = PetDisplayPreferences.zoomLimits(baseScale: 0.5, unscaled: battle, visibleFrame: small)
        #expect(abs(battle.height * 0.5 * smallLimits.upperBound - 630) < 0.001)
        #expect(smallLimits.lowerBound == 0.8)
        // A stored zoom from a bigger screen is pulled into the smaller screen's range.
        #expect(PetDisplayPreferences.clampedZoom(2.4, baseScale: 0.5, unscaled: battle, visibleFrame: small) == smallLimits.upperBound)
    }

    @Test func edgeResizeKeepsThePanelOnTheScreen() {
        let laptop = CGRect(x: 0, y: 70, width: 1512, height: 870)
        let start = CGRect(x: 1000, y: 100, width: 332.5, height: 270)
        let range: ClosedRange<CGFloat> = 266...798
        // Dragging the bottom-right corner far out: the bottom edge stops at the Dock, the right edge at the screen.
        let grown = PetDisplayPreferences.edgeResizeFrame(start: start, proposedWidth: 2_000, fromLeft: false, fromTop: false,
                                                          widthRange: range, visibleFrame: laptop)
        #expect(laptop.contains(grown))
        #expect(abs(grown.maxY - start.maxY) < 0.001 && abs(grown.minX - start.minX) < 0.001)
        #expect(abs(grown.width / grown.height - start.width / start.height) < 0.001)
        // Dragging the top-left corner up and left keeps the panel under the menu bar and right of the screen edge.
        let corner = CGRect(x: 40, y: 600, width: 332.5, height: 270)
        let up = PetDisplayPreferences.edgeResizeFrame(start: corner, proposedWidth: 2_000, fromLeft: true, fromTop: true,
                                                       widthRange: range, visibleFrame: laptop)
        #expect(laptop.contains(up))
        #expect(abs(up.minY - corner.minY) < 0.001 && abs(up.maxX - corner.maxX) < 0.001)
        // The right edge alone with the bottom on the Dock: the panel slides up to keep growing, like a browser window.
        let docked = CGRect(x: 300, y: laptop.minY, width: 332.5, height: 270)
        let side = PetDisplayPreferences.edgeResizeFrame(start: docked, proposedWidth: 532, fromLeft: false, fromTop: false,
                                                         slidesX: false, slidesY: true, widthRange: range, visibleFrame: laptop)
        #expect(abs(side.width - 532) < 0.001 && side.minY == laptop.minY && side.minX == docked.minX)
        // The bottom edge alone with the right side at the screen edge: the panel slides left.
        let right = CGRect(x: laptop.maxX - 332.5, y: 400, width: 332.5, height: 270)
        let down = PetDisplayPreferences.edgeResizeFrame(start: right, proposedWidth: 532, fromLeft: false, fromTop: false,
                                                         slidesX: true, slidesY: false, widthRange: range, visibleFrame: laptop)
        #expect(abs(down.width - 532) < 0.001 && down.maxX == laptop.maxX && down.maxY == right.maxY)
        // Shrinking stops at the minimum width.
        let shrunk = PetDisplayPreferences.edgeResizeFrame(start: start, proposedWidth: 10, fromLeft: false, fromTop: false,
                                                           widthRange: range, visibleFrame: laptop)
        #expect(shrunk.width == 266)
    }

    // 2026-12-20: an edge drag of a 266 pt panel to about 325 pt (zoom 0.977, 2.44 screen pixels per DS pixel) snapped
    // back to 266 pt on release. A dragged size now stays as dragged, like a browser window; ⌘+/⌘−/⌘0 and the first
    // size still land on whole-pixel steps.
    @Test func aDraggedPanelSizeStaysAndOnlyTheZoomKeysStep() throws {
        let defaults = try defaults()
        let frame = CGRect(x: 10, y: 20, width: 325, height: 264)
        func opening() -> CGFloat {
            PetDisplayPreferences.openingZoom(baseScale: 0.625, backing: 2, limits: 0.8...2.4, in: defaults)
        }
        #expect(opening() == 1.2) // nothing saved: the default whole-pixel step
        PetDisplayPreferences.savePanel(zoom: 0.977, frame: frame, dragged: true, in: defaults)
        #expect(abs(opening() - 0.977) < 0.001)
        // Moving the panel afterwards keeps the dragged size.
        PetDisplayPreferences.savePanel(zoom: 0.977, frame: frame.offsetBy(dx: 40, dy: 0), in: defaults)
        #expect(abs(opening() - 0.977) < 0.001)
        // A dragged size outside this screen's limits is pulled in.
        PetDisplayPreferences.savePanel(zoom: 2.4, frame: frame, dragged: true, in: defaults)
        #expect(PetDisplayPreferences.openingZoom(baseScale: 0.625, backing: 2, limits: 0.8...1.5, in: defaults) == 1.5)
        // ⌘+/⌘− save a whole-pixel step; a saved off-step zoom that was not dragged opens on the nearest step.
        PetDisplayPreferences.savePanel(zoom: 0.977, frame: frame, dragged: false, in: defaults)
        #expect(opening() == 0.8)
    }

    @Test func launchResetKeepsThePanelSizeAndForgetsItsPlace() throws {
        let defaults = try defaults()
        PetDisplayPreferences.savePanel(zoom: 1.6, frame: CGRect(x: 10, y: 20, width: 532, height: 432), in: defaults)
        defaults.set(2.0, forKey: PetDisplayPreferences.petScaleKey)
        PetDisplayPreferences.resetPanelForLaunch(in: defaults)
        // The resized panel keeps its size after a relaunch (an update included); only the place resets.
        #expect(abs(PetDisplayPreferences.panelZoom(in: defaults) - 1.6) < 0.001)
        #expect(PetDisplayPreferences.panelTopLeft(in: defaults) == nil)
        // The desktop pet's own size is a separate setting and stays.
        #expect(PetDisplayPreferences.petScale(in: defaults) == 2)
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
        PetDisplayPreferences.savePanel(zoom: 1.5, frame: frame, in: defaults)
        #expect(abs(PetDisplayPreferences.panelZoom(in: defaults) - 1.5) < 0.0001)
        let topLeft = try #require(PetDisplayPreferences.panelTopLeft(in: defaults))
        #expect(topLeft == CGPoint(x: frame.minX, y: frame.maxY))

        let restored = PetDisplayPreferences.frame(topLeft: topLeft, size: frame.size, visibleFrame: laptop)
        #expect(restored.origin == frame.origin)
        let offscreen = PetDisplayPreferences.frame(topLeft: CGPoint(x: 5_000, y: 5_000), size: frame.size, visibleFrame: laptop)
        #expect(laptop.contains(offscreen))

        // Menu → PC → menu from the same resting corner: the taller screen is pushed up to fit, the menu returns.
        let resting = CGPoint(x: 100, y: laptop.minY + 280)
        let menu = CGSize(width: 332, height: 270), storage = CGSize(width: 266, height: 408)
        let before = PetDisplayPreferences.frame(topLeft: resting, size: menu, visibleFrame: laptop)
        let pushed = PetDisplayPreferences.frame(topLeft: resting, size: storage, visibleFrame: laptop)
        #expect(pushed.minY == laptop.minY && pushed.maxY > before.maxY)
        #expect(PetDisplayPreferences.frame(topLeft: resting, size: menu, visibleFrame: laptop) == before)
    }

    /// The body, not the trimmed frame (body + tail), sits over the nameplate (2026-12-15: Charmeleon's body was
    /// 14 pt off its name and EXP bar). Body centre: mean x of pixels with alpha > 0.1. Rendered to
    /// `docs/generated/hgss-audit/desktop-pet-<species>[-right].png`.
    @MainActor @Test(arguments: [("Charmeleon", 5), ("Arbok", 24), ("Bulbasaur", 1), ("Squirtle", 7)])
    func theBodySitsOverTheNameplateHoweverThePetFaces(species: String, dex: Int) throws {
        let bundle = Bundle(for: FakeRecoveryStore.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        // The first sheet frame, as `PokemonSpriteLoader` crops it.
        let sheet = try #require(bundle.url(forResource: "\(dex)", withExtension: "json"))
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: sheet)) as? [String: Any])
        let texture = try #require((json["textures"] as? [[String: Any]])?.first)
        let frames = try #require(texture["frames"] as? [[String: Any]])
        let frame = try #require(frames.first?["frame"] as? [String: Int])
        let png = try #require(bundle.url(forResource: "\(dex)", withExtension: "png"))
        let source = try #require(NSImage(contentsOf: png)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let cropped = try #require(source.cropping(to: CGRect(x: frame["x"]!, y: frame["y"]!, width: frame["w"]!, height: frame["h"]!)))
        let sprite = NSImage(cgImage: cropped, size: CGSize(width: cropped.width, height: cropped.height))
        let surface = PetSurfaceMetrics.size(hasPokemon: true)
        for walkingRight in [false, true] {
            let store = try FakeRecoveryStore(party: [GamePokemon(species: species, level: 20)], item: .potion)
            let name = "desktop-pet-\(species.lowercased())\(walkingRight ? "-right" : "")"
            // A window, not `ImageRenderer`: the pet view holds AppKit views that the renderer cannot draw.
            let host = NSHostingView(rootView: PetView(tokenUsageStore: store, sprite: { _ in sprite }, walkingRight: walkingRight)
                .environment(\.hgssAssetBundle, bundle))
            host.frame = CGRect(origin: .zero, size: surface)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.backgroundColor = .clear
            window.isOpaque = false
            window.contentView = host
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            bitmap.size = surface
            host.cacheDisplay(in: host.bounds, to: bitmap)
            var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) { root.deleteLastPathComponent() }
            let directory = AuditOutput.directory(root: root)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try bitmap.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent("\(name).png"))

            func visible(_ x: Int, _ y: Int) -> Bool { (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 }
            let rows = (0..<bitmap.pixelsHigh).filter { y in (0..<bitmap.pixelsWide).contains { visible($0, y) } }
            if species == "Squirtle" {
                // An invitation belongs in the panel. It must not cover or move the desktop pet.
                let player = TradeCenterTests.Player("Host", starter: "Squirtle", seed: 4)
                defer { withExtendedLifetime(player) {} }
                let other = TradeCenterTests.Player("Guest", starter: "Charmander", seed: 7)
                player.center.listenForInvitations { _ in true }
                player.link.onMessage?(.request(try #require(other.game.tradeTrainer), session: UUID()))
                store.tradeCenter = player.center
                try #require(store.tradeCenter?.session?.phase == .incoming)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.08))
                let pending = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                pending.size = surface
                host.cacheDisplay(in: host.bounds, to: pending)
                let data = try #require(pending.representation(using: .png, properties: [:]))
                try data.write(to: directory.appendingPathComponent("\(name)-request.png"))
                let original = try #require(bitmap.representation(using: .png, properties: [:]))
                #expect(data == original)
            }
            // From the bottom: the nameplate's rows, then the empty foot gap, then the sprite.
            let plateTop = try #require(rows.reversed().first { !rows.contains($0 - 1) })
            let plateColumns = (0..<bitmap.pixelsWide).filter { x in (plateTop..<bitmap.pixelsHigh).contains { visible(x, $0) } }
            let plateCentre = CGFloat(plateColumns.first! + plateColumns.last! + 1) / 2
            var sum = 0.0, count = 0.0
            for y in 0..<plateTop { for x in 0..<bitmap.pixelsWide where visible(x, y) { sum += Double(x) + 0.5; count += 1 } }
            let bodyCentre = CGFloat(sum / count), pixels = CGFloat(bitmap.pixelsWide) / surface.width
            // The name is centred by its advance width; its ink sits up to half a font pixel (about 1.3 px here) to
            // the left, by the last glyph's trailing space (이상해씨: 1.5 px).
            #expect(abs(plateCentre - CGFloat(bitmap.pixelsWide) / 2) <= 2, "\(name): nameplate off the surface centre")
            // Within the shift's rounding (half a screen pixel) and the art pixel's own sampling.
            #expect(abs(bodyCentre - plateCentre) / pixels <= 1, "\(name): body \(bodyCentre / pixels) pt, nameplate \(plateCentre / pixels) pt")
        }
    }

    @Test func theShiftKeepsAFrameNearTheSurfaceWidthInside() {
        let wide = DesktopPetLayout(mini: false, imageSize: CGSize(width: 100, height: 40), imageScale: 1, footRow: 40, nameplateHeight: 0)
            .centringBody(at: 5, pixelsPerPoint: 2)
        // 100 image points fill the 120 pt canvas: 12 pt each side of the 144 pt surface, and no more.
        #expect(wide.shift == 12)
        let mirrored = DesktopPetLayout(mini: false, imageSize: CGSize(width: 100, height: 100), imageScale: 1, footRow: 100, nameplateHeight: 0)
            .centringBody(at: 100 - 41.3, pixelsPerPoint: 2)
        // (50 - 58.7) × 1.12 = -9.744, rounded to whole pixels at 2×; the frame then already starts on a pixel.
        #expect(abs(mirrored.shift - -9.5) < 1e-9)
    }
}
