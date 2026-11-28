import AppKit
import PetDomain
import SwiftUI

/// The HGSS trade sequence (overlay 71) as numbers: phases, frame counts and the motion inside each.
/// The artwork archive a/0/8/9 is byte-identical to pokeplatinum's demo_trade.narc, so the constants follow its
/// decompiled src/cutscenes/trade_sequence/*.c. Frames are DS frames (60 per second); positions are DS pixels on
/// the upper or lower screen. The 3D ball (member 27) is rendered from the original model at the screen position
/// and radius its projection gives (keyframed from that projection), with the model's own spin.
enum HGSSTradeSequence {
    enum Phase: Int, CaseIterable {
        case send, tube, flyby, wormhole, receiveBall, reveal, receive

        /// Phase lengths: send 282, tube 324, ball flyby 131, wormhole 86, receive ball 131, reveal 188, receive 290.
        var frames: Int { [282, 324, 131, 86, 131, 188, 290][rawValue] }
    }

    enum Screen { case upper, lower }

    static let totalFrames = Phase.allCases.reduce(0) { $0 + $1.frames }

    /// The phase playing at `frame` and the frame inside it; nil once the sequence is over.
    static func locate(_ frame: Int) -> (phase: Phase, local: Int)? {
        var start = 0
        for phase in Phase.allCases {
            if frame < start + phase.frames { return frame < 0 ? nil : (phase, frame - start) }
            start += phase.frames
        }
        return nil
    }

    struct Ball: Equatable {
        var screen: Screen
        var x: Double
        var y: Double
        var radius: Double
        var alpha = 1.0
        /// 0…1: the 3D layer's brightness blend towards white.
        var white = 0.0
        /// The model's X, Y, Z angles in degrees (applied in that order) and the camera's pitch.
        var rotation = SIMD3<Double>(0, 337.5, 0)
        var pitch = 0.0
    }

    private typealias Key = (f: Double, x: Double, y: Double, r: Double)

    private static func along(_ keys: [Key], _ f: Double) -> (x: Double, y: Double, r: Double)? {
        guard let first = keys.first, let last = keys.last, f >= first.f, f <= last.f else { return nil }
        guard let next = keys.firstIndex(where: { $0.f >= f }), next > 0 else { return (first.x, first.y, first.r) }
        let a = keys[next - 1], b = keys[next], t = (f - a.f) / (b.f - a.f)
        return (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.r + (b.r - a.r) * t)
    }

    private static func ramp(_ f: Int, from start: Int, over frames: Int) -> Double {
        min(max(Double(f - start) / Double(frames), 0), 1)
    }

    // MARK: Send (main engine on the lower screen)

    static let sendWhitenStart = 172, sendOrbStart = 184, sendBallStart = 205

    /// Bounce after the Pokémon turned into the ball: gravity −1920 and first speed 12128 (fx32) per frame,
    /// restitution 0.44, at 1.288 px per unit; the floor is screen y 101.
    static func sendBall(_ f: Int) -> Ball? {
        guard f >= sendBallStart else { return nil }
        var y = 26.5, speed = 2.961, x = 128.0, drift = 0.0, resting = false, spin = 0.0, turned = 0.0
        for _ in 0..<(f - sendBallStart) where !resting {
            y += speed; speed -= 0.469; x += drift; turned += spin
            if y <= -4 {
                // Spin 176 (of 65536 per turn) from the first bounce: it rolls as it drifts.
                y = -4; speed = -speed * 0.44; drift = 0.28; spin = 0.967
                if speed < 0.977 { resting = true }
            }
        }
        return Ball(screen: .lower, x: x, y: 96 - y * 1.288, radius: 12.4, white: 1 - ramp(f, from: sendBallStart, over: 16),
                    rotation: [turned, 337.5, -turned])
    }

    // MARK: Tube (lower screen first; the 3D layer moves to the upper screen at `tubeSwap`)

    static let tubeBallStart = 46, tubeSwap = 125, tubeShimmerStop = 128, tubeScrollStart = 160

