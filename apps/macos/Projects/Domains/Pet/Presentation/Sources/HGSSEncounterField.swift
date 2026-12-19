import AppKit
import PetDomain
import SwiftUI

/// The party below the waiting scene: the cursor (`members.count` is Back) and what choosing does.
struct HGSSEncounterParty {
    let members: [GamePokemon]
    let maximum: Int
    let activeID: UUID?
    let cursor: Int
    let icon: (String) -> NSImage?
    let onSelect: (UUID) -> Void
    let onBack: () -> Void
}

/// A wild Pokémon has come out of the grass, still unknown: battle it now, or later.
struct HGSSEncounterQuestion {
    let wild: GamePokemon
    /// 0 배틀하기, 1 나중에.
    let cursor: Int
    let canBattle: Bool
    /// A gauge trainer's class name; nil for a wild Pokémon.
    var trainerName: String? = nil
    let onBattle: () -> Void
    let onLater: () -> Void
}

/// Waiting for a wild encounter on one menu-sized screen (spec 2026-12-02-wild-waiting-field-and-party, app design, no
/// HGSS screen): a meadow where the lead stands and a rustling bush comes nearer as AI work comes in, and the party
/// below. When the wild Pokémon comes out it stays hidden in the shaking bush under a "!", and the party gives way to
/// the question; the battle entrance is where it is first seen.
struct HGSSEncounterField: View {
    let lead: GamePokemon?
    let encounterProgress: Double
    var isWorking = false
    var question: HGSSEncounterQuestion? = nil
    let party: HGSSEncounterParty
    /// Tests freeze the scene's clock (seconds).
    var frozenTime: Double? = nil
    /// Tests fix the hour of day (`WildWaitSky`); live screens read the clock.
    var hour: Double? = nil
    /// The next encounter is a trainer: the caption says so.
    var isTrainerNext = false
    /// 배틀하기's HGSS wild- or trainer-battle transition over the whole screen.
    var transition: HGSSWildEncounterTransition.Frame? = nil

    static let size = CGSize(width: 512, height: 384)
    /// Half the screen: the party tray below takes two rows of party cards (`HGSS.Metrics.partySlot`).
    static let sceneHeight: CGFloat = 192

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                WildWaitScene(lead: lead, progress: question == nil ? encounterProgress : 1, isWorking: isWorking,
                              wild: question?.wild, isTrainerNext: isTrainerNext, frozenTime: frozenTime, hour: hour)
                if question == nil {
                    Button(action: party.onBack) {
                        Text(L10n.t("돌아가기")).font(HGSS.font(12, bold: true)).foregroundStyle(WildWaitPalette.ink)
                            .padding(.horizontal, 12).frame(height: 28)
                            .background(WildWaitPlateBackground(selected: party.cursor == party.members.count))
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                }
            }
            .frame(width: Self.size.width, height: Self.sceneHeight)
            .clipped()
            if let question { WildWaitQuestionBox(question: question, lead: lead, icon: lead.flatMap { party.icon($0.appearanceName) }) } else { WildWaitPartyTray(party: party) }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(WildWaitPalette.tray)
        .modifier(HGSSEncounterTransitionEffect(frame: transition))
        .environment(\.colorScheme, .light)
    }
}

