import AppKit
import PetDomain
import PetPresentation

/// The menu bar icon: the pet's controls for anyone who has not found the right-click menu
/// (spec 2026-12-17-pet-menu-discoverability). Items go to the pet view, which records them.
@MainActor
final class PetMenuBarItem: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    var openCloud: (() -> Void)?
    private let hasPokemon: () -> Bool

    init(hasPokemon: @escaping () -> Bool) {
        self.hasPokemon = hasPokemon
        super.init()
        statusItem.button?.image = Self.pokeBallImage()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
    }

    private static func pokeBallImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            func circle(_ inset: CGFloat) -> NSBezierPath {
                NSBezierPath(ovalIn: bounds.insetBy(dx: inset, dy: inset))
            }

            // Leave a transparent gap around the button and above the band.
            let button = circle(6.75)
            button.lineWidth = 1.5
            button.stroke()

            let shell = circle(1)
            shell.append(circle(5))
            shell.windingRule = .evenOdd
            shell.addClip()
            NSRect(x: 1, y: 10, width: 16, height: 7).fill()
            NSRect(x: 1, y: 8, width: 16, height: 1).fill()
            let rim = circle(1.75)
            rim.lineWidth = 1.5
            rim.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "PokeAIlday"
        return image
    }

    /// Rebuilt on every open so titles follow the language and checks follow the right-click menu and settings.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let petEnabled = hasPokemon()
        let scale = PetDisplayPreferences.petScale()
        menu.addItem(item(.open, enabled: true))
        menu.addItem(.separator())
        for toggle in PetMenuItem.toggles {
            let entry = item(toggle, enabled: petEnabled)
            entry.state = toggle.isOn() == true ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(item(.larger, enabled: petEnabled && scale < PetDisplayPreferences.petScaleRange.upperBound))
        menu.addItem(item(.smaller, enabled: petEnabled && scale > PetDisplayPreferences.petScaleRange.lowerBound))
        menu.addItem(.separator())
        if PetMenuItem.github.isShown(hasPokemon: petEnabled) {
            menu.addItem(item(.github, enabled: true))
            menu.addItem(.separator())
        }
        if openCloud != nil {
            let account = NSMenuItem(title: L10n.t("계정 및 클라우드 저장"), action: #selector(showCloud), keyEquivalent: "")
            account.target = self
            menu.addItem(account)
            menu.addItem(.separator())
        }
        menu.addItem(item(.quit, enabled: true))
    }

    @objc private func showCloud() { openCloud?() }

    private func item(_ petItem: PetMenuItem, enabled: Bool) -> NSMenuItem {
        let entry = NSMenuItem(title: petItem.title, action: #selector(choose(_:)), keyEquivalent: "")
        entry.target = self
        entry.representedObject = petItem.rawValue
        entry.isEnabled = enabled
        return entry
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let item = (sender.representedObject as? String).flatMap(PetMenuItem.init(rawValue:)) else { return }
        PetMenuCommand.post(item)
    }
}