    private static let zoomOut: [(Double, Double)] = [(0, 0.281), (1, 0.281), (9, 0.304), (17, 0.379), (21, 0.447), (25, 0.544), (29, 0.686), (33, 0.894), (35, 1)]
    private static let zoomIn: [(Double, Double)] = [(0, 1), (1, 1), (9, 0.922), (13, 0.839), (17, 0.735), (21, 0.62), (25, 0.503), (29, 0.394), (33, 0.296), (36, 0.25)]

    private static func sample(_ table: [(Double, Double)], _ f: Double) -> Double {
        guard let last = table.last, f < last.0 else { return table.last?.1 ?? 1 }
        guard let next = table.firstIndex(where: { $0.0 >= f }), next > 0 else { return table[0].1 }
        let a = table[next - 1], b = table[next]
        return a.1 + (b.1 - a.1) * (f - a.0) / (b.0 - a.0)
    }

    /// Map pixels per screen pixel while the picture zooms out from the DS icon (BG scale 1152 → 4096 in 35 frames).
    static func tubeScale(_ f: Int) -> Double { sample(zoomOut, Double(f)) }

    /// How far the picture has scrolled down: +288/4096 px per frame per frame, stopping at 512 px (121 frames).
    static func tubeScroll(_ f: Int) -> Double {
        let n = Double(max(0, f - tubeScrollStart))
        return min(512, 0.0703 * n * (n + 1) / 2)
    }

    static func tubeBall(_ f: Int) -> Ball? {
        if f < tubeSwap {
            let t = Double(f - tubeBallStart)
            let entry: [Key] = [(1, 128, 131, 12.3), (12, 117, 122, 13), (21, 108, 108, 13.5), (30, 134, 109, 13.9),
                                (38, 109, 94, 14.3), (46, 152, 91, 14.7), (54, 109, 76, 15.1), (62, 138, 49, 15.5), (70, 128, 20, 16), (78, 128, -24, 16)]
            guard let p = along(entry, t) else { return nil }
            // Y spin eases from 90° to 18.3° per frame over the 30 entry frames; on the way out X tips back up to 11.25° per frame.
            let e = min(t, 30), out = max(t - 30, 0), tipping = min(out, 30)
            let yaw = 90 * e - (90 - 18.3) * e * e / 60 + 18.3 * out
            let tip = -(11.25 * tipping * tipping / 60 + 11.25 * max(out - 30, 0))
            return Ball(screen: .lower, x: p.x, y: p.y, radius: p.r, alpha: ramp(f, from: tubeBallStart, over: 24),
                        rotation: [tip, yaw, 0], pitch: 28.3)
        }
        let back: [Key] = [(1, 126, 189, 15.2), (10, 130, 149, 15.2), (20, 128, 105, 15.2), (131, 128, 105, 15.2),
                           (184, 128, 142, 15.2), (186, 128, 142, 15.2), (191, 128, 16, 15.2), (193, 128, -35, 15.2)]
        let u = Double(f - tubeSwap)
        guard let p = along(back, u) else { return nil }
        // The Y spin dies out over 30 frames while a slow roll about Z builds up to 1.4° per frame over 50.
        let slowing = min(u, 30), rolling = min(u, 50)
        return Ball(screen: .upper, x: p.x, y: p.y, radius: p.r,
                    rotation: [0, 18.3 * slowing - 18.3 * slowing * slowing / 60, 1.4 * rolling * rolling / 100 + 1.4 * max(u - 50, 0)])
    }

    /// Ring orders (1…14) lit at `f`: a spark starts every 30 frames and moves one ring every 2 frames.
    static func rings(_ f: Int, from start: Int, until stop: Int, outward: Bool) -> [Int] {
        guard f >= start else { return [] }
        return stride(from: start, to: min(f, stop) + 1, by: 30).compactMap { spawn in
            let step = (f - spawn) / 2
            guard step < 15 else { return nil }
            let order = outward ? step : 14 - step
            return order >= 1 ? order : nil
        }
    }

