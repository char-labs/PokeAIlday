import AppKit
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

    /// Report 2026-11-24: a mini Pikachu looked the same at neighbouring scales because of pixel snapping.
    @Test func petScaleStepSkipsScalesThatDrawTheSamePicture() throws {
        let defaults = try defaults()
        // 1.2pt per art pixel on a 2× display: 1.5 and 1.75 both draw 4 screen pixels per art pixel.
        let picture: (Double) -> CGFloat = { PetPixelGrid.pixels(1.2, zoom: $0, displayScale: 2) }
        #expect(picture(1.5) == 4 && picture(1.75) == 4)
        defaults.set(1.25, forKey: PetDisplayPreferences.petScaleKey)
        var seen = [picture(1.25)]
        for _ in 0..<20 {
            let before = PetDisplayPreferences.petScale(in: defaults)
            PetDisplayPreferences.stepPetScale(by: 1, in: defaults, picture: picture)
            let after = PetDisplayPreferences.petScale(in: defaults)
            if after == before { break }
            #expect(picture(after) > seen.last!)
            seen.append(picture(after))
        }
        #expect(seen == [3, 4, 5, 6, 7])
        for _ in 0..<20 { PetDisplayPreferences.stepPetScale(by: -1, in: defaults, picture: picture) }
        #expect(PetDisplayPreferences.petScale(in: defaults) == 0.5)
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

    @Test func panelZoomStepsByATenthWithinTheScreenLimits() {
        let limits: ClosedRange<CGFloat> = 1.0667...2.4
        // Steps land on the 0.1 grid, so 1.0667 goes to 1.1 and back down to the limit.
        #expect(abs(PetDisplayPreferences.steppedZoom(1.0667, by: .step(1), limits: limits) - 1.1) < 0.0001)
        #expect(PetDisplayPreferences.steppedZoom(1.1, by: .step(-1), limits: limits) == limits.lowerBound)
        #expect(abs(PetDisplayPreferences.steppedZoom(1.5, by: .step(-1), limits: limits) - 1.4) < 0.0001)
        #expect(PetDisplayPreferences.steppedZoom(2.4, by: .step(1), limits: limits) == 2.4)
        // ⌘0 is the default size, pulled into this screen's range.
        #expect(PetDisplayPreferences.steppedZoom(2, by: .reset, limits: 0.8...2.4) == 1)
        #expect(PetDisplayPreferences.steppedZoom(2, by: .reset, limits: limits) == limits.lowerBound)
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

    @Test func edgeResizeMovesOnlyTheDraggedEdgesAndStaysOnTheScreen() {
        let laptop = CGRect(x: 0, y: 70, width: 1512, height: 870)
        let start = CGRect(x: 1000, y: 100, width: 332.5, height: 270)
        let minimum = CGSize(width: 266, height: 216)
        // The right edge changes only the width, like a browser window.
        let wider = PetDisplayPreferences.edgeResizeFrame(start: start, delta: CGVector(dx: 100, dy: 0), edges: .right,
                                                          minimumSize: minimum, visibleFrame: laptop)
        #expect(wider == CGRect(x: 1000, y: 100, width: 432.5, height: 270))
        // The top edge changes only the height and keeps the bottom.
        let taller = PetDisplayPreferences.edgeResizeFrame(start: start, delta: CGVector(dx: 0, dy: 50), edges: .top,
                                                           minimumSize: minimum, visibleFrame: laptop)
        #expect(taller == CGRect(x: 1000, y: 100, width: 332.5, height: 320))
        // Dragging the bottom-right corner far out: the bottom edge stops at the Dock, the right edge at the screen.
        let grown = PetDisplayPreferences.edgeResizeFrame(start: start, delta: CGVector(dx: 2_000, dy: -2_000),
                                                          edges: [.right, .bottom], minimumSize: minimum, visibleFrame: laptop)
        #expect(laptop.contains(grown))
        #expect(grown.maxX == laptop.maxX && grown.minY == laptop.minY && grown.maxY == start.maxY && grown.minX == start.minX)
        // Dragging the top-left corner up and left keeps the panel under the menu bar and right of the screen edge.
        let corner = CGRect(x: 40, y: 600, width: 332.5, height: 270)
        let up = PetDisplayPreferences.edgeResizeFrame(start: corner, delta: CGVector(dx: -2_000, dy: 2_000), edges: [.left, .top],
                                                       minimumSize: minimum, visibleFrame: laptop)
        #expect(laptop.contains(up))
        #expect(up.minY == corner.minY && up.maxX == corner.maxX)
        // Shrinking stops at the minimum size on each axis.
        let shrunk = PetDisplayPreferences.edgeResizeFrame(start: start, delta: CGVector(dx: -1_000, dy: 1_000),
                                                           edges: [.right, .bottom], minimumSize: minimum, visibleFrame: laptop)
        #expect(shrunk.size == minimum && shrunk.maxY == start.maxY)
    }

    @Test func theGameScreenFitsTheWindowWithinTheZoomRange() {
        let menu = CGSize(width: 532, height: 432)
        // A wide window is limited by its height; the rest is margin.
        #expect(abs(PetDisplayPreferences.fittedZoom(windowSize: CGSize(width: 800, height: 270), baseScale: 0.625,
                                                     unscaled: menu, limits: 0.8...2.4) - 1) < 0.0001)
        #expect(PetDisplayPreferences.fittedZoom(windowSize: CGSize(width: 4_000, height: 4_000), baseScale: 0.625,
                                                 unscaled: menu, limits: 0.8...2.4) == 2.4)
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
}