/// One-screen palette (app colours, no HGSS source).
enum WildWaitPalette {
    static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    // Sky, sun, cloud and mountain colours change with the hour: `WildWaitSky`.
    static let moon = rgb(0xF4EFC8), star = rgb(0xFFFFFF)
    static let hill = rgb(0x6FB57C), hillShade = rgb(0x5FA56E)
    static let canopy = rgb(0x2E6E42), canopyLight = rgb(0x4C9358), canopyShade = rgb(0x24593A), trunk = rgb(0x6B4A2E)
    static let meadow = rgb(0x5BAA5C), meadowStripe = rgb(0x64B363), patch = rgb(0x4A9A50)
    static let flowers = [0xF25C5C, 0xFFE15A, 0xFFFFFF, 0xE58BE0].map(rgb), flowerHeart = rgb(0xFFC93F)
    static let blade = rgb(0x2F7A3E), bladeMid = rgb(0x3F9150), bladeTip = rgb(0x8BD06A)
    static let bush = rgb(0x1E5A33), bushLight = rgb(0x3C8F4E), leaf = rgb(0xB7E36B), shadow = rgb(0x1A3D25)
    static let tray = rgb(0x22303F), plate = rgb(0x31465A), plateEdge = rgb(0x0F1821), plateLight = rgb(0x4C6680)
    static let ink = rgb(0xF2F6FA), dim = rgb(0x8EA3B6), cursor = rgb(0xFFD23F), live = rgb(0x5BE37D), rest = rgb(0x7D8C99)
    static let alert = rgb(0xE8483B), male = rgb(0x7DB4FF), female = rgb(0xFF8A80)
    static let hpGood = rgb(0x58D86A), hpMid = rgb(0xF2C744), hpLow = rgb(0xEF5B4C), hpEmpty = rgb(0x16212B)
}

/// The meadow on a 2 pt pixel grid (256 × 96 grid pixels shown), the same scale as the ×2 sprites.
struct WildWaitScene: View {
    let lead: GamePokemon?
    let progress: Double
    let isWorking: Bool
    var wild: GamePokemon? = nil
    var isTrainerNext = false
    var frozenTime: Double? = nil
    /// Fixed hour of day for renders; frozen renders without one draw noon.
    var hour: Double? = nil
    @Environment(\.hgssAssetBundle) private var bundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When each progress gain arrived, for the leaves it sends flying.
    @State private var gains: [Double] = []

    static let unit: CGFloat = 2
    /// Grid rows above the frame (none: the sky starts at the top edge).
    static let rise: CGFloat = 0
    /// Where the sky meets the meadow; the party tray covers everything below row 96.
    static let horizon: CGFloat = 66
    /// The lead's feet, just above the tray, and where the wild Pokémon comes out (grid pixels).
    static let leadFeet = CGPoint(x: 80, y: 94)
    static let wildX: CGFloat = 186

    /// The bush's centre column: from the right edge to where the wild Pokémon comes out.
    static func bushX(progress: Double) -> CGFloat {
        let p = CGFloat(min(1, max(0, progress)))
        return 252 - (252 - wildX) * p
    }

    var body: some View {
        // Reduce Motion still ticks once a minute so the sky follows the clock.
        TimelineView(.animation(minimumInterval: reduceMotion ? 60 : 1.0 / 15, paused: frozenTime != nil)) { context in
            let t = frozenTime ?? (reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate)
            let sky = WildWaitSky.at(hour: hour ?? (frozenTime != nil ? 12 : WildWaitSky.hour(of: context.date)))
            ZStack(alignment: .topLeading) {
                Canvas { gc, _ in drawBack(gc, t: t, sky: sky) }
                sprite(lead, back: false, x: Self.leadFeet.x, t: t, hops: isWorking)
                Canvas { gc, _ in tinted(gc, sky) { drawFront($0, t: t) } }
                if wild != nil { alertBubble(t: t) }
                hud(t: t)
            }
        }
        .frame(width: HGSSEncounterField.size.width, height: HGSSEncounterField.sceneHeight, alignment: .topLeading)
        .onChange(of: progress) { old, new in
            guard new > old else { return }
            let now = Date().timeIntervalSinceReferenceDate
            gains = gains.filter { now - $0 < 1 } + [now]
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.t("풀숲"))
        .accessibilityValue(Text(min(1, max(0, progress)), format: .percent.precision(.fractionLength(0))))
    }

    // MARK: Drawing

    private func px(_ gc: GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat = 1, _ h: CGFloat = 1, _ color: Color) {
        let u = Self.unit
        gc.fill(Path(CGRect(x: x.rounded(.down) * u, y: (y.rounded(.down) - Self.rise) * u, width: w * u, height: h * u)), with: .color(color))
    }