    /// Blue streaks rushing down once the pillar fills the screens: 20 pairs, 33 px per frame, wrapping every 452 px.
    /// ponytail: positions come from a small fixed generator, not the original MT19937 seed 56182737.
    static func streaks(_ f: Int) -> [(x: Double, y: Double)] {
        let n = f - tubeScrollStart - 60
        guard n >= 0 else { return [] }
        var state: UInt32 = 56_182_737
        func next() -> Int { state = state &* 1_664_525 &+ 1_013_904_223; return Int(state >> 8) }
        return (0..<min(20, n / 13 + 1)).compactMap { index in
            let x = Double(12 + next() % 232), start = Double(-28 + next() % 452)
            let age = n - index * 13
            let travelled = start + 33 * Double(age)
            // A streak is drawn from its first wrap on.
            guard travelled >= 424 else { return nil }
            return (x, (travelled + 28).truncatingRemainder(dividingBy: 452) - 28)
        }
    }

    // MARK: Ball flyby and return (sky)

    static func flybyBall(_ f: Int) -> Ball? {
        let t = Double(f - 13)
        let lower: [Key] = [(2, 144, 281, 116), (3, 100, 141, 78), (4, 80, 63, 58), (5, 71, 12, 45), (6, 69, -25, 37), (8, 68, -90, 30)]
        // Model angles (45°, 315°, 0) with X turning 4.2° per frame; the camera looks up at the ball.
        let rotation = SIMD3<Double>(45 + 4.22 * t, 315, 0)
        if let p = along(lower, t) { return Ball(screen: .lower, x: p.x, y: p.y, radius: p.r, rotation: rotation, pitch: -35) }
        let upper: [Key] = [(9, 79, 143, 26), (12, 102, 110, 18), (15, 127, 100, 14), (21, 148, 110, 10), (27, 129, 118, 8.4), (33, 115, 104, 6.6),
                            (39, 128, 94, 5.4), (45, 137, 100, 4.8), (51, 128, 105, 4.3), (57, 121, 98, 3.8), (60, 123, 95, 3.5), (66, 130, 96, 2), (71, 129, 98, 0.7)]
        return along(upper, t).map { Ball(screen: .upper, x: $0.x, y: $0.y, radius: $0.r, rotation: rotation, pitch: -59.3) }
    }

    static let flybyStarStart = 94, receiveStarStart = 9

    static func receiveBall(_ f: Int) -> Ball? {
        let t = Double(f - 30)
        let upper: [Key] = [(1, 129, 98, 1), (7, 131, 96, 2.5), (13, 122, 96, 3.9), (22, 129, 109, 4.7), (31, 135, 102, 5.4), (40, 115, 116, 6.9),
                            (49, 142, 136, 9.4), (58, 125, 131, 12.8), (61, 105, 149, 15.6), (64, 89, 190, 20.5), (66, 86, 230, 23)]
        // The flyby in reverse: X turns back 4.2° per frame.
        let rotation = SIMD3<Double>(45 - 4.22 * t, 315, 0)
        if let p = along(upper, t) { return Ball(screen: .upper, x: p.x, y: p.y, radius: p.r, rotation: rotation, pitch: -59.3) }
        let lower: [Key] = [(67, 89, 21, 25), (68, 94, 48, 28), (69, 103, 80, 32), (70, 117, 115, 37), (71, 137, 156, 42), (72, 162, 204, 49), (73, 195, 261, 59), (76, 260, 400, 75)]
        return along(lower, t).map { Ball(screen: .lower, x: $0.x, y: $0.y, radius: $0.r, rotation: rotation, pitch: -35) }
    }

    /// The sparkle at (128, 96): cells 10…14, four frames each.
    static func starCell(_ f: Int, from start: Int) -> Int? {
        let step = (f - start) / 4
        return f >= start && step < 5 ? 10 + step : nil
    }

    // MARK: Wormhole

