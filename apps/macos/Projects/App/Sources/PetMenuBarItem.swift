import AppKit
import PetDomain
import PetPresentation

/// The menu bar icon: the pet's controls for anyone who has not found the right-click menu
/// (spec 2026-12-17-pet-menu-discoverability). Items go to the pet view, which records them.
@MainActor
final class PetMenuBarItem: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let hasPokemon: () -> Bool

    init(hasPokemon: @escaping () -> Bool) {
        self.hasPokemon = hasPokemon
        super.init()
        let image = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "PokeAIlday")
        image?.isTemplate = true
        statusItem.button?.image = image
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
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
        menu.addItem(item(.quit, enabled: true))
    }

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