    private func disc(_ gc: GraphicsContext, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: Color) {
        let ri = Int(r)
        for dy in -ri...ri {
            let half = (r * r - CGFloat(dy * dy)).squareRoot().rounded()
            px(gc, cx - half, cy + CGFloat(dy), half * 2 + 1, 1, color)
        }
    }

    /// A stable per-seed value in 0..<n.
    private func hash(_ x: Int, _ n: Int) -> Int { Int((UInt32(truncatingIfNeeded: x &* 2_654_435_761) >> 9) % UInt32(max(1, n))) }

    private var sway: Double { 0.3 + progress * 1.2 + (isWorking ? 0.5 : 0) }

    private func drawBack(_ gc: GraphicsContext, t: Double, sky: WildWaitSky) {
        let c = WildWaitPalette.rgb
        // Sky: six bands, checker-dithered where they meet.
        for (index, hex) in sky.bands.enumerated() {
            let top = CGFloat(index * 11)
            px(gc, 0, top, 256, 11, c(hex))
            if index > 0 { for x in stride(from: 0, to: 256, by: 2) { px(gc, CGFloat(x), top, 1, 1, c(sky.bands[index - 1])) } }
        }
        drawNightSky(gc, t: t, sky: sky)
        if sky.sunAmount > 0 {
            let x = CGFloat(sky.sunX), y = CGFloat(sky.sunY), r = CGFloat(sky.sunRadius).rounded()
            disc(gc, x, y, r + 4, c(sky.sunGlow).opacity(0.5 * sky.sunAmount))
            disc(gc, x, y, r, c(sky.sunColor).opacity(sky.sunAmount))
            disc(gc, x - 2, y - 2, (r / 2).rounded(.down), c(sky.sunGlow).opacity(sky.sunAmount))
        }
        for (offset, y, scale) in [(0.0, 12.0, 1.0), (110.0, 28.0, 0.7), (190.0, 8.0, 0.8)] {
            let x = CGFloat((t * 2 + offset).truncatingRemainder(dividingBy: 320)) - 40
            let w = CGFloat(28 * scale)
            px(gc, x + 6, y - 4, w * 0.45, 4, c(sky.cloud)); px(gc, x + w * 0.4, y - 7, w * 0.35, 7, c(sky.cloud))
            px(gc, x, y, w, 5, c(sky.cloud)); px(gc, x + 2, y + 5, w - 4, 2, c(sky.cloudShade))
        }
        // Mountains with lit left faces and snow caps.
        let peaks: [(CGFloat, CGFloat)] = [(18, 34), (62, 26), (108, 36), (152, 24), (200, 32), (244, 28)]
        for x in 0..<256 {
            let fx = CGFloat(x)
            var top = Self.horizon, owner = peaks[0]
            for peak in peaks { let y = peak.1 + abs(fx - peak.0) * 0.9; if y < top { top = y; owner = peak } }
            px(gc, fx, top, 1, Self.horizon - top, c(fx < owner.0 ? sky.mountainLight : sky.mountain))
            if top < owner.1 + 5 { px(gc, fx, top, 1, owner.1 + 5 - top, c(sky.snow)) }
        }
        tinted(gc, sky) { drawGround($0, t: t) }
    }

    /// Stars that twinkle and a crescent moon, faded in by the hour.
    private func drawNightSky(_ gc: GraphicsContext, t: Double, sky: WildWaitSky) {
        let moon = CGPoint(x: 200, y: 17)
        if sky.stars > 0 {
            for index in 0..<36 {
                let x = CGFloat(hash(index * 17 + 3, 256)), y = CGFloat(hash(index * 31 + 7, 46))
                if abs(x - moon.x) < 10, y < 27 { continue }
                let twinkle = sin(t * 1.3 + Double(index) * 2.1) > 0.55 ? 0.35 : 1
                let color = WildWaitPalette.star.opacity(sky.stars * twinkle * (index % 3 == 0 ? 1 : 0.7))
                px(gc, x, y, 1, 1, color)
                if index % 9 == 0 { px(gc, x - 1, y, 3, 1, color); px(gc, x, y - 1, 1, 3, color) }
            }
        }
        if sky.moon > 0 {
            disc(gc, moon.x, moon.y, 6, WildWaitPalette.moon.opacity(sky.moon))
            disc(gc, moon.x + 3, moon.y - 1, 5, WildWaitPalette.rgb(sky.bands[1]).opacity(sky.moon))
        }
    }