    /// Top edges on the joined screens (0…191 upper, 192…383 lower): the sent Pokémon rises 5.6 px per frame from
    /// below, the received one sinks 2.133 px per frame from above; both stop at 48 after 60 frames.
    static func wormhole(_ f: Int) -> (sending: Double, receiving: Double)? {
        guard f >= 9 else { return nil }
        let n = Double(min(f - 9, 60))
        return (384 - 5.6 * n, -80 + 2.1333 * n)
    }

    // MARK: Reveal (upper screen)

    static let revealRingStart = 58, revealBallFade = 89, revealRingStop = 129, revealZoomStart = 150

    /// Rows the picture has slid up: 9.6 px per frame for 40 frames from frame 18.
    static func revealSlide(_ f: Int) -> Double { 384 * ramp(f, from: 18, over: 40) }
    static func revealScale(_ f: Int) -> Double { sample(zoomIn, Double(f - revealZoomStart)) }

    static func revealBall(_ f: Int) -> Ball? {
        let alpha = 1 - ramp(f, from: revealBallFade, over: 40)
        guard alpha > 0 else { return nil }
        // It spins 22.5° per frame about Y the whole time.
        return Ball(screen: .upper, x: 128, y: -15 + 4.46 * Double(min(max(f - 9, 0), 16)), radius: 15.2, alpha: alpha,
                    rotation: [0, 22.5 * Double(f), 0])
    }

    // MARK: Receive (upper screen)

    static let receiveFallStart = 58, receiveOrbStart = 76, receivePokemonStart = 87

    static func receivedBall(_ f: Int) -> Ball? {
        guard f >= 17, f < receiveOrbStart else { return nil }
        var y = 71.0
        if f >= receiveFallStart + 12 { y = 110.5 - 39.5 * ramp(f, from: receiveFallStart + 12, over: 6) }
        else if f >= receiveFallStart { let n = Double(f - receiveFallStart); y = min(110.5, 71 + 0.302 * n * n) }
        // The Y spin slows from 22.5° to 2.1° per frame over the first 30 frames.
        let n = Double(f - 17), slowing = min(n, 30)
        let yaw = 337.5 + 22.5 * slowing - (22.5 - 2.1) * slowing * slowing / 60 + 2.1 * max(n - 30, 0)
        return Ball(screen: .upper, x: 128, y: y, radius: 12.7, alpha: ramp(f, from: 17, over: 20),
                    white: ramp(f, from: receiveFallStart + 12, over: 8), rotation: [0, yaw, 0])
    }

    /// Light orb cells: shrinking (0,1,2,3 two frames each, 4,5,6 four each) or the reverse when a Pokémon appears.
    static func orbCell(_ f: Int, from start: Int, growing: Bool) -> Int? {
        let n = f - start
        guard n >= 0, n < 20 else { return nil }
        let shrinking = n < 8 ? n / 2 : 4 + (n - 8) / 4
        return growing ? [6, 6, 6, 6, 5, 5, 5, 5, 4, 4, 4, 4, 3, 3, 2, 2, 1, 1, 0, 0][n] : shrinking
    }

    static func ball(_ phase: Phase, _ f: Int) -> Ball? {
        switch phase {
        case .send: sendBall(f)
        case .tube: tubeBall(f)
        case .flyby: flybyBall(f)
        case .wormhole: nil
        case .receiveBall: receiveBall(f)
        case .reveal: revealBall(f)
        case .receive: receivedBall(f)
        }
    }

    // MARK: Fades and messages

    /// Full-screen fade colour and strength for the phase's fade-in and fade-out (StartScreenFade steps).
    static func fade(_ phase: Phase, _ f: Int) -> (white: Bool, amount: Double) {
        let (inWhite, inFrames, outWhite, outStart, outFrames): (Bool, Int, Bool, Int, Int) = switch phase {
        case .send: (false, 16, false, 240, 24)
        case .tube: (false, 8, true, 320, 4)
        case .flyby: (true, 3, true, 115, 16)
        case .wormhole: (true, 8, true, 70, 16)
        case .receiveBall: (true, 8, true, 115, 16)
        case .reveal: (true, 8, false, 164, 8)
        case .receive: (false, 16, false, 273, 16)
        }
        if f >= outStart { return (outWhite, ramp(f, from: outStart, over: outFrames)) }
        return (inWhite, 1 - ramp(f, from: 0, over: inFrames))
    }

