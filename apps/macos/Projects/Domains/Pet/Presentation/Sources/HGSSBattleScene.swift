import AppKit
import PetDomain
import SwiftUI

struct HGSSBattleScene: View {
    let frame: BattleAnimationFrame
    let sprite: (String) -> NSImage?
    private let playerPoint = CGPoint(x: 132, y: 182)
    private let opponentPoint = CGPoint(x: 370, y: 100)

    var body: some View {
        ZStack {
            Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.91, green: 0.96, blue: 0.87)))
                context.fill(Path(CGRect(x: 0, y: 144, width: size.width, height: size.height - 144)), with: .color(Color(red: 0.80, green: 0.87, blue: 0.63)))
                platform(context, center: CGPoint(x: 370, y: 146), width: 180, height: 32)
                platform(context, center: CGPoint(x: 124, y: 226), width: 230, height: 38)
            }
            pokemon(frame.opponent).frame(width: 112, height: 112)
                .opacity(frame.opponentOpacity).offset(x: frame.opponentX, y: frame.opponentY).position(opponentPoint)
            pokemon(frame.player).frame(width: 128, height: 128)
                .opacity(frame.playerOpacity).offset(x: frame.playerX, y: frame.playerY).position(playerPoint)
            hud(frame.opponent).frame(width: 230).position(x: 124, y: 48)
            hud(frame.player).frame(width: 230).position(x: 382, y: 196)
            effects
        }
        .frame(width: 512, height: 244)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(frame.player.name), 체력 \(frame.player.hp). 상대 \(frame.opponent.name), 체력 \(frame.opponent.hp). \(frame.message)")
    }

    private func platform(_ context: GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat) {
        for y in stride(from: -height / 2, through: height / 2, by: 2) {
            let radius = floor(width / 2 * sqrt(max(0, 1 - pow(y / (height / 2), 2))) / 2) * 2
            let rect = CGRect(x: center.x - radius, y: center.y + y, width: radius * 2, height: 2)
            context.fill(Path(rect), with: .color(y > height / 2 - 6 ? Color(red: 0.42, green: 0.57, blue: 0.28) : Color(red: 0.66, green: 0.80, blue: 0.39)))
        }
    }

    @ViewBuilder private func pokemon(_ pokemon: GamePokemon) -> some View {
        if let image = sprite(pokemon.name) {
            Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
        } else {
            Text(pokemon.name).font(HGSS.text(.secondary))
        }
    }

    private func hud(_ pokemon: GamePokemon) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(pokemon.name).font(HGSS.text(.secondary)).lineLimit(1)
                Spacer(minLength: 2)
                Text("Lv.\(pokemon.progression.profile.level)").font(HGSS.text(.secondary))
            }
            HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP)
            Text("\(pokemon.hp)/\(pokemon.maxHP)").font(HGSS.text(.secondary)).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(6).foregroundStyle(HGSS.ink)
        .background(HGSSFrame().fill(Color(red: 0.98, green: 0.98, blue: 0.84)))
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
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
        } else if frame.effect == "capture" {
            let travel = min(1, frame.effectProgress / 18)
            let x = playerPoint.x + (opponentPoint.x - playerPoint.x) * travel
            let y = playerPoint.y + (146 - playerPoint.y) * travel - sin(travel * .pi) * 64
            let shaking = frame.effectProgress >= 18 && frame.effectProgress < Double(18 + frame.captureShakeFrames)
            let shake = shaking ? sin((frame.effectProgress - 18) / 12 * .pi * 2) * 10 : 0
            let ball = InventoryItem(rawValue: frame.move) ?? .pokeBall
            HGSSResourceSprite(name: ball.hgssSpriteName, size: 60)
                .rotationEffect(.degrees(shake)).position(x: floor(x / 2) * 2, y: floor(y / 2) * 2)
                .allowsHitTesting(false)
        }
    }
}
