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

    /// Right-click 크게/작게 steps. 3× (432×468pt) is about half of a 14" MacBook Pro's usable height (~870pt of 982pt).
    public static let petScaleRange: ClosedRange<Double> = 0.5...3
    static let petScaleStep = 0.25
    /// Multiplier on the default panel scale (menu 0.625, battle 0.5): menu 0.5–1.5×, battle 0.4–1.2×.
    static let panelZoomRange: ClosedRange<CGFloat> = 0.8...2.4
    /// Screen-relative bounds on top of `panelZoomRange`: the panel height is at least 20% of the usable area's
    /// shorter side and at most 90% of the usable width and height, so it is never a speck nor covers the whole display.
    static let panelScreenShare: ClosedRange<CGFloat> = 0.2...0.9
    /// One ⌘+/⌘− step of the panel zoom.
    static let panelZoomStep: CGFloat = 0.1

    public static func petScale(in defaults: UserDefaults = .standard) -> Double {
        let stored = defaults.object(forKey: petScaleKey) as? Double ?? 1
        return min(max(stored, petScaleRange.lowerBound), petScaleRange.upperBound)
    }

    /// `picture` tells what a scale draws (screen pixels per art pixel). Pixel snapping can give neighbouring scales
    /// the same picture, so the step moves on to the next scale that looks different and stays put if none does.
    static func stepPetScale(by steps: Int, in defaults: UserDefaults = .standard, picture: ((Double) -> CGFloat)? = nil) {
        let current = petScale(in: defaults)
        var next = current
        repeat {
            let candidate = next + Double(steps) * petScaleStep
            guard petScaleRange.contains(candidate) else { break }
            next = candidate
        } while picture.map { $0(next) == $0(current) } ?? false
        if let picture, picture(next) == picture(current) { return }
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
    static func savePanel(zoom: CGFloat, frame: CGRect, in defaults: UserDefaults = .standard) {
        defaults.set(Double(min(max(zoom, panelZoomRange.lowerBound), panelZoomRange.upperBound)), forKey: panelZoomKey)
        defaults.set([Double(frame.minX), Double(frame.maxY)], forKey: panelTopLeftKey)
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

    /// ⌘+/⌘− move to the next 0.1 step, ⌘0 to the default; both stay within this screen's `limits`.
    static func steppedZoom(_ zoom: CGFloat, by command: PanelZoomCommand, limits: ClosedRange<CGFloat>) -> CGFloat {
        let target: CGFloat
        switch command {
        case .reset: target = 1
        case let .step(steps):
            let grid = zoom / panelZoomStep
            // From an off-grid zoom, the first step lands on the neighbouring grid line.
            let next = steps > 0 ? (grid + 0.0001).rounded(.down) + CGFloat(steps) : (grid - 0.0001).rounded(.up) + CGFloat(steps)
            target = next * panelZoomStep
        }
        return min(max(target, limits.lowerBound), limits.upperBound)
    }

    /// The largest game-screen zoom that fits the window whole, within `limits`.
    static func fittedZoom(windowSize: CGSize, baseScale: CGFloat, unscaled: CGSize, limits: ClosedRange<CGFloat>) -> CGFloat {
        let fit = min(windowSize.width / unscaled.width, windowSize.height / unscaled.height) / baseScale
        return min(max(fit, limits.lowerBound), limits.upperBound)
    }

    /// Each launch (an update relaunch too) opens the panel at its default place; the size the user set is kept and
    /// still clamped to the current screen when the panel opens.
    public static func resetPanelForLaunch(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: panelTopLeftKey)
    }

    /// One step of an edge or corner resize, as a browser window does: only the dragged edges move, each axis stays
    /// at least `minimumSize`, and the moving edges stop at the visible screen area. `delta` is the pointer's move.
    static func edgeResizeFrame(start: CGRect, delta: CGVector, edges: PanelResizeEdges, minimumSize: CGSize,
                                visibleFrame: CGRect) -> CGRect {
        var frame = start
        if edges.contains(.left) {
            frame.origin.x = min(max(start.minX + delta.dx, visibleFrame.minX), start.maxX - minimumSize.width)
            frame.size.width = start.maxX - frame.minX
        } else if edges.contains(.right) {
            frame.size.width = min(max(start.width + delta.dx, minimumSize.width), visibleFrame.maxX - start.minX)
        }
        if edges.contains(.bottom) {
            frame.origin.y = min(max(start.minY + delta.dy, visibleFrame.minY), start.maxY - minimumSize.height)
            frame.size.height = start.maxY - frame.minY
        } else if edges.contains(.top) {
            frame.size.height = min(max(start.height + delta.dy, minimumSize.height), visibleFrame.maxY - start.minY)
        }
        return frame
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

/// Which edges of the game panel a resize drag moves.
struct PanelResizeEdges: OptionSet {
    let rawValue: Int
    static let left = PanelResizeEdges(rawValue: 1), right = PanelResizeEdges(rawValue: 2)
    static let bottom = PanelResizeEdges(rawValue: 4), top = PanelResizeEdges(rawValue: 8)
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
