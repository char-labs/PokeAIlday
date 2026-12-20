import AppKit

/// User-chosen sizes and the game panel position, kept only in local UserDefaults.
public enum PetDisplayPreferences {
    public static let petScaleKey = "pet-scale"
    public static let walkingKey = "pet-allows-window-walking"
    public static let miniPetKey = "pet-uses-mini-icon"
    /// Right-click toggles for the small name and EXP bar under the desktop pet. Both default to shown.
    public static let showsNameKey = "pet-shows-name"
    public static let showsExperienceKey = "pet-shows-experience"
    static let panelZoomKey = "game-panel-zoom"
    static let panelTopLeftKey = "game-panel-top-left"
    /// Set when the user last sized the panel by dragging an edge, so that size is kept as dragged.
    static let panelZoomDraggedKey = "game-panel-zoom-dragged"

    /// Right-click 크게/작게 steps. 3× (432×468pt) is about half of a 14" MacBook Pro's usable height (~870pt of 982pt).
    public static let petScaleRange: ClosedRange<Double> = 0.5...3
    static let petScaleStep = 0.25
    /// Multiplier on the default panel scale (menu 0.625, battle 0.5): menu 0.5–1.5×, battle 0.4–1.2×.
    static let panelZoomRange: ClosedRange<CGFloat> = 0.8...2.4
    /// Screen-relative bounds on top of `panelZoomRange`: the panel height is at least 20% of the usable area's
    /// shorter side and at most 90% of the usable width and height, so it is never a speck nor covers the whole display.
    static let panelScreenShare: ClosedRange<CGFloat> = 0.2...0.9

    public static func petScale(in defaults: UserDefaults = .standard) -> Double {
        let stored = defaults.object(forKey: petScaleKey) as? Double ?? 1
        return min(max(stored, petScaleRange.lowerBound), petScaleRange.upperBound)
    }

    /// One 0.25 step; every step draws its own size (`PetPixelGrid.spriteUnit`).
    static func stepPetScale(by steps: Int, in defaults: UserDefaults = .standard) {
        let next = petScale(in: defaults) + Double(steps) * petScaleStep
        guard petScaleRange.contains(next) else { return }
        defaults.set(next, forKey: petScaleKey)
    }

    static func panelZoom(in defaults: UserDefaults = .standard) -> CGFloat {
        let stored = defaults.object(forKey: panelZoomKey) as? Double ?? 1
        return min(max(CGFloat(stored), panelZoomRange.lowerBound), panelZoomRange.upperBound)
    }

    /// Top-left corner in screen coordinates, set once the user moves or resizes the panel.
    static func panelTopLeft(in defaults: UserDefaults = .standard) -> CGPoint? {
        guard let values = defaults.array(forKey: panelTopLeftKey) as? [Double], values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    /// `zoom` is the game screen's, not the window's: a resized window can hold margins around it.
    /// `dragged` records how the size was chosen (an edge drag or ⌘+/⌘−/⌘0); `nil` (a move) keeps the last answer.
    static func savePanel(zoom: CGFloat, frame: CGRect, dragged: Bool? = nil, in defaults: UserDefaults = .standard) {
        defaults.set(Double(min(max(zoom, panelZoomRange.lowerBound), panelZoomRange.upperBound)), forKey: panelZoomKey)
        defaults.set([Double(frame.minX), Double(frame.maxY)], forKey: panelTopLeftKey)
        if let dragged { defaults.set(dragged, forKey: panelZoomDraggedKey) }
    }

    /// The zoom the panel is drawn at on this screen: a dragged size as dragged (within `limits`), like a browser
    /// window; otherwise the nearest whole-pixel step (spec 2026-12-19-pixel-perfect-panel-scale).
    static func openingZoom(baseScale: CGFloat, backing: CGFloat, limits: ClosedRange<CGFloat>,
                            in defaults: UserDefaults = .standard) -> CGFloat {
        let zoom = panelZoom(in: defaults)
        if defaults.bool(forKey: panelZoomDraggedKey) { return min(max(zoom, limits.lowerBound), limits.upperBound) }
        return pixelZoom(zoom, baseScale: baseScale, backing: backing, limits: limits)
    }

    /// Zooms the panel may take on this screen: `panelZoomRange` narrowed by `panelScreenShare` of the visible area.
    static func zoomLimits(baseScale: CGFloat, unscaled: CGSize, visibleFrame: CGRect) -> ClosedRange<CGFloat> {
        let width = unscaled.width * baseScale, height = unscaled.height * baseScale
        let fit = panelScreenShare.upperBound * min(visibleFrame.width / width, visibleFrame.height / height)
        let upper = min(panelZoomRange.upperBound, fit)
        // Shorter side, so a portrait display's height does not push the minimum up.
        let shortSide = min(visibleFrame.width, visibleFrame.height)
        let lower = min(max(panelZoomRange.lowerBound, panelScreenShare.lowerBound * shortSide / height), upper)
        return lower...upper
    }

    static func clampedZoom(_ zoom: CGFloat, baseScale: CGFloat, unscaled: CGSize, visibleFrame: CGRect) -> CGFloat {
        let limits = zoomLimits(baseScale: baseScale, unscaled: unscaled, visibleFrame: visibleFrame)
        return min(max(zoom, limits.lowerBound), limits.upperBound)
    }

    /// Screen pixels one DS pixel covers: the canvas is 512 pt for 256 DS pixels at scale 1.
    private static func screenPixels(_ zoom: CGFloat, baseScale: CGFloat, backing: CGFloat) -> CGFloat {
        2 * baseScale * zoom * backing
    }

    /// Whole screen pixels per DS pixel that fit `limits`: the lowest and highest, never below one.
    private static func pixelSteps(baseScale: CGFloat, backing: CGFloat, limits: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        let high = max(1, (screenPixels(limits.upperBound, baseScale: baseScale, backing: backing) + 0.0001).rounded(.down))
        let low = min(high, max(1, (screenPixels(limits.lowerBound, baseScale: baseScale, backing: backing) - 0.0001).rounded(.up)))
        return low...high
    }

    /// The zoom drawing one DS pixel on whole screen pixels, nearest to `zoom` (ties to the larger) within `limits`;
    /// without a whole step inside them, the largest one under the upper bound (spec 2026-12-19-pixel-perfect-panel-scale).
    static func pixelZoom(_ zoom: CGFloat, baseScale: CGFloat, backing: CGFloat, limits: ClosedRange<CGFloat>) -> CGFloat {
        let steps = pixelSteps(baseScale: baseScale, backing: backing, limits: limits)
        let pixels = min(max(screenPixels(zoom, baseScale: baseScale, backing: backing).rounded(), steps.lowerBound), steps.upperBound)
        return pixels / screenPixels(1, baseScale: baseScale, backing: backing)
    }

    /// ⌘+/⌘− move one screen pixel per DS pixel, ⌘0 to the default step; both stay within this screen's `limits`.
    static func steppedZoom(_ zoom: CGFloat, by command: PanelZoomCommand, baseScale: CGFloat, backing: CGFloat,
                            limits: ClosedRange<CGFloat>) -> CGFloat {
        let unit = screenPixels(1, baseScale: baseScale, backing: backing)
        switch command {
        case .reset: return pixelZoom(1, baseScale: baseScale, backing: backing, limits: limits)
        case let .step(steps):
            let range = pixelSteps(baseScale: baseScale, backing: backing, limits: limits)
            let current = pixelZoom(zoom, baseScale: baseScale, backing: backing, limits: limits) * unit
            return min(max(current + CGFloat(steps), range.lowerBound), range.upperBound) / unit
        }
    }

    /// Each launch (an update relaunch too) opens the panel at its default place; the size the user set is kept and
    /// still clamped to the current screen when the panel opens.
    public static func resetPanelForLaunch(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: panelTopLeftKey)
    }