    /// Draws into a layer, then lays the hour's tint over only what was drawn.
    private func tinted(_ gc: GraphicsContext, _ sky: WildWaitSky, draw: (GraphicsContext) -> Void) {
        guard sky.tintAmount > 0 else { return draw(gc) }
        gc.drawLayer { layer in
            draw(layer)
            layer.blendMode = .sourceAtop
            layer.fill(Path(CGRect(x: 0, y: 0, width: 256 * Self.unit, height: 192 * Self.unit)),
                       with: .color(WildWaitPalette.rgb(sky.tint).opacity(sky.tintAmount)))
        }
    }

    private func drawGround(_ gc: GraphicsContext, t: Double) {
        let p = WildWaitPalette.self
        for x in 0..<256 {
            let y = (54 + 3 * sin(Double(x) * 0.05) + 2 * sin(Double(x) * 0.13)).rounded()
            px(gc, CGFloat(x), CGFloat(y), 1, Self.horizon - CGFloat(y), p.hill); px(gc, CGFloat(x), CGFloat(y) + 6, 1, Self.horizon - CGFloat(y) - 6, p.hillShade)
        }
        // The tree line, far trees first.
        for index in 0..<22 {
            let x = CGFloat(index * 12 + hash(index, 7)), r = CGFloat(4 + hash(index + 40, 3)), base = Self.horizon + 2
            px(gc, x - 1, base - 4, 2, 5, p.trunk)
            disc(gc, x, base - 4 - r, r, p.canopy)
            disc(gc, x - 2, base - 6 - r, r - 3, p.canopyLight)
            px(gc, x - r + 2, base - 4, r * 2 - 3, 1, p.canopyShade)
        }
        // Meadow and flowers.
        px(gc, 0, Self.horizon, 256, 192 - Self.horizon, p.meadow)
        for y in stride(from: Int(Self.horizon) + 4, to: 192, by: 6) { px(gc, 0, CGFloat(y), 256, 1, p.meadowStripe) }
        for index in 0..<26 {
            let x = CGFloat(hash(index * 13 + 5, 250)) + 3, y = Self.horizon + 4 + CGFloat(hash(index * 29 + 1, 14))
            let color = p.flowers[index % p.flowers.count]
            px(gc, x - 1, y, 3, 1, color); px(gc, x, y - 1, 1, 3, color); px(gc, x, y, 1, 1, p.flowerHeart)
        }
        // The tall-grass patch the lead stands in, its back rows behind the lead.
        for y in 76..<192 { let inset = CGFloat(max(0, 82 - y)) * 4; px(gc, 28 + inset, CGFloat(y), 228 - inset, 1, p.patch) }
        grassRow(gc, baseline: 84, from: 32, t: t)
        grassRow(gc, baseline: 90, from: 26, t: t)
        px(gc, Self.leadFeet.x - 16, Self.leadFeet.y - 2, 32, 3, p.shadow.opacity(0.4))
        if progress > 0 { drawBush(gc, t: t) }
    }

    private func drawFront(_ gc: GraphicsContext, t: Double) {
        grassRow(gc, baseline: 97, from: 20, t: t)
        drawGains(gc, t: t)
    }