    enum Message { case willBeSent, byeBye, sentOver, takeCare }

    static func message(_ phase: Phase, _ f: Int) -> Message? {
        switch (phase, f) {
        case (.send, 29..<90): .willBeSent
        case (.send, 90..<151): .byeBye
        case (.receive, 142..<202): .sentOver
        case (.receive, 202..<262): .takeCare
        default: nil
        }
    }

    /// HGSS picks the pillar and sky colours from the time of day: morning and day, twilight, night.
    static func timeOfDay(hour: Int) -> String {
        switch hour {
        case 4..<17: "day"
        case 17..<20: "evening"
        default: "night"
        }
    }
}

/// Plays the trade on the two DS screens (512×768 pt) and calls `onFinish` when it ends or is skipped.
struct HGSSTradeSequenceView: View {
    let sending: GamePokemon
    let receiving: GamePokemon
    let peerName: String
    let sprite: (String) -> NSImage?
    let onFinish: () -> Void
    @State private var started = Date()
    @State private var finished = false
    @State private var timeOfDay = HGSSTradeSequence.timeOfDay(hour: Calendar.current.component(.hour, from: Date()))
    @Environment(\.hgssAssetBundle) private var bundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Made on first use; nil keeps the archive's flat Poké Ball when the model or a render device is missing.
    @State private var ballRenderer: HGSSTradeBallRenderer?

