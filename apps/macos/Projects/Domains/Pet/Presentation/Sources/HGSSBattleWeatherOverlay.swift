import PetDomain
import SwiftUI

/// Authored DS-grid field effects, clipped below the HUD. No timers or damage rules live here.
struct HGSSBattleWeatherOverlay: View {
    let weather: BattleWeatherState?
    let tick: Int
    let reducedMotion: Bool

    var body: some View {
        Canvas { context, size in
            guard let weather, weather.isVisible else { return }
            let tint: Color
            let particle: Color
            switch weather.kind {
            case "sun": tint = .yellow.opacity(0.10); particle = .white.opacity(0.14)
            case "rain": tint = .blue.opacity(0.12); particle = Color(red: 0.48, green: 0.68, blue: 0.92)
            case "sandstorm": tint = Color(red: 0.65, green: 0.43, blue: 0.15).opacity(0.16); particle = Color(red: 0.65, green: 0.47, blue: 0.22)
            default: tint = .cyan.opacity(0.08); particle = .white
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(tint))
            for rect in Self.particles(kind: weather.kind, tick: tick, reducedMotion: reducedMotion) {
                context.fill(Path(rect), with: .color(particle))
            }
        }
        .frame(width: 512, height: 288)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static func particles(kind: String, tick: Int, reducedMotion: Bool) -> [CGRect] {
        guard !reducedMotion, ["sun", "rain", "sandstorm", "hail"].contains(kind) else { return [] }
        // Quantize every coordinate to one DS pixel (two internal points).
        let time = max(0, tick) / 2
        let count = kind == "sun" ? 5 : 32
        return (0..<count).flatMap { index -> [CGRect] in
            if kind == "sun" {
                let x = (index * 106 + time * 2) % 600 - 64
                return [CGRect(x: x / 2 * 2, y: 0, width: 32, height: 288)]
            }
            let speed = kind == "sandstorm" ? 8 : 2
            let x = (index * 82 + time * speed) % 512
            let y = (index * 46 + time * (kind == "rain" ? 10 : 4)) % 288
            if kind == "rain" {
                return [CGRect(x: x, y: y, width: 2, height: 6), CGRect(x: x + 2, y: y + 6, width: 2, height: 6)]
            }
            if kind == "hail" {
                return [CGRect(x: x, y: y, width: 4, height: 4), CGRect(x: x + 2, y: y - 2, width: 2, height: 2)]
            }
            return [CGRect(x: x, y: y, width: 6, height: 2)]
        }
    }
}
