import AppUpdates
import AppKit
import DesktopPetWindow
import PetDomain
import PetPresentation
import SwiftUI
import CoreText

@main
struct PokeAIldayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var petPanel: FloatingPetPanel?
    private let petDragHandler = PetDragHandler()
    private let spriteLoader = PokemonSpriteLoader()
    private let tokenUsageStore = TokenUsageStore()
    private let updates = AppUpdateCoordinator(fetch: AppUpdateCoordinator.networkFetch(
        baseURL: URL(string: Bundle.main.object(forInfoDictionaryKey: "PokeAIldayAPIBaseURL") as? String ?? "https://api.pokeailday.example")!))

    func applicationDidFinishLaunching(_ notification: Notification) {
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        NSApp.setActivationPolicy(.accessory)

        tokenUsageStore.setAppUpdateBlocked(updates.state.blocksGameplay)
        tokenUsageStore.start()
        updates.prepareForInstallation = { [weak tokenUsageStore] in
            guard let tokenUsageStore else { throw AppUpdateFailure.localSaveFailed }
            try await tokenUsageStore.prepareForAppUpdate()
        }
        updates.installationFailed = { [weak tokenUsageStore] in tokenUsageStore?.resumeAfterFailedAppUpdate() }
        Task { await updates.check() }

        let panel = FloatingPetPanel(
            content: UpdateAwarePetView(store: tokenUsageStore, updates: updates, move: petDragHandler.move,
                sprite: spriteLoader.image, metrics: spriteLoader.metrics, menuIcon: spriteLoader.menuIcon)
        )
        petDragHandler.panel = panel
        panel.orderFrontRegardless()
        petPanel = panel
    }
}

@MainActor
private final class PetDragHandler {
    weak var panel: NSPanel?

    func move(by delta: CGSize) {
        guard let panel else { return }
        panel.setFrameOrigin(
            NSPoint(
                x: panel.frame.origin.x + delta.width,
                y: panel.frame.origin.y + delta.height
            )
        )
    }
}

@MainActor
private struct UpdateAwarePetView: View {
    @ObservedObject var store: TokenUsageStore
    @ObservedObject var updates: AppUpdateCoordinator
    let move: (CGSize) -> Void
    let sprite: (String) -> NSImage?
    let metrics: (String) -> SpriteDisplayMetrics?
    let menuIcon: (String) -> NSImage?
    var body: some View {
        PetView(tokenUsageStore: store, movePet: move, sprite: sprite, spriteMetrics: metrics, menuIcon: menuIcon,
                updateState: updates.state, onCheckUpdates: { force in Task { await updates.check(force: force) } },
                onInstallUpdate: updates.install, onDismissUpdate: updates.dismiss, onCancelUpdate: updates.cancel)
            .onReceive(updates.$state) { store.setAppUpdateBlocked($0.blocksGameplay) }
    }
}
