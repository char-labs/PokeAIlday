import AppKit
import Foundation
import PetDomain

/// The pet's own controls, the same from the right-click menu, settings and the menu bar
/// (spec 2026-12-17-pet-menu-discoverability).
public enum PetMenuItem: String, CaseIterable, Sendable {
    case open, pin, mini, name, experience, larger, smaller, adventureCard, github, quit

    /// The on/off items in menu order, with the setting each one keeps on this Mac.
    public static let toggles: [PetMenuItem] = [.pin, .mini, .name, .experience]

    public var title: String {
        switch self {
        case .open: L10n.t("게임 열기")
        case .pin: L10n.t("펫 고정")
        case .mini: L10n.t("미니 펫")
        case .name: L10n.t("이름 표시")
        case .experience: L10n.t("경험치 표시")
        case .larger: L10n.t("크게")
        case .smaller: L10n.t("작게")
        case .adventureCard: L10n.t("모험 카드 저장…")
        case .github: L10n.t("GitHub 프로필에 펫 올리기")
        case .quit: L10n.t("종료")
        }
    }

    /// The GitHub page shows the party's first Pokémon, so the item is left out without one (spec 2026-12-21 §2).
    public func isShown(hasPokemon: Bool) -> Bool { hasPokemon || (self != .github && self != .adventureCard) }

    /// Whether a toggle is on; nil for an action. Pinning is the walking setting turned the other way.
    public func isOn(in defaults: UserDefaults = .standard) -> Bool? {
        switch self {
        case .pin: !defaults.bool(forKey: PetDisplayPreferences.walkingKey)
        case .mini: defaults.bool(forKey: PetDisplayPreferences.miniPetKey)
        case .name: defaults.object(forKey: PetDisplayPreferences.showsNameKey) as? Bool ?? true
        case .experience: defaults.object(forKey: PetDisplayPreferences.showsExperienceKey) as? Bool ?? true
        default: nil
        }
    }

    /// Flips a toggle's stored value; actions are left to the pet view.
    func toggle(in defaults: UserDefaults = .standard) {
        guard let on = isOn(in: defaults) else { return }
        switch self {
        case .pin: defaults.set(on, forKey: PetDisplayPreferences.walkingKey)
        case .mini: defaults.set(!on, forKey: PetDisplayPreferences.miniPetKey)
        case .name: defaults.set(!on, forKey: PetDisplayPreferences.showsNameKey)
        case .experience: defaults.set(!on, forKey: PetDisplayPreferences.showsExperienceKey)
        default: break
        }
    }
}

/// Where a pet menu item was pressed: `pet_menu_used`'s `from`.
public enum PetMenuSource: String, Sendable {
    case pet, page, menuBar
}

/// The menu bar sends its items to the pet view, which owns the panel and the pet's picture.
public enum PetMenuCommand {
    public static let notification = Notification.Name("PokeAIlday.petMenuCommand")

    /// Opens the game panel like a click on the pet, without counting as a pet menu item (the update notice uses it).
    public static let openPanelNotification = Notification.Name("PokeAIlday.openGamePanel")

    public static func post(_ item: PetMenuItem) {
        NotificationCenter.default.post(name: notification, object: nil, userInfo: ["item": item.rawValue])
    }

    static func item(in note: Notification) -> PetMenuItem? {
        (note.userInfo?["item"] as? String).flatMap(PetMenuItem.init(rawValue:))
    }
}

extension PetView {
    /// Every path runs this, so the result and `pet_menu_used` are the same wherever the item was pressed.
    func performPetMenu(_ item: PetMenuItem, from source: PetMenuSource) {
        let hasPokemon = store.game.active != nil
        switch item {
        case .open:
            if !showsStatus { toggleStatusByUser() }
        case .pin, .mini, .name, .experience:
            guard hasPokemon else { return }
            item.toggle()
        case .larger, .smaller:
            guard hasPokemon else { return }
            PetDisplayPreferences.stepPetScale(by: item == .larger ? 1 : -1)
        case .adventureCard:
            guard hasPokemon else { return }
            store.saveAdventureCard()
            return
        case .github:
            guard hasPokemon else { return }
            if !showsStatus { toggleStatusByUser() }
            navigate(to: .pet)
            showsGitHubPet = true
        case .quit:
            store.recordPetMenu(item: item.rawValue, from: source.rawValue)
            NSApp.terminate(nil)
            return
        }
        store.recordPetMenu(item: item.rawValue, from: source.rawValue)
    }

    /// The 펫 page's size slider sets the size itself while dragging; a drag that ends on another size is recorded
    /// once, as 크게 or 작게 by its direction, like the other paths.
    func recordPetResize(from previous: Double) {
        let current = PetDisplayPreferences.petScale()
        guard store.game.active != nil, current != previous else { return }
        store.recordPetMenu(item: (current > previous ? PetMenuItem.larger : .smaller).rawValue, from: PetMenuSource.page.rawValue)
    }
}
