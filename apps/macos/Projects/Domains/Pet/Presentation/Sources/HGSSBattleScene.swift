import AppKit
import PetDomain
import SwiftUI

struct HGSSBattleScene: View {
    let frame: BattleAnimationFrame
    let sprite: (String) -> NSImage?
    var message: String? = nil
    var mode: HGSSBattleMode = .wild
    var partyCount: Int? = nil
    var bundle: Bundle = .main
    var leaderFrame: GymLeaderFrame? = nil
    @Environment(\.hgssAssetBundle) private var environmentBundle
    private let playerPoint = HGSSBattleLayout.playerTarget
    private let opponentPoint = HGSSBattleLayout.opponentTarget

    var body: some View {
        VStack(spacing: 0) {
            stage
            HGSSBattleMessageBox(text: displayedMessage)
        }
        .frame(width: 512, height: 384)
        .clipped()
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(sceneLabel)
    }

    private var sceneLabel: String {
        let title = mode == .link ? "연결 대전 표시" : mode == .trainer ? "트레이너 배틀" : "야생 포켓몬 배틀"
        let party = partyCount.map { "\(title), 아군 파티 \(max(0, min(6, $0)))마리" } ?? title
        return frame.weather?.isVisible == true ? "\(party), \(frame.weather?.displayName ?? "날씨")" : party
    }

    private var displayedMessage: String {
        if let message { return message }
        if !frame.message.isEmpty { return frame.message }
        return "\(LearningText.subject(PokemonDisplayName.name(for: frame.player.name))) 무엇을 할까?"
    }

