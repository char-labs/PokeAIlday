import AppKit
import PetDomain
import SwiftUI

/// HGSS overlay 95 `HatchEggApp` states 3–7, frame by frame from `HGSSEggArtwork/HGSSEggHatchTimeline.json`
/// (pret/pokeheartgold e1d5a46). Drawn over the screen the player is on, as the original draws over the field.
struct HGSSEggHatchTimeline: Decodable {
    struct Frame: Decodable, Equatable {
        let x: Double, y: Double
        let cell: Int
        let sx: Double, sy: Double
        let show: Bool
        /// The black bars' top edges (each 48 tall).
        let top: Double, bottom: Double
        /// Screen and Pokémon brightness toward white, 0…16.
        let white: Int
        let pokemon: Bool
        let spriteWhite: Int
    }
    struct Emitter: Decodable { let emitter: Int; let frame: Int }
    let framesPerSecond: Int
    let emitters: [Emitter]
    let cry: Int
    let frames: [Frame]

    @MainActor private static var cache: [String: HGSSEggHatchTimeline] = [:]

    @MainActor static func load(bundle: Bundle) -> HGSSEggHatchTimeline? {
        if let cached = cache[bundle.bundlePath] { return cached }
        guard let url = HGSSEggArtwork.url("HGSSEggHatchTimeline", "json", bundle: bundle),
              let data = try? Data(contentsOf: url) else { return nil }
        let timeline = try? JSONDecoder().decode(Self.self, from: data)
        cache[bundle.bundlePath] = timeline
        return timeline
    }

    func frame(at tick: Int) -> Frame? { frames.isEmpty ? nil : frames[min(max(0, tick), frames.count - 1)] }

    /// The shell bits of each burst. ponytail: a straight fling with gravity and a fade, not the SPA program in
    /// `HGSSEggEffects.json` (emission counts and lives are its; the paths are not). Port the SPA emitters if the
    /// bursts need to match captures.
    struct Particle: Equatable { let texture: Int; let x: Double; let y: Double; let alpha: Double }
    func particles(at tick: Int) -> [Particle] {
        emitters.flatMap { burst -> [Particle] in
            let age = tick - burst.frame
            let life = burst.emitter == 0 ? 19 : 23
            guard age >= 0, age < life else { return [] }
            let count = burst.emitter >= 2 ? 8 : 4
            return (0..<count).map { index in
                let angle = -Double.pi / 2 + (Double(index) - Double(count - 1) / 2) * (burst.emitter >= 2 ? 0.45 : 0.6)
                let speed = burst.emitter >= 2 ? 2.6 : 1.8
                let t = Double(age)
                return Particle(texture: burst.emitter >= 2 ? index % 3 : 0,
                                x: 128 + cos(angle) * speed * t, y: 112 + sin(angle) * speed * t + 0.08 * t * t,
                                alpha: 1 - t / Double(life))
            }
        }
    }
}

enum HGSSEggArtwork {
    static func url(_ name: String, _ ext: String, bundle: Bundle) -> URL? {
        bundle.url(forResource: name, withExtension: ext, subdirectory: "HGSSEggArtwork")
            ?? bundle.url(forResource: name, withExtension: ext)
    }

    static func image(_ name: String, bundle: Bundle) -> NSImage? { url(name, "png", bundle: bundle).flatMap(NSImage.init(contentsOf:)) }

    /// The egg's party icon: the first square frame of `egg-icon` (party screen and PC party tray).
    static func icon(bundle: Bundle) -> CGImage? {
        guard let cg = image("egg-icon", bundle: bundle)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return cg.cropping(to: CGRect(x: 0, y: 0, width: cg.width, height: cg.width))
    }
}

struct HGSSEggHatchScreen: View {
    let baby: GamePokemon
    /// Called once the nickname question is answered: true opens the naming screen.
    let onFinish: (_ nickname: Bool) -> Void
    @Environment(\.hgssAssetBundle) private var bundle
    @State private var tick: Int
    @State private var asking = false
    @State private var yes = true
    @State private var answered = false

    /// Tests start at a later frame instead of playing the whole scene.
    init(baby: GamePokemon, startTick: Int = 0, onFinish: @escaping (_ nickname: Bool) -> Void) {
        self.baby = baby
        self.onFinish = onFinish
        _tick = State(initialValue: startTick)
    }

