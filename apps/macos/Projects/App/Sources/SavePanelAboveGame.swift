import AppKit

extension NSSavePanel {
    /// Above the game panel (dock + 2). At the default level the panel hid behind it, and behind other apps while
    /// ours was inactive, and its modal loop blocked every click: the app looked frozen (2026-12-22 user report).
    func raisedAboveGamePanel() -> Self {
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 3)
        return self
    }

    /// Shows the panel above the game panel without a modal loop and hands back the chosen file.
    func beginAboveGamePanel(_ chosen: @escaping @MainActor (URL) -> Void) {
        _ = raisedAboveGamePanel()
        NSApp.activate()
        begin { [weak self] response in
            guard response == .OK, let url = self?.url else { return }
            MainActor.assumeIsolated { chosen(url) }
        }
    }
}
