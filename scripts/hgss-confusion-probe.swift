import AppKit
import SwiftUI
import PetDomain
@testable import PetPresentation

// Isolated renderer/window: no app save, accounts, token monitoring or notifications.
precondition(CommandLine.arguments.count >= 3, "Usage: probe TEST_BUNDLE OUTPUT_DIRECTORY [--window]")
let bundle = Bundle(path: CommandLine.arguments[1])!
let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

@MainActor
func fixtures() -> [LocalConfusionTimeline] {
    var player = GamePokemon(species: "Charizard", level: 42)
    var opponent = GamePokemon(species: "Venusaur", level: 50)
    player.hp = player.maxHP; opponent.hp = opponent.maxHP
    return [true, false].map { side in
        LocalConfusionTimeline(step: .init(player: player, opponent: opponent,
            message: "\(side ? "리자몽" : "이상해꽃")은 혼란에 빠져 있다!",
            confusion: .init(isPlayer: side, phase: .active)), reducedMotion: false, bundle: bundle)!
    }
}

@MainActor
struct ConfusionPreview: View {
    let timelines: [LocalConfusionTimeline]
    @State private var tick = 27.0
    var body: some View {
        VStack {
            HStack(spacing: 8) {
                ForEach(timelines.indices, id: \.self) { index in
                    let frame = timelines[index].frame(at: Int(tick))
                    HGSSBattleScene(frame: frame, sprite: { _ in nil }, message: frame.message, bundle: bundle)
                        .environment(\.hgssAssetBundle, bundle)
                }
            }
            Slider(value: $tick, in: 0...Double(timelines[0].duration), step: 1)
                .accessibilityLabel("Original animation tick")
        }.padding(8).background(Color.black)
    }
}

MainActor.assumeIsolated {
    let timelines = fixtures()
    var manifest: [[String: Any]] = []
    for (index, timeline) in timelines.enumerated() {
        let side = index == 0 ? "player" : "opponent"
        for tick in [0, 5, 12, 20, 30, 40, timeline.duration] {
            let frame = timeline.frame(at: tick)
            let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil },
                message: frame.message, bundle: bundle).environment(\.hgssAssetBundle, bundle))
            renderer.scale = 1
            let image = NSBitmapImageRep(cgImage: renderer.cgImage!)
            try! image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("\(side)-\(tick).png"))
        }
        manifest.append(["side": side, "duration": timeline.duration,
            "emitter": 5, "SPA": 27, "diagnostics": timeline.playback!.diagnostics])
        var hurtPlayer = timeline.step.player, hurtOpponent = timeline.step.opponent
        let beforePlayer = hurtPlayer.hp, beforeOpponent = hurtOpponent.hp
        if index == 0 { hurtPlayer.hp -= 20 } else { hurtOpponent.hp -= 20 }
        let hurt = LocalConfusionTimeline(step: .init(player: hurtPlayer, opponent: hurtOpponent,
            message: "영문도 모른 채\n자신을 공격했다!", initialPlayerHP: beforePlayer, initialOpponentHP: beforeOpponent,
            confusion: .init(isPlayer: index == 0, phase: .selfHit)), reducedMotion: false, bundle: bundle)!
        for tick in [0, 15, 18, 30, 32, hurt.duration] {
            let frame = hurt.frame(at: tick)
            let renderer = ImageRenderer(content: HGSSBattleScene(frame: frame, sprite: { _ in nil },
                message: frame.message, bundle: bundle).environment(\.hgssAssetBundle, bundle))
            renderer.scale = 1
            let image = NSBitmapImageRep(cgImage: renderer.cgImage!)
            try! image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("selfhit-\(side)-\(tick).png"))
        }
    }
    try! JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        .write(to: output.appendingPathComponent("manifest.json"))
    if CommandLine.arguments.contains("--window") {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1048, height: 430),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "HGSS Confusion QA — isolated preview"
        window.contentView = NSHostingView(rootView: ConfusionPreview(timelines: timelines))
        window.center(); window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        app.run()
    }
}
