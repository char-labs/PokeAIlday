import AppKit
import SwiftUI

/// While the game panel is key, a click on the pet would otherwise only make the pet key and be dropped.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

public final class FloatingPetPanel: NSPanel {
    private var mouseDown: (pointer: CGPoint, origin: CGPoint)?
    private var isDragging = false

    /// Top padding above the visible pet and its current alerts, in window points.
    public var topContentInset: CGFloat = 0 {
        didSet {
            guard let screen = screen ?? NSScreen.main else { return }
            let origin = limitTop(frame.origin, size: frame.size, on: screen)
            if origin != frame.origin { setFrameOrigin(origin) }
        }
    }

    public func positioningArea(on screen: NSScreen) -> CGRect {
        var area = screen.visibleFrame
        if topContentInset > 0 {
            let menuBarOverlap = min(12, max(0, screen.frame.maxY - area.maxY))
            area.size.height += topContentInset + menuBarOverlap
        }
        return area
    }

    public override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        var constrained = super.constrainFrameRect(frameRect, to: screen)
        // AppKit can omit the screen when moving a visible window across displays.
        let center = CGPoint(x: frameRect.midX, y: frameRect.midY)
        let destination = screen ?? NSScreen.screens.first { $0.frame.contains(center) } ?? self.screen
        if let destination {
            constrained.origin.y = max(constrained.minY, limitTop(frameRect.origin, size: frameRect.size, on: destination).y)
        }
        return constrained
    }

    public init<Content: View>(content: Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 112, height: 112),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        contentView = FirstMouseHostingView(rootView: content)
        setFrameOrigin(NSPoint(x: 110, y: 32))
    }

    /// A click makes the pet the key window (without activating the app), so ⌘Q reaches the app after clicking it.
    public override var canBecomeKey: Bool { true }

    public override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            mouseDown = (screenPoint(for: event), frame.origin)
            isDragging = false
            super.sendEvent(event)
        case .leftMouseDragged, .leftMouseUp:
            // Read the event position before forwarding it or moving the window.
            let pointer = screenPoint(for: event)
            super.sendEvent(event)
            if let mouseDown {
                let dx = pointer.x - mouseDown.pointer.x
                let dy = pointer.y - mouseDown.pointer.y
                if isDragging || (event.type == .leftMouseDragged && hypot(dx, dy) >= 5) {
                    isDragging = true
                    let desired = CGPoint(x: mouseDown.origin.x + dx, y: mouseDown.origin.y + dy)
                    let destination = NSScreen.screens.first { $0.frame.contains(pointer) } ?? screen
                    setFrameOrigin(destination.map { limitTop(desired, size: frame.size, on: $0) } ?? desired)
                }
            }
            if event.type == .leftMouseUp {
                mouseDown = nil
                isDragging = false
            }
        default:
            super.sendEvent(event)
        }
    }

    private func screenPoint(for event: NSEvent) -> CGPoint {
        event.cgEvent?.unflippedLocation ?? convertPoint(toScreen: event.locationInWindow)
    }

    private func limitTop(_ origin: CGPoint, size: CGSize, on screen: NSScreen) -> CGPoint {
        CGPoint(x: origin.x, y: min(origin.y, positioningArea(on: screen).maxY - size.height))
    }
}