    /// Tufts of three blades: a dark base, a lighter body and pale tips that lean with the wind.
    private func grassRow(_ gc: GraphicsContext, baseline: CGFloat, from start: CGFloat, t: Double) {
        let p = WildWaitPalette.self
        var x = Int(start)
        while x < 260 {
            let seed = x * 7 + Int(baseline) * 31
            let height = CGFloat(7 + hash(seed, 5))
            let lean = CGFloat((sin(t * (1.6 + sway) + Double(x) * 0.3 + Double(baseline)) * sway).rounded())
            for (dx, scale) in [(-2, 0.7), (0, 1.0), (2, 0.8)] {
                let h = (height * scale).rounded(), bx = CGFloat(x + dx)
                px(gc, bx, baseline - h / 2, 2, h / 2, p.blade)
                px(gc, bx + (dx == 0 ? lean : (lean / 2).rounded()), baseline - h, 2, h / 2, p.bladeMid)
                px(gc, bx + lean, baseline - h, 1, 2, p.bladeTip)
            }
            x += 6 + hash(seed + 3, 3)
        }
    }

    /// The bush shakes harder as it nears; leaves hop off its top.
    private func drawBush(_ gc: GraphicsContext, t: Double) {
        let p = WildWaitPalette.self
        let x = Self.bushX(progress: progress), base = Self.leadFeet.y - 2
        let shake = CGFloat(Int(t * (6 + progress * 10 + (wild == nil ? 0 : 8))) % 2 == 0 ? 0 : (wild != nil ? 3 : progress > 0.5 ? 2 : 1))
        px(gc, x - 18, base - 2, 36, 3, p.shadow.opacity(0.5))
        for (dx, h) in [(-16, 14), (-11, 22), (-6, 28), (-1, 31), (4, 27), (9, 22), (14, 15)] {
            let lean = (dx < 0 ? -shake : shake) * (h > 20 ? 1 : 0)
            px(gc, x + CGFloat(dx), base - CGFloat(h), 5, CGFloat(h), p.bush)
            px(gc, x + CGFloat(dx) + lean, base - CGFloat(h), 3, 5, p.bushLight)
            px(gc, x + CGFloat(dx) + lean + 1, base - CGFloat(h), 1, 2, p.bladeTip)
        }
        for index in 0..<Int(1 + progress * 5) {
            let phase = (t * 1.4 + Double(index) * 0.37).truncatingRemainder(dividingBy: 1)
            let lx = x - 12 + CGFloat(hash(index * 7 + Int(t * 1.4), 25))
            px(gc, lx, base - 33 - CGFloat(phase * 14).rounded(), 2, 2, p.leaf.opacity(1 - phase))
        }
    }

    /// Each progress gain sends four leaves from the lead into the bush.
    private func drawGains(_ gc: GraphicsContext, t: Double) {
        guard frozenTime == nil, !reduceMotion else { return }
        let target = CGPoint(x: Self.bushX(progress: progress), y: Self.leadFeet.y - 24), start = CGPoint(x: Self.leadFeet.x + 16, y: Self.leadFeet.y - 36)
        for gain in gains {
            let age = t - gain
            guard (0..<0.9).contains(age) else { continue }
            for index in 0..<4 {
                let f = min(1, max(0, age / 0.9 - Double(index) * 0.08))
                let x = start.x + (target.x - start.x) * f
                let y = start.y + (target.y - start.y) * f - sin(f * .pi) * CGFloat(26 + index * 5)
                px(gc, x, y, 3, 3, WildWaitPalette.leaf)
            }
        }
    }