    /// One step of an edge or corner resize: keeps the aspect ratio and the opposite edges, stays in `widthRange`,
    /// and stops where the moving edges reach the visible screen area. An axis the drag does not move (`slidesX` for a
    /// top or bottom edge, `slidesY` for a side edge) slides back inside the screen instead of stopping the growth.
    static func edgeResizeFrame(start: CGRect, proposedWidth: CGFloat, fromLeft: Bool, fromTop: Bool,
                                slidesX: Bool = false, slidesY: Bool = false,
                                widthRange: ClosedRange<CGFloat>, visibleFrame: CGRect) -> CGRect {
        let aspect = start.width / start.height
        let roomWidth = slidesX ? visibleFrame.width : fromLeft ? start.maxX - visibleFrame.minX : visibleFrame.maxX - start.minX
        let roomHeight = slidesY ? visibleFrame.height : fromTop ? visibleFrame.maxY - start.minY : start.maxY - visibleFrame.minY
        let upper = max(widthRange.lowerBound, min(widthRange.upperBound, roomWidth, roomHeight * aspect))
        let width = min(max(proposedWidth, widthRange.lowerBound), upper)
        let height = width / aspect
        var x = fromLeft ? start.maxX - width : start.minX
        var y = fromTop ? start.minY : start.maxY - height
        if slidesX { x = min(max(x, visibleFrame.minX), visibleFrame.maxX - width) }
        if slidesY { y = min(max(y, visibleFrame.minY), visibleFrame.maxY - height) }
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Resizes the pet window around its center, then pulls it back inside the visible screen area.
    public static func petFrame(current: CGRect, size: CGSize, visibleFrame: CGRect) -> CGRect {
        let x = max(visibleFrame.minX, min(current.midX - size.width / 2, visibleFrame.maxX - size.width))
        let y = max(visibleFrame.minY, min(current.midY - size.height / 2, visibleFrame.maxY - size.height))
        return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
    }

    /// Keeps a remembered top-left corner while pulling the whole panel back on screen.
    static func frame(topLeft: CGPoint, size: CGSize, visibleFrame: CGRect) -> CGRect {
        let x = max(visibleFrame.minX, min(topLeft.x, visibleFrame.maxX - size.width))
        let y = max(visibleFrame.minY, min(topLeft.y - size.height, visibleFrame.maxY - size.height))
        return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
    }
}

enum PanelZoomCommand: Equatable {
    case step(Int)
    case reset
}

/// Read only while the game panel is open, so other apps keep their own ⌘+/⌘−/⌘0 zoom.
enum PanelZoomShortcut {
    /// ⌘+ (also ⌘= and ⌘⇧=) zooms the panel in, ⌘− out, ⌘0 back to the default size, as in a browser.
    static func command(for event: NSEvent) -> PanelZoomCommand? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.shift)
        guard flags == .command else { return nil }
        switch event.charactersIgnoringModifiers {
        case "=", "+": return .step(1)
        case "-": return .step(-1)
        case "0": return .reset
        default: return nil
        }
    }
}

/// ⌘Q quits while one of the app's windows (game panel or a clicked pet) receives keys. Matches the physical Q key
/// so it also works with a Korean input source.
public enum AppQuitShortcut {
    static let qKeyCode: UInt16 = 12

    public static func matches(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.keyCode == qKeyCode
            && event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command
    }
}