    /// A fixed frame for render tests; nil plays from `started`.
    var frozenFrame: Int? = nil

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: frozenFrame != nil || finished)) { context in
            let frame = frozenFrame ?? Int(context.date.timeIntervalSince(started) * 60)
            // The 3D ball is rendered here, on the main actor, and handed to the canvas as a picture.
            let ball = HGSSTradeSequence.locate(frame).flatMap { HGSSTradeSequence.ball($0.phase, $0.local) }
            let ballPicture = ball.flatMap { (ballRenderer ?? Self.sharedRenderer(in: bundle))?.image(diameter: Int(($0.radius * 2).rounded()), rotation: $0.rotation, pitch: $0.pitch) }
            ZStack(alignment: .topLeading) {
                Canvas(rendersAsynchronously: false) { graphics, _ in
                    guard let (phase, local) = HGSSTradeSequence.locate(frame) else {
                        graphics.fill(Path(CGRect(x: 0, y: 0, width: 512, height: 768)), with: .color(.black)); return
                    }
                    draw(phase, local, ball: ball, picture: ballPicture, in: &graphics)
                }
                if let (phase, local) = HGSSTradeSequence.locate(frame), let message = HGSSTradeSequence.message(phase, local) {
                    messageWindow(text(for: message)).offset(y: phase == .send ? 384 : 0)
                }
            }
            .frame(width: 512, height: 768)
            .onChange(of: frame >= HGSSTradeSequence.totalFrames) { _, over in if over { finish() } }
        }
        .frame(width: 512, height: 768)
        .background(Color.black)
        .onAppear {
            ballRenderer = Self.sharedRenderer(in: bundle)
            if reduceMotion { finish() }
        }
        .gameKeyboard(priority: 40) { key in
            // The trade is already saved; any confirm or cancel key skips the rest of the scene.
            guard key == .confirm || key == .cancel || key == .back else { return true }
            finish()
            return true
        }
        .accessibilityElement()
        .accessibilityLabel(text(for: .sentOver))
    }

    private static var renderers: [URL: HGSSTradeBallRenderer] = [:]

    /// One renderer per bundle: building the scene and its Metal resources is the costly part.
    static func sharedRenderer(in bundle: Bundle) -> HGSSTradeBallRenderer? {
        if let made = renderers[bundle.bundleURL] { return made }
        let made = HGSSTradeBallRenderer(bundle: bundle)
        renderers[bundle.bundleURL] = made
        return made
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }

    func text(for message: HGSSTradeSequence.Message) -> String {
        let send = PokemonDisplayName.name(of: sending), receive = PokemonDisplayName.name(of: receiving)
        return switch message {
        case .willBeSent: L10n.t("{pokemon|을/를}\n{trainer}에게 보냅니다.", ["pokemon": send, "trainer": peerName])
        case .byeBye: L10n.t("바이바이, {pokemon}!", ["pokemon": send])
        case .sentOver: L10n.t("{trainer|이/가}\n{pokemon|을/를} 보내왔습니다.", ["trainer": peerName, "pokemon": receive])
        case .takeCare: L10n.t("{pokemon|을/를} 소중히 대해 주세요!", ["pokemon": receive])
        }
    }

    /// The message window of main BG1: tiles (2, 19) 27×4, i.e. x 16…231, y 152…183.
    private func messageWindow(_ text: String) -> some View {
        Text(HGSS.dialogueLines(text)).hgssDialogue(window: true).hgssFit(lines: 2)
            .frame(width: 416, height: 64, alignment: .topLeading)
            .padding(.horizontal, 12).padding(.vertical, 2)
            .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
            .offset(x: 28, y: 300)
    }

    // MARK: Drawing (DS pixels × 2)

    private typealias Screen = HGSSTradeSequence.Screen

    private func image(_ name: String) -> NSImage? {
        (bundle.url(forResource: "trade-\(name)", withExtension: "png", subdirectory: "HGSSTradeArtwork")
            ?? bundle.url(forResource: "trade-\(name)", withExtension: "png")).flatMap(NSImage.init(contentsOf:))
    }

    private func origin(_ screen: Screen) -> CGFloat { screen == .upper ? 0 : 384 }

    /// Runs `body` clipped to one screen, in DS pixels with that screen's top-left at the origin.
    private func on(_ screen: Screen, _ graphics: inout GraphicsContext, _ body: (inout GraphicsContext) -> Void) {
        graphics.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: 0, y: origin(screen), width: 512, height: 384)))
            layer.translateBy(x: 0, y: origin(screen))
            layer.scaleBy(x: 2, y: 2)
            body(&layer)
        }
    }

    private func put(_ name: String, in rect: CGRect, opacity: Double = 1, _ graphics: inout GraphicsContext) {
        guard let image = image(name) else { return }
        graphics.opacity = opacity
        graphics.draw(graphics.resolve(Image(nsImage: image).interpolation(.none)), in: rect)
        graphics.opacity = 1
    }

    /// A cell centred on its DS anchor; origins are the exporter's (64×64 at −32, shadow 80×32 at (−40, 0), stars at −16).
    private func cell(_ number: Int, at point: CGPoint, _ graphics: inout GraphicsContext) {
        let box: CGRect = switch number {
        case 0...6: CGRect(x: -32, y: -32, width: 64, height: 64)
        case 7: CGRect(x: -40, y: 0, width: 80, height: 32)
        default: CGRect(x: -16, y: -16, width: 32, height: 32)
        }
        put(String(format: "cell-%02d", number), in: box.offsetBy(dx: point.x, dy: point.y), &graphics)
    }

    private func ball(_ ball: HGSSTradeSequence.Ball?, picture: NSImage?, _ graphics: inout GraphicsContext) {
        guard let ball, ball.alpha > 0, let image = picture ?? image("cell-08") else { return }
        // The rendered model fills its picture; the flat fallback fills 24 of the cell's 32 pixels.
        let side = ball.radius * 2 * (picture == nil ? 32.0 / 24 : 1)
        let rect = CGRect(x: ball.x - side / 2, y: ball.y - side / 2, width: side, height: side)
        on(ball.screen, &graphics) { layer in
            layer.opacity = ball.alpha
            layer.drawLayer { inner in
                inner.draw(inner.resolve(Image(nsImage: image).interpolation(.none)), in: rect)
                if ball.white > 0 {
                    inner.blendMode = .sourceAtop
                    inner.fill(Path(rect), with: .color(.white.opacity(ball.white)))
                }
            }
        }
    }

    /// A Pokémon's front sprite fitted in the 80×80 battle box whose top-left is `corner`.
    private func pokemon(_ pokemon: GamePokemon, corner: CGPoint, footY: CGFloat? = nil, white: Double = 0, _ graphics: inout GraphicsContext) {
        guard let image = sprite(pokemon.name), image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(80 / image.size.width, 80 / image.size.height, 1)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let top = footY.map { $0 - HGSSBattleSpriteStore.footRow(image) * scale } ?? (corner.y + 80 - size.height)
        let rect = CGRect(x: corner.x + (80 - size.width) / 2, y: top, width: size.width, height: size.height)
        graphics.drawLayer { layer in
            layer.draw(layer.resolve(Image(nsImage: image).interpolation(.none)), in: rect)
            if white > 0 {
                layer.blendMode = .sourceAtop
                layer.fill(Path(rect), with: .color(.white.opacity(white)))
            }
        }
    }

    /// The affine pillar map on both screens. `scale` is map pixels per screen pixel around `centre` (a point of the
    /// main screen); `row` is the map row shown at the main screen's top. The other screen sits 256 px away.
    private func pillar(_ name: String, mainScreen: Screen, row: Double, scale: Double, centreY: Double, _ graphics: inout GraphicsContext) {
        guard let image = image("\(name)-\(timeOfDay)") else { return }
        let resolved = graphics.resolve(Image(nsImage: image).interpolation(.none))
        for screen in [Screen.upper, .lower] {
            // Virtual rows: the main screen is 0…191; the upper one is 256 above it, the lower one 256 below.
            let shift: Double = screen == mainScreen ? 0 : (screen == .upper ? -256 : 256)
            on(screen, &graphics) { layer in
                layer.fill(Path(CGRect(x: 0, y: 0, width: 256, height: 192)), with: .color(Color(red: 64 / 255, green: 64 / 255, blue: 64 / 255)))
                // map = (128, centre) + scale · (screen − (128, centre)) + row, so one copy spans 1024 / scale rows.
                let height = 1024 / scale, width = 256 / scale
                let top = centreY + (0 - row - centreY) / scale - shift
                for copy in -2...2 {
                    let y = top + Double(copy) * height
                    guard y < 192, y + height > 0 else { continue }
                    layer.draw(resolved, in: CGRect(x: 128 - 128 / scale, y: y, width: width, height: height))
                }
            }
        }
    }

    private func rings(_ orders: [Int], on screen: Screen, centreY: Double, _ graphics: inout GraphicsContext) {
        guard !orders.isEmpty else { return }
        on(screen, &graphics) { layer in
            for order in orders {
                put(String(format: "ring-%02d", order), in: CGRect(x: 0, y: centreY - 128, width: 256, height: 256), opacity: 0.5, &layer)
            }
        }
    }

    // Cell 7 starts at DS row 100 and is 32 pixels tall.
    private let platformFootY: CGFloat = 100 + 32 / 2

    private func draw(_ phase: HGSSTradeSequence.Phase, _ f: Int, ball state: HGSSTradeSequence.Ball?, picture: NSImage?, in graphics: inout GraphicsContext) {
        graphics.fill(Path(CGRect(x: 0, y: 0, width: 512, height: 768)), with: .color(.black))
        switch phase {
        case .send:
            on(.lower, &graphics) { layer in
                if f >= 17 { cell(7, at: CGPoint(x: 128, y: 100), &layer) }
                if f < HGSSTradeSequence.sendOrbStart {
                    let white = Double(min(max(f - HGSSTradeSequence.sendWhitenStart, 0), 12)) / 12
                    pokemon(sending, corner: CGPoint(x: 88, y: 20), footY: platformFootY, white: white, &layer)
                }
                if let orb = HGSSTradeSequence.orbCell(f, from: HGSSTradeSequence.sendOrbStart, growing: false) {
                    cell(orb, at: CGPoint(x: 128, y: 90), &layer)
                }
            }
            ball(state, picture: picture, &graphics)
        case .tube:
            pillar("tube-send", mainScreen: .lower, row: -HGSSTradeSequence.tubeScroll(f), scale: HGSSTradeSequence.tubeScale(f), centreY: 144, &graphics)
            rings(HGSSTradeSequence.rings(f, from: 1, until: HGSSTradeSequence.tubeShimmerStop, outward: true),
                  on: f < HGSSTradeSequence.tubeSwap ? .lower : .upper, centreY: 128, &graphics)
            // After the swap the sprite space starts on the upper screen; y ≥ 232 falls on the lower one.
            for streak in HGSSTradeSequence.streaks(f) {
                for (cellName, dy) in [("streak-00", 0.0), ("streak-01", 56.0)] {
                    let y = streak.y + dy
                    on(y >= 232 ? .lower : .upper, &graphics) { layer in
                        put(cellName, in: CGRect(x: streak.x - 4, y: (y >= 232 ? y - 232 : y) - 28, width: 8, height: 56), &layer)
                    }
                }
            }
            ball(state, picture: picture, &graphics)
        case .flyby, .receiveBall:
            on(.upper, &graphics) { put("sky-upper-\(timeOfDay)", in: CGRect(x: 0, y: 0, width: 256, height: 192), &$0) }
            on(.lower, &graphics) { put("sky-lower-\(timeOfDay)", in: CGRect(x: 0, y: 0, width: 256, height: 192), &$0) }
            let star = phase == .flyby ? HGSSTradeSequence.starCell(f, from: HGSSTradeSequence.flybyStarStart)
                : HGSSTradeSequence.starCell(f, from: HGSSTradeSequence.receiveStarStart)
            if let star { on(.upper, &graphics) { cell(star, at: CGPoint(x: 128, y: 96), &$0) } }
            ball(state, picture: picture, &graphics)
        case .wormhole:
            for screen in [Screen.upper, .lower] {
                on(screen, &graphics) { put("wormhole", in: CGRect(x: 0, y: 0, width: 256, height: 192), &$0) }
            }
            guard let tops = HGSSTradeSequence.wormhole(f) else { break }
            on(.upper, &graphics) { layer in
                pokemon(receiving, corner: CGPoint(x: 16, y: tops.receiving), &layer)
                pokemon(sending, corner: CGPoint(x: 160, y: tops.sending), &layer)
            }
            on(.lower, &graphics) { pokemon(sending, corner: CGPoint(x: 160, y: tops.sending - 192), &$0) }
        case .reveal:
            pillar("tube-receive", mainScreen: .upper, row: 640 + HGSSTradeSequence.revealSlide(f), scale: HGSSTradeSequence.revealScale(f), centreY: 56, &graphics)
            rings(HGSSTradeSequence.rings(f, from: HGSSTradeSequence.revealRingStart, until: HGSSTradeSequence.revealRingStop, outward: false),
                  on: .upper, centreY: 61, &graphics)
            ball(state, picture: picture, &graphics)
        case .receive:
            on(.upper, &graphics) { layer in
                if f >= 17 { cell(7, at: CGPoint(x: 128, y: 100), &layer) }
                if let orb = HGSSTradeSequence.orbCell(f, from: HGSSTradeSequence.receiveOrbStart, growing: true) {
                    cell(orb, at: CGPoint(x: 128, y: 90), &layer)
                }
                if f >= HGSSTradeSequence.receivePokemonStart {
                    let white = 1 - Double(min(f - HGSSTradeSequence.receivePokemonStart, 12)) / 12
                    pokemon(receiving, corner: CGPoint(x: 88, y: 20), footY: platformFootY, white: white, &layer)
                }
            }
            ball(state, picture: picture, &graphics)
        }
        let fade = HGSSTradeSequence.fade(phase, f)
        if fade.amount > 0 {
            graphics.fill(Path(CGRect(x: 0, y: 0, width: 512, height: 768)), with: .color((fade.white ? Color.white : .black).opacity(fade.amount)))
        }
    }
}