    private var stage: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 232 / 255, green: 240 / 255, blue: 208 / 255)))
                for y in stride(from: 0, to: 128, by: 16) {
                    context.fill(Path(CGRect(x: 0, y: y, width: 512, height: 6)), with: .color(Color(red: 240 / 255, green: 248 / 255, blue: 224 / 255)))
                }
                context.fill(Path(CGRect(x: 0, y: 128, width: 512, height: 160)), with: .color(Color(red: 224 / 255, green: 232 / 255, blue: 184 / 255)))
                context.fill(Path(CGRect(x: 0, y: 128, width: 512, height: 4)), with: .color(Color(red: 208 / 255, green: 224 / 255, blue: 160 / 255)))
                platform(context, center: CGPoint(x: 384, y: 184), width: 196, height: 32)
                platform(context, center: CGPoint(x: 112, y: 280), width: 256, height: 48)
            }
            Ellipse().fill(Color.black.opacity(0.18))
                .frame(width: 92, height: 16)
                .position(x: opponentPoint.x + frame.opponentX, y: HGSSBattleLayout.opponentBaseline - 2)
                .opacity(frame.opponentOpacity)
                .accessibilityHidden(true)
            Ellipse().fill(Color.black.opacity(0.22))
                .frame(width: 132, height: 22)
                .position(x: playerPoint.x + frame.playerX, y: HGSSBattleLayout.playerBaseline - 4)
                .opacity(frame.playerOpacity)
                .accessibilityHidden(true)
            pokemon(frame.opponent, back: false, x: opponentPoint.x + frame.opponentX,
                    baseline: HGSSBattleLayout.opponentBaseline + frame.opponentY)
                .opacity(leaderFrame?.pokemonVisible == false ? 0 : frame.opponentOpacity)
            pokemon(frame.player, back: true, x: playerPoint.x + frame.playerX,
                    baseline: HGSSBattleLayout.playerBaseline + frame.playerY)
                .opacity(leaderFrame?.pokemonVisible == false ? 0 : frame.playerOpacity)
            HGSSBattleWeatherOverlay(weather: frame.weather, tick: frame.spriteTick, reducedMotion: !frame.weatherMotion)
            HGSSBattleHUD(pokemon: frame.opponent, isPlayer: false)
                .offset(x: HGSSBattleLayout.opponentHUD.minX + frame.opponentHUDX, y: HGSSBattleLayout.opponentHUD.minY)
                .opacity(leaderFrame?.pokemonVisible == false ? 0 : 1)
            HGSSBattleHUD(pokemon: frame.player, isPlayer: true)
                .offset(x: HGSSBattleLayout.playerHUD.minX + frame.playerHUDX, y: HGSSBattleLayout.playerHUD.minY)
                .opacity(leaderFrame?.pokemonVisible == false ? 0 : 1)
            effects
            if let leaderFrame {
                HGSSGymLeaderOverlay(frame: leaderFrame,
                    bundle: bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle)
            }
        }
        .frame(width: 512, height: 288)
        .clipped()
    }

    private func platform(_ context: GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat) {
        for y in stride(from: -height / 2, through: height / 2, by: 2) {
            let radius = floor(width / 2 * sqrt(max(0, 1 - pow(y / (height / 2), 2))) / 2) * 2
            let rect = CGRect(x: center.x - radius, y: center.y + y, width: radius * 2, height: 2)
            context.fill(Path(rect), with: .color(y > height / 2 - 6 ? Color(red: 0.42, green: 0.57, blue: 0.28) : Color(red: 0.66, green: 0.80, blue: 0.39)))
        }
    }

    @ViewBuilder private func pokemon(_ pokemon: GamePokemon, back: Bool, x: CGFloat, baseline: CGFloat) -> some View {
        let assetBundle = bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle
        if let image = HGSSBattleSpriteStore.image(name: pokemon.name, back: back, tick: frame.spriteTick, bundle: assetBundle) ?? (back ? nil : sprite(pokemon.name)) {
            // Native pixels ×2 only: APNG canvases can overscan the clipped stage.
            let width = max(2, floor(image.size.width) * 2)
            let height = max(2, floor(image.size.height) * 2)
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: width, height: height)
                .position(x: HGSSBattleLayout.pixel(x), y: HGSSBattleLayout.pixel(baseline - HGSSBattleSpriteStore.footRow(image) * 2 + height / 2))
        } else {
            VStack(spacing: 0) {
                Canvas { context, _ in
                    let rows = ["..xxxx..", ".xxxxxx.", "xxxxxxxx", "xxxxxxxx", "xxxxxxxx", ".xxxxxx.", ".xxxxxx.", "..x..x.."]
                    for (y, row) in rows.enumerated() {
                        for (column, cell) in row.enumerated() where cell == "x" {
                            context.fill(Path(CGRect(x: column * 12, y: y * 12, width: 12, height: 12)), with: .color(HGSS.ink.opacity(0.65)))
                        }
                    }
                }
                .frame(width: 96, height: 96)
                Text(PokemonDisplayName.name(for: pokemon.name)).font(HGSS.font(14)).lineLimit(1).frame(width: 144, height: 20)
            }
            .frame(width: 144, height: 116)
            .position(x: HGSSBattleLayout.pixel(x), y: HGSSBattleLayout.pixel(baseline - 58))
            .accessibilityLabel("\(PokemonDisplayName.name(for: pokemon.name)), \(back ? "뒷모습" : "정면") 이미지 없음")
        }
    }

    @ViewBuilder private var effects: some View {
        let target = frame.target == "player" ? playerPoint : opponentPoint
        if ["flame", "water", "electric", "leaf", "ice", "psychic"].contains(frame.effect) {
            Canvas { context, _ in
                let source = frame.target == "player" ? opponentPoint : playerPoint
                let colors: [String: Color] = ["flame": .orange, "water": .blue, "electric": .yellow, "leaf": .green, "ice": .cyan, "psychic": .purple]
                let color = colors[frame.effect] ?? .white
                if frame.effect == "electric" {
                    for index in 0..<48 {
                        let t = Double(index) / 48
                        if t > min(1, frame.effectProgress * 2) { break }
                        let x = floor((source.x + (target.x - source.x) * t) / 2) * 2
                        let zig = CGFloat((index / 4 + Int(frame.effectProgress * 12)) % 2 == 0 ? -8 : 8)
                        let y = floor((source.y + (target.y - source.y) * t + zig) / 2) * 2
                        context.fill(Path(CGRect(x: x, y: y, width: 6, height: 6)), with: .color(color))
                        context.fill(Path(CGRect(x: x + 2, y: y + 2, width: 2, height: 2)), with: .color(.white))
                    }
                } else {
                    for index in 0..<7 {
                        let t = min(1, max(0, frame.effectProgress * 1.5 - Double(index) * 0.08))
                        guard t > 0 else { continue }
                        let x = floor((source.x + (target.x - source.x) * t) / 2) * 2
                        let y = floor((source.y + (target.y - source.y) * t - sin(t * .pi) * CGFloat(index % 2 * 12)) / 2) * 2
                        let width: CGFloat = frame.effect == "leaf" ? 18 : 10
                        context.fill(Path(CGRect(x: x - width / 2, y: y - 4, width: width, height: 8)), with: .color(color))
                        context.fill(Path(CGRect(x: x - 2, y: y - 8, width: 4, height: 16)), with: .color(color))
                        context.fill(Path(CGRect(x: x, y: y - 2, width: 4, height: 4)), with: .color(.white))
                    }
                }
            }.allowsHitTesting(false)
        } else if frame.effect == "wing" {
            Canvas { context, _ in
                let sweep = CGFloat(Int(frame.effectProgress * 24) / 2 * 2)
                for side in [-1, 1] {
                    for feather in 0..<5 {
                        let x = target.x + CGFloat(side) * (40 - sweep + CGFloat(feather * 4))
                        let y = target.y - 24 + CGFloat(feather * 10)
                        context.fill(Path(CGRect(x: x, y: y, width: 6, height: 24 - CGFloat(feather * 2))), with: .color(HGSS.ink))
                        context.fill(Path(CGRect(x: x + 2, y: y, width: 4, height: 20 - CGFloat(feather * 2))), with: .color(.white))
                    }
                }
            }.allowsHitTesting(false)
        } else if frame.effect == "impact" {
            Canvas { context, _ in
                let radius = frame.effectProgress < 0.5 ? 7 : 5
                for y in -radius...radius {
                    for x in -radius...radius where abs(x) + abs(y) < radius || x == 0 || y == 0 || abs(x) == abs(y) {
                        let color: Color = abs(x) + abs(y) < radius - 2 ? .white : .yellow
                        context.fill(Path(CGRect(x: target.x + CGFloat(x * 4), y: target.y + CGFloat(y * 4), width: 4, height: 4)), with: .color(color))
                    }
                }
            }
            .allowsHitTesting(false)
        } else if frame.effect == "stat", frame.statDelta != 0 {
            Canvas { context, _ in
                let offset = CGFloat(Int(frame.effectProgress * 32) / 2 * 2) * (frame.statDelta > 0 ? -1 : 1)
                for column in 0..<5 {
                    let x = target.x - 32 + CGFloat(column * 16)
                    for step in 0..<3 {
                        let y = target.y + offset + CGFloat(step * 12 - 12)
                        context.fill(Path(CGRect(x: x, y: y, width: 4, height: 8)), with: .color(frame.statDelta > 0 ? .red : .blue))
                    }
                }
            }.allowsHitTesting(false)
        } else if frame.effect == "recovery" {
            Canvas { context, _ in
                for index in 0..<8 {
                    let x = target.x + CGFloat((index * 17) % 64 - 32)
                    let y = target.y + 40 - CGFloat(Int(frame.effectProgress * 64) / 2 * 2) + CGFloat(index % 3 * 8)
                    context.fill(Path(CGRect(x: x, y: y, width: 4, height: 12)), with: .color(.green))
                    context.fill(Path(CGRect(x: x - 4, y: y + 4, width: 12, height: 4)), with: .color(.green))
                }
            }.allowsHitTesting(false)
        } else if frame.effect == "capture", mode == .wild {
            let travel = min(1, frame.effectProgress / 18)
            let x = playerPoint.x + (opponentPoint.x - playerPoint.x) * travel
            let y = playerPoint.y + (184 - playerPoint.y) * travel - sin(travel * .pi) * 64
            let shaking = frame.effectProgress >= 18 && frame.effectProgress < Double(18 + frame.captureShakeFrames)
            let shake = shaking ? floor(sin((frame.effectProgress - 18) / 12 * .pi * 2) * 4) * 2 : 0
            let ball = InventoryItem(rawValue: frame.move) ?? .pokeBall
            HGSSResourceSprite(name: ball.hgssSpriteName, size: 60)
                .position(x: floor(x / 2) * 2 + shake, y: floor(y / 2) * 2)
                .allowsHitTesting(false)
        }
    }
}
