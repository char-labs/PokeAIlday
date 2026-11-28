import AppKit
import PetDomain
import SwiftUI

/// One frame of the HGSS evolution scene on the 256×192 main screen, drawn at 2×: BG3 and the 3D
/// layer (both Pokepics and the particles) inside the clamping window, the message box outside it.
struct HGSSEvolutionScene: View {
    struct Messages: Equatable {
        let evolving: String
        let congratulations: String
        let stopped: String

        func text(_ message: HGSSEvolutionTimeline.Message) -> String {
            switch message {
            case .evolving: evolving
            case .congratulations: congratulations
            case .stopped: stopped
            }
        }
    }

    static let size = CGSize(width: HGSS.ds(256), height: HGSS.ds(192))
    /// The message window sits at tiles (2, 19); its frame starts one tile above.
    private static let messageWindowTop: CGFloat = 144
    private static let messageOrigin = CGPoint(x: 16, y: 153)
    private static let messageWidth: CGFloat = 216
    /// The neutral particle camera with `ParticleSystem_SetCameraProjection(…, 1)`: orthographic.
    private static let projection = HGSSParticleProjection(camera: {
        var state = HGSSParticleCamera.State.neutral
        state.projectionType = 1
        return state
    }())

    let frame: HGSSEvolutionTimeline.Frame
    let sourceName: String
    let targetName: String
    let messages: Messages
    /// Shows every character at once instead of printing them one a frame.
    var printsInstantly = false
    /// The ▼ prompt while the scene waits for the player.
    var showsPrompt = false
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        let artwork = HGSSEvolutionArtwork.shared(in: bundle)
        let window = CGRect(x: 0, y: HGSS.ds(CGFloat(frame.windowTop)), width: Self.size.width,
                            height: HGSS.ds(CGFloat(frame.windowBottom - frame.windowTop)))
        return ZStack(alignment: .topLeading) {
            Color.black
            ZStack(alignment: .topLeading) {
                layer(artwork.background)
                Color.white.opacity(Double(frame.backgroundWhite) / Double(HGSSEvolutionTimeline.fadeLevels))
                layer(plane(artwork))
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .mask(alignment: .topLeading) {
                Rectangle().frame(width: window.width, height: window.height).offset(y: window.minY)
            }
            if let image = artwork.messageWindow {
                Image(nsImage: image).resizable().interpolation(.none)
                    .frame(width: HGSS.ds(image.size.width), height: HGSS.ds(image.size.height))
                    .offset(y: HGSS.ds(Self.messageWindowTop))
            }
            if let message = frame.message {
                messageText(messages.text(message), artwork: artwork)
                    .offset(x: HGSS.ds(Self.messageOrigin.x), y: HGSS.ds(Self.messageOrigin.y))
            }
            if showsPrompt {
                Text("▼").font(HGSS.text(.secondary)).foregroundStyle(.white)
                    .offset(x: HGSS.ds(237), y: HGSS.ds(171))
            }
            Color.black.opacity(Double(frame.black) / Double(HGSSEvolutionTimeline.fadeLevels))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
    }

    @ViewBuilder private func layer(_ image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: Self.size.width, height: Self.size.height)
        }
    }

    /// The 3D layer: both Pokepics as integer quads and the SPL particles in front of them.
    private func plane(_ artwork: HGSSEvolutionArtwork) -> NSImage? {
        let pokepics = [
            pokepic(sourceName, scale: frame.sourceScale, animationTick: frame.sourceAnimationTick, polygonID: 0),
            pokepic(targetName, scale: frame.targetScale, animationTick: frame.targetAnimationTick, polygonID: 1),
        ].compactMap { $0 }
        let samples = frame.particleFrame.map(artwork.samples(at:)) ?? []
        return HGSSParticleCompositor.render(samples: samples, programs: artwork.programs,
            projection: { _ in Self.projection }, pokepics: pokepics, bundle: bundle)
    }

    private func pokepic(_ name: String, scale: Int, animationTick: Int?, polygonID: Int) -> HGSSParticleCompositor.PokepicCommand? {
        guard scale > 0, let picture = HGSSBattleSpriteStore.image(name: name, back: false, bundle: bundle) else { return nil }
        let animation = HGSSPokemonEntry.cached(bundle: bundle)?.animation(name: name, back: false)
        let sample = animation?.sample(at: animationTick) ?? .init()
        let posed = animationTick == nil ? picture
            : HGSSPokemonEntry.image(name: name, back: false, tick: animationTick, bundle: bundle) ?? picture
        let image = HGSSSpritePalette.image(posed, tint: 0x7FFF,
            amount: Double(frame.spriteWhite) / Double(HGSSEvolutionTimeline.fadeLevels))
        // PokepicManager_DrawAll submits an integer quad (size · affine) >> 8 wide, from centre − size / 2.
        let width = Int(Double(Int(picture.size.width) * scale >> 8) * sample.scaleX)
        let height = Int(Double(Int(picture.size.height) * scale >> 8) * sample.scaleY)
        guard width > 0, height > 0 else { return nil }
        let centre = CGPoint(x: Double(HGSSEvolutionTimeline.spriteCentre.x + sample.x) * 2,
                             y: Double(HGSSEvolutionTimeline.spriteCentre.y + sample.y) * 2)
        let left = centre.x - Double(width / 2) * 2, top = centre.y - Double(height / 2) * 2
        let right = left + Double(width) * 2, bottom = top + Double(height) * 2
        let radians = sample.rotation * .pi / 180
        let corners = [CGPoint(x: left, y: top), .init(x: right, y: top), .init(x: right, y: bottom), .init(x: left, y: bottom)].map { point in
            let dx = point.x - centre.x, dy = point.y - centre.y
            return CGPoint(x: centre.x + dx * cos(radians) - dy * sin(radians), y: centre.y + dx * sin(radians) + dy * cos(radians))
        }
        return .init(image: image, corners: corners, z: 0, polygonID: polygonID, atlasOrigin: polygonID == 0 ? (0, 0) : (0, 80))
    }

    /// Prints one character a frame; the unprinted rest stays laid out so lines never reflow.
    private func messageText(_ message: String, artwork: HGSSEvolutionArtwork) -> some View {
        let text = HGSS.dialogueLines(message)
        let printed = printsInstantly ? text.count : min(text.count, frame.messageElapsed)
        let visible = Text(String(text.prefix(printed)))
        let hidden = Text(String(text.dropFirst(printed))).foregroundStyle(.clear)
        return (visible + hidden).hgssDialogue(ink: artwork.messageForeground, window: true)
            .lineLimit(2)
            .frame(width: HGSS.ds(Self.messageWidth), alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// Plays the scene at 30 Hz. The species changes at `onCommit`; `onFinish` reports whether it evolved.
struct HGSSEvolutionScreen: View {
    let sourceName: String
    let targetName: String
    let messages: HGSSEvolutionScene.Messages
    /// Bumped by the host for its confirm and cancel keys.
    let confirmSignal: Int
    let cancelSignal: Int
    /// False for a trade evolution, which the original does not let the player stop.
    var allowsCancel = true
    let onCommit: () -> Void
    let onFinish: (_ evolved: Bool) -> Void
    /// The move the evolved Pokémon wants to learn. HGSS asks inside the scene after the congratulations
    /// (asm/unk_020755E8.s, MonTryLearnMoveOnLevelUp), so the scene stays until this is gone, then closes.
    var learning: AnyView? = nil
    /// Tests start at a later frame instead of playing the whole scene.
    var startTick = 0
    @Environment(\.hgssAssetBundle) private var bundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tick = 0
    @State private var openingConfirmed = false
    @State private var cancelTick: Int?
    @State private var closeTick: Int?
    @State private var learningOpened = false

    static func timeline(sourceName: String, targetName: String, messages: HGSSEvolutionScene.Messages,
                         reduced: Bool, bundle: Bundle) -> HGSSEvolutionTimeline {
        let artwork = HGSSEvolutionArtwork.shared(in: bundle)
        func animationLength(_ name: String) -> Int {
            min(maximumAnimationLength, HGSSPokemonEntry.cached(bundle: bundle)?.animation(name: name, back: false)?.duration ?? 0)
        }
        return HGSSEvolutionTimeline(
            introLength: max(minimumAnimationLength, animationLength(sourceName), messages.evolving.count + messageSettle),
            swirlLength: artwork.swirlLength, finaleLength: artwork.finaleLength,
            revealLength: max(minimumAnimationLength, animationLength(targetName)), reduced: reduced)
    }
    private static let minimumAnimationLength = 40
    private static let maximumAnimationLength = 120
    /// Frames a finished message stays before the scene moves on.
    private static let messageSettle = 10

    private var timeline: HGSSEvolutionTimeline {
        Self.timeline(sourceName: sourceName, targetName: targetName, messages: messages, reduced: reduceMotion, bundle: bundle)
    }
    private var openingReleased: Bool { openingConfirmed || cancelTick != nil }
    private var waitsToStart: Bool { !openingReleased && tick == timeline.introEndFrame }
    private var waitsForConfirm: Bool { cancelTick == nil && closeTick == nil && tick >= timeline.endFrame }
    private var canCancel: Bool { allowsCancel && cancelTick == nil && timeline.cancelFrame(requestedAt: tick) != nil }

    var body: some View {
        let frame = timeline.frame(at: tick, cancelledAt: cancelTick, closedAt: closeTick)
        return HGSSEvolutionScene(frame: frame, sourceName: sourceName, targetName: targetName, messages: messages,
                                  printsInstantly: reduceMotion, showsPrompt: waitsToStart || (waitsForConfirm && !learningOpened && tick / 8 % 2 == 0))
            .contentShape(Rectangle())
            .onTapGesture { confirm() }
            .overlay(alignment: .topTrailing) {
                if canCancel {
                    Button(L10n.t("진화 취소  ⌘C")) { cancel() }
                        .buttonStyle(.plain)
                        .font(HGSS.text(.secondary))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.55), in: Rectangle())
                        .padding(4)
                }
            }
            .overlay { if learningOpened, let learning { learning } }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(learningOpened ? "" : frame.message.map(messages.text) ?? "")
            .accessibilityIdentifier("evolution-scene")
            .onChange(of: confirmSignal) { confirm() }
            .onChange(of: cancelSignal) { cancel() }
            .onChange(of: learning == nil) { _, settled in
                if settled, learningOpened { learningOpened = false; closeTick = tick }
            }
            .onAppear { if startTick > 0 { tick = startTick; openingConfirmed = true } }
            .task(id: openingReleased) { await play() }
    }

    private func confirm() {
        if waitsToStart { openingConfirmed = true }
        else if waitsForConfirm, !learningOpened {
            if learning != nil { learningOpened = true } else { closeTick = tick }
        }
    }

    private func cancel() {
        guard canCancel else { return }
        cancelTick = openingConfirmed
            ? timeline.cancelFrame(requestedAt: tick)
            : max(tick, timeline.introEndFrame)
    }

    private func play() async {
        let clock = ContinuousClock()
        let frameNanoseconds = Int64(1_000_000_000 / HGSSEvolutionTimeline.framesPerSecond)
        let start = clock.now - .nanoseconds(Int64(tick) * frameNanoseconds)
        while !Task.isCancelled {
            do { try await clock.sleep(until: start.advanced(by: .nanoseconds(Int64(tick + 1) * frameNanoseconds))) } catch { return }
            // Paced by the wall clock: a frame that was slow to draw drops the ones it overran.
            let previous = tick
            let proposed = max(tick + 1, Int((clock.now - start) / .nanoseconds(frameNanoseconds)))
            tick = timeline.playbackTick(proposed: proposed, openingConfirmed: openingReleased)
            if waitsToStart { return }
            if let cancelTick {
                if tick >= timeline.cancelEndFrame(cancelTick) { onFinish(false); return }
            } else if previous < timeline.commitFrame, tick >= timeline.commitFrame {
                onCommit()
            } else if let closeTick, tick >= closeTick + HGSSEvolutionTimeline.closeLength {
                onFinish(true); return
            }
        }
    }
}
