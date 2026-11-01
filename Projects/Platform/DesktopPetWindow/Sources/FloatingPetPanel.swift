import AppKit
import SwiftUI

public final class FloatingPetPanel: NSPanel {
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
        contentView = NSHostingView(rootView: content)
        setFrameOrigin(NSPoint(x: 110, y: 32))
    }
}