    @ViewBuilder private func sprite(_ pokemon: GamePokemon?, back: Bool, x: CGFloat, t: Double, hops: Bool) -> some View {
        if let pokemon, let image = HGSSPokemonEntry.image(pokemon: pokemon, back: back, tick: nil, bundle: bundle)
            ?? HGSSBattleSpriteStore.image(name: pokemon.battleAppearanceName, back: back, shiny: pokemon.isShiny, bundle: bundle) {
            let width = floor(image.size.width) * 2, height = floor(image.size.height) * 2
            // The lead hops while the agent works and breathes while it rests.
            let hop: CGFloat = hops ? (Int(t * 4) % 2 == 0 ? -4 : 0) : (Int(t * 1.2) % 2 == 0 ? 0 : -2)
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: width, height: height)
                .position(x: x * Self.unit, y: (Self.leadFeet.y - Self.rise) * Self.unit - HGSSBattleSpriteStore.footRow(image) * 2 + height / 2 + hop)
                .accessibilityLabel(PokemonDisplayName.name(of: pokemon))
        }
    }

    /// "!" over the bush the hidden wild Pokémon shakes, bobbing.
    private func alertBubble(t: Double) -> some View {
        Text("!").font(HGSS.font(24, bold: true)).foregroundStyle(WildWaitPalette.alert)
            .frame(width: 36, height: 36)
            .background(HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).fill(Color.white))
            .overlay(HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 1.5).stroke(WildWaitPalette.plateEdge, lineWidth: 3))
            .position(x: Self.wildX * Self.unit + 8, y: (Self.leadFeet.y - 44) * Self.unit + (Int(t * 3) % 2 == 0 ? 0 : -4))
            .accessibilityHidden(true)
    }

    // MARK: HUD

    private func hud(t: Double) -> some View {
        let percent = Int((min(1, max(0, progress)) * 100).rounded(.down))
        return VStack(alignment: .trailing, spacing: HGSS.Metrics.gap) {
            HStack(spacing: 6) {
                Rectangle().fill(isWorking ? WildWaitPalette.live : WildWaitPalette.rest)
                    .frame(width: 10, height: 10)
                    .opacity(isWorking && Int(t * 2) % 2 == 1 ? 0.35 : 1)
                Text(isWorking ? L10n.t("작업 중") : L10n.t("쉬는 중")).font(HGSS.font(12, bold: true))
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(WildWaitPalette.tray.opacity(0.85), in: HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
            if wild == nil {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(percent)%")
                        .font(HGSS.font(24, bold: true))
                        .contentTransition(.numericText(value: Double(percent)))
                        .animation(.easeOut(duration: 0.3), value: percent)
                    Text(caption).font(HGSS.font(12))
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(WildWaitPalette.tray.opacity(0.85), in: HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0))
            }
        }
        .foregroundStyle(WildWaitPalette.ink)
        .padding(HGSS.Metrics.gap)
        .frame(width: HGSSEncounterField.size.width, alignment: .trailing)
    }

    private var caption: String {
        progress <= 0 ? L10n.t("작업을 시작하면 풀숲이 움직여요")
            : progress < 0.75 ? L10n.t("풀숲에서 무언가 다가오고 있어요")
            : isTrainerNext ? L10n.t("곧 트레이너가 승부를 걸어와요!") : L10n.t("곧 야생 포켓몬이 나와요!")
    }
}

/// A plate in the design system's stepped frame (`HGSSFrame`): dark edge, body, a light line along the top; the cursor
/// turns the edge yellow.
struct WildWaitPlateBackground: View {
    var selected = false
    var body: some View {
        ZStack(alignment: .top) {
            HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).fill(selected ? WildWaitPalette.cursor : WildWaitPalette.plateEdge)
            HGSSFrame(radius: HGSS.Radius.panel, insetAmount: 0).fill(WildWaitPalette.plate).padding(3)
            Rectangle().fill(WildWaitPalette.plateLight).frame(height: 2).padding(.horizontal, 10).padding(.top, 6)
        }
    }
}

/// The party in three columns of two; ↓ from the last row reaches Back above the tray.
struct WildWaitPartyTray: View {
    let party: HGSSEncounterParty
    static let columns = 3
    /// Party-card height, and three cards with the same `gap` between them and at both edges.
    static let gap = HGSS.Metrics.gap
    static let slot = CGSize(width: (HGSSEncounterField.size.width - gap * CGFloat(columns + 1)) / CGFloat(columns),
                             height: HGSS.Metrics.partySlot)

