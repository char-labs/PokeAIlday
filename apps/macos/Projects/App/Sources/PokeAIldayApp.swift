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

    func applicationDidFinishLaunching(_ notification: Notification) {
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        NSApp.setActivationPolicy(.accessory)

        tokenUsageStore.start()

        let panel = FloatingPetPanel(
            content: PetView(
                tokenUsageStore: tokenUsageStore,
                movePet: petDragHandler.move,
                sprite: spriteLoader.image,
                spriteMetrics: spriteLoader.metrics,
                menuIcon: spriteLoader.menuIcon
            )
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
