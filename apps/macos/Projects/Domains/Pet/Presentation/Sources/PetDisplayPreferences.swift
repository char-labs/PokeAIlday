import AppKit

/// User-chosen sizes and the game panel position, kept only in local UserDefaults.
public enum PetDisplayPreferences {
    public static let petScaleKey = "pet-scale"
    public static let miniPetKey = "pet-uses-mini-icon"
    /// Right-click toggles for the small name and EXP bar under the desktop pet. Both default to shown.
    public static let showsNameKey = "pet-shows-name"
    public static let showsExperienceKey = "pet-shows-experience"
    static let panelZoomKey = "game-panel-zoom"
    static let panelTopLeftKey = "game-panel-top-left"

    /// ⌘+/⌘− steps. 3× (432×468pt) is about half of a 14" MacBook Pro's usable height (~870pt of 982pt).
    public static let petScaleRange: ClosedRange<Double> = 0.5...3
    static let petScaleStep = 0.25
    /// Multiplier on the default panel scale (menu 0.625, battle 0.5): menu 0.5–1.5×, battle 0.4–1.2×.
    static let panelZoomRange: ClosedRange<CGFloat> = 0.8...2.4

    public static func petScale(in defaults: UserDefaults = .standard) -> Double {
        let stored = defaults.object(forKey: petScaleKey) as? Double ?? 1
        return min(max(stored, petScaleRange.lowerBound), petScaleRange.upperBound)
    }

    static func stepPetScale(by steps: Int, in defaults: UserDefaults = .standard) {
        let next = petScale(in: defaults) + Double(steps) * petScaleStep
        defaults.set(min(max(next, petScaleRange.lowerBound), petScaleRange.upperBound), forKey: petScaleKey)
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

    static func savePanel(frame: CGRect, baseScale: CGFloat, unscaledWidth: CGFloat, in defaults: UserDefaults = .standard) {
        let zoom = frame.width / (unscaledWidth * baseScale)
        defaults.set(Double(min(max(zoom, panelZoomRange.lowerBound), panelZoomRange.upperBound)), forKey: panelZoomKey)
        defaults.set([Double(frame.minX), Double(frame.maxY)], forKey: panelTopLeftKey)
    }

    /// Largest zoom whose panel still fits inside the visible screen area.
    static func clampedZoom(_ zoom: CGFloat, baseScale: CGFloat, unscaled: CGSize, visibleFrame: CGRect) -> CGFloat {
        let fit = min(visibleFrame.width / (unscaled.width * baseScale), visibleFrame.height / (unscaled.height * baseScale))
        return max(min(zoom, panelZoomRange.upperBound, fit), min(panelZoomRange.lowerBound, fit))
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

/// Read only while the game panel is open, so other apps keep their own ⌘+/⌘− zoom.
enum PetDisplayShortcut {
    /// ⌘+ (also ⌘= and ⌘⇧=) grows the pet, ⌘− shrinks it.
    static func steps(for event: NSEvent) -> Int? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.shift)
        guard flags == .command else { return nil }
        switch event.charactersIgnoringModifiers {
        case "=", "+": return 1
        case "-": return -1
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