    var body: some View {
        VStack(spacing: Self.gap) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: Self.gap) {
                    ForEach(0..<Self.columns, id: \.self) { column in slot(row * Self.columns + column) }
                }
            }
        }
        .foregroundStyle(WildWaitPalette.ink)
        .frame(width: HGSSEncounterField.size.width, height: HGSSEncounterField.size.height - HGSSEncounterField.sceneHeight)
    }

    @ViewBuilder private func slot(_ index: Int) -> some View {
        if party.members.indices.contains(index) {
            let pokemon = party.members[index]
            Button { party.onSelect(pokemon.id) } label: {
                WildWaitSlot(pokemon: pokemon, selected: party.cursor == index,
                             isActive: pokemon.id == party.activeID, icon: party.icon(pokemon.appearanceName))
            }
            .buttonStyle(.plain)
        } else {
            HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).fill(WildWaitPalette.plateEdge.opacity(0.6))
                .frame(width: Self.slot.width, height: Self.slot.height)
                .accessibilityLabel(L10n.t("빈 포켓몬 슬롯"))
        }
    }
}

/// One party slot: the menu icon at 2× centred on its drawn pixels, the name, the level and the design system's HP bar.
private struct WildWaitSlot: View {
    let pokemon: GamePokemon
    let selected: Bool
    let isActive: Bool
    let icon: NSImage?

    var body: some View {
        let fainted = pokemon.hp <= 0
        // `menuSpacing` inside the frame on both sides (clear of its 6 pt border), `gap` between icon and text.
        HStack(spacing: HGSS.Metrics.gap) {
            WildWaitIcon(image: icon).saturation(fainted ? 0 : 1).opacity(fainted ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 2) {
                    Text(PokemonDisplayName.name(of: pokemon)).font(HGSS.font(16, bold: true)).lineLimit(1).hgssFit()
                    if isActive { Text("★").font(HGSS.font(12)).foregroundStyle(WildWaitPalette.cursor) }
                }
                Text(fainted ? L10n.t("기절") : "Lv.\(pokemon.progression.profile.level)")
                    .font(HGSS.font(12)).foregroundStyle(fainted ? WildWaitPalette.hpLow : WildWaitPalette.dim)
                HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP)
            }
            .frame(width: WildWaitPartyTray.slot.width - 64 - HGSS.Metrics.gap - HGSS.Metrics.menuSpacing * 2, alignment: .leading)
        }
        .padding(.horizontal, HGSS.Metrics.menuSpacing)
        .frame(width: WildWaitPartyTray.slot.width, height: WildWaitPartyTray.slot.height, alignment: .leading)
        .background {
            HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).fill(WildWaitPalette.plate)
            HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).stroke(WildWaitPalette.plateEdge, lineWidth: 4)
        }
        .overlay {
            if selected {
                HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).stroke(WildWaitPalette.cursor, lineWidth: 4).allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
    }
}

/// A 32 × 32 menu icon at 2×, shifted so its drawn pixels sit in the middle of the 64 pt square.
struct WildWaitIcon: View {
    let image: NSImage?
    /// Keyed by the image itself (NSCache keeps the key), so a freed icon's address is never reused for another.
    private static let offsets = NSCache<NSImage, NSValue>()

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.none).frame(width: 64, height: 64).offset(Self.offset(image))
            }
        }
        .frame(width: 64, height: 64)
    }

    /// Half the gap between the drawn pixels' box and the canvas centre, in 2× points.
    static func offset(_ image: NSImage) -> CGSize {
        if let cached = offsets.object(forKey: image) { return cached.sizeValue }
        guard let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data), bitmap.pixelsWide > 0 else { return .zero }
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in 0..<bitmap.pixelsHigh { for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        guard maxX >= 0 else { return .zero }
        let scale = 64 / CGFloat(bitmap.pixelsWide)
        let dx = (CGFloat(bitmap.pixelsWide) - CGFloat(minX + maxX + 1)) / 2 * scale
        let dy = (CGFloat(bitmap.pixelsHigh) - CGFloat(minY + maxY + 1)) / 2 * scale
        let offset = CGSize(width: dx.rounded(), height: dy.rounded())
        offsets.setObject(NSValue(size: offset), forKey: image)
        return offset
    }
}