    private var timeline: HGSSEggHatchTimeline? { HGSSEggHatchTimeline.load(bundle: bundle) }
    private var name: String { PokemonDisplayName.name(of: baby) }

    var body: some View {
        let timeline = timeline
        let frame = timeline?.frame(at: tick)
        let ended = tick >= (timeline?.cry ?? 0)
        return ZStack(alignment: .topLeading) {
            // `HatchEggApp` shows the evolution scene's BG3; the panel behind never shows through.
            Color.black
            if let background = HGSSEvolutionArtwork.shared(in: bundle).background {
                Image(nsImage: background).resizable().interpolation(.none)
                    .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
            }
            if let frame {
                if frame.show, let egg = HGSSEggArtwork.image("egg-hatch-\(frame.cell)", bundle: bundle) {
                    Image(nsImage: egg).resizable().interpolation(.none)
                        .frame(width: HGSS.ds(32) * frame.sx, height: HGSS.ds(32) * frame.sy)
                        .position(x: HGSS.ds(frame.x), y: HGSS.ds(frame.y))
                }
                ForEach(Array((timeline?.particles(at: tick) ?? []).enumerated()), id: \.offset) { _, bit in
                    if let image = HGSSEggArtwork.image(String(format: "hgss-egg-spa-%02d", bit.texture), bundle: bundle) {
                        Image(nsImage: image).resizable().interpolation(.none)
                            .frame(width: HGSS.ds(16), height: HGSS.ds(16))
                            .opacity(bit.alpha).position(x: HGSS.ds(bit.x), y: HGSS.ds(bit.y))
                    }
                }
                Color.black.frame(height: HGSS.ds(48)).offset(y: HGSS.ds(frame.top))
                Color.black.frame(height: HGSS.ds(48)).offset(y: HGSS.ds(frame.bottom))
                Color.white.opacity(Double(frame.white) / 16)
                if frame.pokemon, let sprite = HGSSBattleSpriteStore.image(name: baby.name, back: false, shiny: baby.isShiny, bundle: bundle) {
                    // The front sprite stands on the egg's base line (DS y 136).
                    ZStack {
                        Image(nsImage: sprite).resizable().interpolation(.none)
                        Image(nsImage: sprite).resizable().renderingMode(.template).interpolation(.none)
                            .foregroundStyle(.white).opacity(Double(frame.spriteWhite) / 16)
                    }
                    .frame(width: HGSS.ds(80), height: HGSS.ds(80))
                    .position(x: HGSS.ds(128), y: HGSS.ds(96))
                }
            }
            if ended {
                VStack(alignment: .trailing, spacing: HGSS.Metrics.gap) {
                    if asking {
                        HGSSFieldChoices(titles: [L10n.t("예"), L10n.t("아니요")], selected: yes ? 0 : 1) { answer($0 == 0) }
                            .padding(.trailing, HGSS.Metrics.gap)
                    }
                    Button { confirm() } label: {
                        // msg_0040_00063, then 00064.
                        HGSSDialogueWindow(text: asking
                            ? L10n.t("태어난 {pokemon}에게\n이름을 붙이겠습니까?", ["pokemon": name])
                            : L10n.t("알에서 {pokemon|이/가} 태어났다!", ["pokemon": name]),
                                           showsContinue: !asking)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ended ? L10n.t("알에서 {pokemon|이/가} 태어났다!", ["pokemon": name]) : L10n.t("알이 부화하고 있습니다"))
        .gameKeyboard(priority: 80) { key in
            guard ended else { return true } // The scene takes every key while it plays.
            switch key {
            case .up, .down: if asking { yes.toggle() }
            case .confirm: confirm()
            case .cancel, .back: if asking { answer(false) } else { confirm() }
            default: break
            }
            return true
        }
        .onDisappear { if !answered { answered = true; onFinish(false) } }
        .task { await play() }
    }

    private func confirm() {
        guard tick >= (timeline?.cry ?? 0) else { return }
        if asking { answer(yes) } else { asking = true }
    }

    private func answer(_ nickname: Bool) {
        guard !answered else { return }
        answered = true
        onFinish(nickname)
    }

    private func play() async {
        guard let timeline else { return }
        let frameNanoseconds = UInt64(1_000_000_000 / timeline.framesPerSecond)
        while tick < timeline.cry, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: frameNanoseconds)
            tick += 1
        }
    }
}
