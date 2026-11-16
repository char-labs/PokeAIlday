import AppKit
import SwiftUI

/// While the game panel is key, a click on the pet would otherwise only make the pet key and be dropped.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

public final class FloatingPetPanel: NSPanel {
    private var mouseDown: (pointer: CGPoint, origin: CGPoint)?
    private var isDragging = false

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
                    setFrameOrigin(CGPoint(x: mouseDown.origin.x + dx, y: mouseDown.origin.y + dy))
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
}