/// The question under the scene: the lead's state on top (what the battle would be fought with), then 배틀하기 / 나중에.
private struct WildWaitQuestionBox: View {
    let question: HGSSEncounterQuestion
    let lead: GamePokemon?
    let icon: NSImage?

    var body: some View {
        VStack(spacing: HGSS.Metrics.gap) {
            if let lead { WildWaitLeadCard(pokemon: lead, icon: icon) }
            // The species, level and shininess stay hidden until the battle entrance.
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(question.trainerName.map { L10n.t("{name|이/가} 승부를 걸어왔어요!", ["name": $0]) } ?? L10n.t("풀숲에서 야생 포켓몬이 나타났어요!")).font(HGSS.font(16, bold: true))
                    Text(question.canBattle ? L10n.t("지금 배틀할까요?") : L10n.t("대표 포켓몬이 기절해서 배틀할 수 없어요"))
                        .font(HGSS.font(12)).foregroundStyle(WildWaitPalette.dim)
                }
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    choice(L10n.t("배틀하기"), index: 0, action: question.onBattle).disabled(!question.canBattle)
                    choice(L10n.t("나중에"), index: 1, action: question.onLater)
                }
            }
            .padding(.horizontal, HGSS.Metrics.gap)
            .frame(maxHeight: .infinity)
        }
        .foregroundStyle(WildWaitPalette.ink)
        .padding(HGSS.Metrics.gap)
        .frame(width: HGSSEncounterField.size.width, height: HGSSEncounterField.size.height - HGSSEncounterField.sceneHeight)
    }

    private func choice(_ title: String, index: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(HGSS.font(16, bold: true))
                .frame(width: 128, height: 36)
                .background(WildWaitPlateBackground(selected: question.cursor == index))
        }
        .buttonStyle(.plain)
    }
}

/// The lead's state while the question waits: icon, name, gender, ★, level, HP, status and held item.
private struct WildWaitLeadCard: View {
    let pokemon: GamePokemon
    let icon: NSImage?

    var body: some View {
        let fainted = pokemon.hp <= 0
        HStack(spacing: HGSS.Metrics.gap) {
            WildWaitIcon(image: icon).saturation(fainted ? 0 : 1).opacity(fainted ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(PokemonDisplayName.name(of: pokemon)).font(HGSS.font(16, bold: true)).lineLimit(1).hgssFit()
                    if pokemon.gender != .genderless {
                        Text(pokemon.gender == .female ? "♀" : "♂").font(HGSS.font(16, bold: true))
                            .foregroundStyle(pokemon.gender == .female ? WildWaitPalette.female : WildWaitPalette.male)
                    }
                    Text("★").font(HGSS.font(12)).foregroundStyle(WildWaitPalette.cursor)
                    Spacer(minLength: 0)
                    Text("Lv.\(pokemon.progression.profile.level)").font(HGSS.font(16, bold: true))
                }
                HStack(spacing: HGSS.Metrics.gap) {
                    HGSSHPBar(current: pokemon.hp, maximum: pokemon.maxHP)
                    Text("\(max(0, pokemon.hp))/\(pokemon.maxHP)").font(HGSS.font(12)).monospacedDigit()
                    HGSSStatusBadge(status: pokemon.status, fainted: fainted)
                }
                Text(pokemon.heldItemDisplayName.map { L10n.t("지닌 도구 {item}", ["item": $0]) } ?? L10n.t("지닌 도구 없음"))
                    .font(HGSS.font(12)).foregroundStyle(WildWaitPalette.dim).lineLimit(1).hgssFit()
            }
        }
        .padding(.horizontal, HGSS.Metrics.menuSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 84)
        .background {
            HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).fill(WildWaitPalette.plate)
            HGSSFrame(radius: HGSS.Radius.control, insetAmount: 2).stroke(WildWaitPalette.plateEdge, lineWidth: 4)
        }
        .accessibilityElement(children: .combine)
    }
}
