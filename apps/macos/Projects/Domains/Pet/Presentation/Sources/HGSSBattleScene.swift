import AppKit
import PetDomain
import SwiftUI

struct HGSSBattleScene: View {
    let frame: BattleAnimationFrame
    let sprite: (String) -> NSImage?
    var message: String? = nil
    var mode: HGSSBattleMode = .wild
    var partyCount: Int? = nil
    var battlefieldResource = "battlefield-general-0"
    var bundle: Bundle = .main
    var leaderFrame: GymLeaderFrame? = nil
    /// The Gym Leader cut-in shown over the top screen before the battle start.
    var cutIn: (frame: HGSSGymCutInTimeline.Frame, gymId: String, leaderName: String)? = nil
    @Environment(\.hgssAssetBundle) private var environmentBundle
    private let playerPoint = HGSSBattleLayout.playerTarget
    private let opponentPoint = HGSSBattleLayout.opponentTarget
    /// Rasters this scene value already made. One frame asks for the same background raster from several
    /// places (and SwiftUI may evaluate the body twice); each costs a full 256×192 pass.
    private let rasters = RasterMemo()
    /// Keyed by the asset bundle too: the environment can change while SwiftUI keeps this value.
    private func memo(_ key: String, _ make: () -> NSImage?) -> NSImage? { rasters.image(key + spriteBundle.bundlePath, make) }
    final class RasterMemo {
        private var images: [String: NSImage?] = [:]
        func image(_ key: String, _ make: () -> NSImage?) -> NSImage? {
            if let image = images[key] { return image }
            let image = make()
            images[key] = .some(image)
            return image
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            tornStage.overlay(Color.white.opacity(frame.defeatSceneWhite).allowsHitTesting(false))
            HGSSDialogueWindow(text: displayedMessage)
        }
        .frame(width: 512, height: 384)
        .overlay(Color.white.opacity(frame.defeatDialogueWhite).allowsHitTesting(false))
        .clipped()
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(sceneLabel)
    }

    private var hidesMoveHUD: Bool {
        frame.originalMoveID.map { HGSSMovePresentationFlags.hidesHUD(moveID:$0,bundle:spriteBundle) } ?? false
    }

    private var sceneLabel: String {
        let title = mode == .link ? L10n.t("연결 대전 표시") : mode == .trainer ? L10n.t("트레이너 배틀") : L10n.t("야생 포켓몬 배틀")
        let party = partyCount.map { L10n.t("{title}, 아군 파티 {count}마리", ["title": title, "count": "\(max(0, min(6, $0)))"]) } ?? title
        return frame.weather?.isVisible == true ? "\(party), \(frame.weather?.displayName ?? L10n.t("날씨"))" : party
    }

    private var displayedMessage: String {
        if let message { return message }
        if !frame.message.isEmpty { return frame.message }
        return L10n.t("{pokemon|은/는} 무엇을 할까?", ["pokemon": PokemonDisplayName.name(of: frame.player)])
    }

    /// Script → tick → DS screen line. In the reference capture of that tick everything above the line
    /// still shows the previous tick: the script was still loading resources when VBlank came, so the
    /// new OAM, BG and 3D state reached the display mid-frame (move 338 tick 23 on both sides, the only
    /// partial frame among the 467 captures).
    static let tornFrameLines: [Int: [Int: Int]] = [338: [23: 98]]

    @ViewBuilder private var tornStage: some View {
        if let receipt = nativeReceipt, let tick = frame.originalFrame, tick > 0,
           let line = Self.tornFrameLines[receipt.sourceScriptID]?[tick] {
            let previous = Self(frame: retimedFrame(receipt, to: tick - 1), sprite: sprite, message: message, mode: mode,
                partyCount: partyCount, bundle: bundle, leaderFrame: leaderFrame)
            ZStack(alignment: .topLeading) {
                stage
                previous.stage.mask(alignment: .topLeading) { Rectangle().frame(width: 512, height: CGFloat(line * 2)) }
            }
        } else {
            stage
        }
    }

    private func retimedFrame(_ receipt: HGSSOriginalMovePlayback, to tick: Int) -> BattleAnimationFrame {
        var retimed = frame
        let visual = receipt.visualFrame(at: tick)
        retimed.originalFrame = tick
        retimed.originalVisuals = visual
        if frame.originalPlayerActs ?? true {
            retimed.playerX = visual.actorOffset.x; retimed.playerY = visual.actorOffset.y
            retimed.opponentX = visual.targetOffset.x; retimed.opponentY = visual.targetOffset.y
        } else {
            retimed.opponentX = visual.actorOffset.x; retimed.opponentY = visual.actorOffset.y
            retimed.playerX = visual.targetOffset.x; retimed.playerY = visual.targetOffset.y
        }
        return retimed
    }

    private var stage: some View {
        ZStack(alignment: .topLeading) {
            composedStage
            if let capture = frame.capture { HGSSCaptureEffects(visual: capture, bundle: spriteBundle) }
            if let transition = frame.pokemonTransition { HGSSSwitchEffects(visual: transition, bundle: spriteBundle) }
            HGSSBattleHUD(pokemon: frame.opponent, isPlayer: false)
                .modifier(HGSSPlaneBrightness(amount: brightness(for: 16)))
                .offset(x: HGSSBattleLayout.opponentHUD.minX + frame.opponentHUDX, y: HGSSBattleLayout.opponentHUD.minY)
                .opacity(leaderFrame?.pokemonVisible == false || hidesMoveHUD ? 0 : 1)
            HGSSBattleHUD(pokemon: frame.playerHUDPokemon ?? frame.player, isPlayer: true, experienceFractionOverride: frame.playerExperienceFraction, levelOverride: frame.playerLevelOverride)
                .modifier(HGSSPlaneBrightness(amount: brightness(for: 16)))
                .offset(x: HGSSBattleLayout.playerHUD.minX + frame.playerHUDX, y: HGSSBattleLayout.playerHUD.minY)
                .opacity(leaderFrame?.pokemonVisible == false || hidesMoveHUD ? 0 : 1)
            ForEach(Array(frame.partyGauges.enumerated()), id: \.offset) { _, side in
                HGSSPartyGaugeView(side: side, bundle: spriteBundle)
            }
            if let leaderFrame {
                HGSSGymLeaderOverlay(frame: leaderFrame,
                    bundle: bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle)
            }
            if let cutIn {
                HGSSGymCutInOverlay(frame: cutIn.frame, gymId: cutIn.gymId, leaderName: cutIn.leaderName, bundle: spriteBundle, battlefieldResource: battlefieldResource)
            }
        }
        .frame(width: 512, height: 288, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder private func pokemon(_ pokemon: GamePokemon, back: Bool, x: CGFloat, baseline: CGFloat) -> some View {
        let assetBundle = bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle
        if let image = displayImage(pokemon, back: back, tick: frame.spriteTick, bundle: assetBundle) {
            // Native pixels ×2 only: APNG canvases can overscan the clipped stage.
            let width = max(2, floor(image.size.width) * 2)
            let height = max(2, floor(image.size.height) * 2)
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: width, height: height)
                .overlay {
                    if let tint = originalTint(back: back) {
                        tintColor(tint).opacity(tint.amount)
                            .mask(Image(nsImage: image).resizable().interpolation(.none).frame(width: width, height: height))
                    }
                }
                .scaleEffect(x: originalScale(back: back).width, y: originalScale(back: back).height,
                    anchor: UnitPoint(x: 0.5, y: originalAnchorsFeet(back: back) ? HGSSBattleSpriteStore.footRow(image) / image.size.height : 0.5))
                .rotationEffect(.degrees(originalRotation(back: back)), anchor: originalRotationAnchor(back: back, width: width, height: height))
                .opacity(originalOpacity(back: back))
                .position(x: HGSSBattleLayout.pixel(x + CGFloat(entrySample(back: back).x * 2)), y: HGSSBattleLayout.pixel(baseline - HGSSBattleSpriteStore.footRow(image) * 2 + height / 2 + CGFloat(entrySample(back: back).y * 2)))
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
                Text(PokemonDisplayName.name(of: pokemon)).font(HGSS.font(14)).lineLimit(1).frame(width: 144, height: 20)
            }
            .frame(width: 144, height: 116)
            .position(x: HGSSBattleLayout.pixel(x), y: HGSSBattleLayout.pixel(baseline - 58))
            .accessibilityLabel(back ? L10n.t("{pokemon}, 뒷모습 이미지 없음", ["pokemon": PokemonDisplayName.name(of: pokemon)])
                                        : L10n.t("{pokemon}, 정면 이미지 없음", ["pokemon": PokemonDisplayName.name(of: pokemon)]))
        }
    }

    private var originalEffectSource: CGPoint {
        let playerActs = frame.originalPlayerActs ?? (frame.target != "player")
        return playerActs ? playerPoint : opponentPoint
    }

    var ghostCommands: [HGSSSpritePlaneCompositor.Command] {
        let assetBundle = bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle
        let playerActs = frame.originalPlayerActs ?? true
        let actor = playerActs ? frame.player : frame.opponent
        let point = playerActs ? playerPoint : opponentPoint
        let baseline = playerActs ? HGSSBattleLayout.playerBaseline : HGSSBattleLayout.opponentBaseline
        guard let ghosts = frame.originalVisuals?.ghosts,
              let source = HGSSBattleSpriteStore.image(name: actor.battleAppearanceName, back: playerActs, shiny: actor.isShiny, bundle: assetBundle) else { return [] }
        return ghosts.compactMap { ghost in
            guard ghost.blendAlphaA != nil || ghost.opacity > 0 else { return nil }
            var image = ghost.paletteTone.map { HGSSSpritePalette.tone(source, tone: $0) } ?? source
            let light = brightness(for: 16)
            if light != 0 { image = HGSSSpritePalette.image(image, tint: light > 0 ? 32767 : 0, amount: abs(light)) }
            let w = image.size.width * 2, h = image.size.height * 2
            let foot = HGSSBattleSpriteStore.footRow(image) * 2
            let center: CGPoint
            let anchorY: CGFloat
            if ghost.usesNativeFootCorrection, let distance = actorFootDistanceDS,
               let body = HGSSPokemonPictureMetadata.bodyCenter(pokemon: actor, back: playerActs, bundle: assetBundle) {
                let delta = Int(floor(2 * distance * (1 - (ghost.footScale ?? ghost.scale.height)) + 0.5)) / 2
                center = CGPoint(x: point.x + ghost.offset.x,
                                 y: body.y + CGFloat(delta * 2) + ghost.offset.y)
                anchorY = 0
            } else {
                center = CGPoint(x: point.x + ghost.offset.x, y: baseline - foot + h / 2 + ghost.offset.y)
                anchorY = foot - h / 2
            }
            func corner(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: center.x + x * ghost.scale.width, y: center.y + (y - anchorY) * ghost.scale.height + anchorY)
            }
            return .init(image: image, corners: [corner(-w / 2, -h / 2), corner(w / 2, -h / 2),
                corner(w / 2, h / 2), corner(-w / 2, h / 2)], alphaA: ghost.blendAlphaA ?? 16, alphaB: ghost.blendAlphaB ?? 0,
                doubleSizeAffine: ghost.usesNativeFootCorrection ? .init(center: center, scale: ghost.scale.height) : nil)
        }
    }

    private func entrySample(back: Bool) -> HGSSPokemonEntry.Sample {
        let pokemon = back ? frame.player : frame.opponent
        guard pokemon.battleSubstitute != true else { return .init() }
        return HGSSPokemonEntry.sample(pokemon: pokemon, back: back,
            tick: back ? frame.playerEntryTick : frame.opponentEntryTick, bundle: spriteBundle)
    }

    private func originalRotation(back: Bool) -> Double {
        let actor = frame.originalPlayerActs ?? true
        return ((back == actor ? frame.originalVisuals?.actorRotation : frame.originalVisuals?.targetRotation) ?? 0) + entrySample(back: back).rotation
    }
    private func originalRotationAnchor(back: Bool, width: CGFloat, height: CGFloat) -> UnitPoint {
        let actor = frame.originalPlayerActs ?? true
        let pivot = (back == actor ? frame.originalVisuals?.actorPivot : frame.originalVisuals?.targetPivot) ?? .zero
        return UnitPoint(x: 0.5 + (pivot.x + CGFloat(entrySample(back: back).pivotX * 2)) / width, y: 0.5 + pivot.y / height)
    }

    private func originalAnchorsFeet(back: Bool) -> Bool {
        if (back ? frame.playerEntryTick : frame.opponentEntryTick) != nil { return false }
        if !back, frame.capture != nil { return false }
        if frame.pokemonTransition?.isPlayer == back { return false }
        let actor = frame.originalPlayerActs ?? (frame.target != "player")
        return (back == actor ? frame.originalVisuals?.actorAnchorsFeet : frame.originalVisuals?.targetAnchorsFeet) ?? true
    }

    private func originalOpacity(back: Bool) -> Double {
        let actor = frame.originalPlayerActs ?? (frame.target != "player")
        let vanished = (back ? frame.player : frame.opponent).battleVanished == true
        // Func_HideBattler only shows the attacker, so the other side stays hidden through its animation.
        if vanished, back != actor || frame.originalVisuals == nil { return 0 }
        return (back == actor ? frame.originalVisuals?.actorOpacity : frame.originalVisuals?.targetOpacity) ?? 1
    }

    private func originalScale(back: Bool) -> CGSize {
        let playerActs = frame.originalPlayerActs ?? (frame.target != "player")
        let scale = (back == playerActs ? frame.originalVisuals?.actorScale : frame.originalVisuals?.targetScale) ?? CGSize(width: 1, height: 1)
        let captureScale = back ? 1 : frame.capture?.opponentScale ?? 1
        let transitionScale = frame.pokemonTransition?.isPlayer == back ? frame.pokemonTransition!.scale : 1
        let entry = entrySample(back: back)
        return CGSize(width: scale.width * captureScale * transitionScale * entry.scaleX,
            height: scale.height * captureScale * transitionScale * entry.scaleY)
    }

    private func originalTint(back: Bool) -> HGSSMoveTaskVisuals.Tint? {
        let entry = entrySample(back: back)
        if entry.tint > 0 { return .init(rgb555: entry.color, amount: Double(entry.tint) / 16) }
        if let transition = frame.pokemonTransition, transition.isPlayer == back, transition.tint > 0 {
            return .init(rgb555: transition.tintRGB555 ?? (transition.kind == .recall ? 31 : 32767), amount: transition.tint)
        }
        if !back, frame.opponentDarkness > 0 { return .init(rgb555: 0, amount: frame.opponentDarkness) }
        if !back, let capture = frame.capture, capture.whiteTint > 0 { return .init(rgb555: 32767, amount: capture.whiteTint) }
        let playerActs = frame.originalPlayerActs ?? (frame.target != "player")
        return back == playerActs ? frame.originalVisuals?.actorTint : frame.originalVisuals?.targetTint
    }

    private func tintColor(_ tint: HGSSMoveTaskVisuals.Tint) -> Color {
        Color(red: Double(tint.rgb555 & 31) / 31,
            green: Double((tint.rgb555 >> 5) & 31) / 31,
            blue: Double((tint.rgb555 >> 10) & 31) / 31)
    }

    private var screenBrightness: Double {
        guard let tick = frame.originalFrame, let receipt = nativeReceipt,
              let event = receipt.script.backgrounds.last(where: { $0.opcode == 85 && $0.frame <= tick }),
              let argument = event.arguments.first else { return 0 }
        // On the tick a palette transition finishes its fade-out, before the new tilemap is shown,
        // the capture holds one brightness step fewer and catches up on the next tick (move 224).
        let late = receipt.script.backgrounds.last(where: { $0.opcode == 16 && $0.frame <= tick })
            .flatMap { transition in HGSSMoveBackgrounds.timing(transition, phase: 2).map { transition.frame + $0 - 2 - event.frame } }
        return HGSSMoveScreenTracks.brightness85(argument: argument, at: tick - event.frame, lateStepFrame: late)?.whiteAmount ?? 0
    }

    private func cloneCommands(behindParticles: Bool?, objectWindowOnly: Bool = false, tick: Int? = nil) -> [HGSSSpritePlaneCompositor.Command] {
        let assetBundle = bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle
        guard let receipt = nativeReceipt else { return [] }
        let tick = tick ?? frame.originalFrame ?? 0
        guard HGSSMoveCloneTracks.isDrawn(tasks: receipt.script.tasks, at: tick) else { return [] }
        let context = cloneContext(receipt, at: tick, bundle: assetBundle)
        let samples = HGSSMoveCloneTracks.sample(events: receipt.script.clones, at: tick, context: context,
            poseAtFrame: { cloneContext(receipt, at: $0, bundle: assetBundle) }).samples
            .filter { clone in clone.visible && clone.objectWindow == objectWindowOnly && behindParticles.map { (clone.bgPriority > 1) == $0 } ?? true }
            .sorted { $0.drawPriority == $1.drawPriority ? $0.slot > $1.slot : $0.drawPriority > $1.drawPriority }
        return samples.compactMap { clone in
            guard var image = clonePictureImage(clone, receipt: receipt) else { return nil }
            if let tone = clone.paletteTone { image = HGSSSpritePalette.tone(image, tone: tone) }
            if let tint = clone.tintRGB555 { image = HGSSSpritePalette.image(image, tint: tint, amount: clone.tintAmount) }
            let light = brightness(for: 16)
            if light != 0 { image = HGSSSpritePalette.image(image, tint: light > 0 ? 32767 : 0, amount: abs(light)) }
            let w = image.size.width, h = image.size.height
            func point(_ x: CGFloat,_ y: CGFloat) -> CGPoint {
                CGPoint(x:clone.center.x + clone.pivot.x + (x - clone.pivot.x) * clone.scale.width,
                    y:clone.center.y + clone.pivot.y + (y - clone.pivot.y) * clone.scale.height)
            }
            return .init(image: image, corners: [point(-w,-h),point(w,-h),point(w,h),point(-w,h)],
                alphaA: clone.blendAlphaA ?? 16, alphaB: clone.blendAlphaB ?? 0, mosaicSize: clone.mosaicSize, bgPriority: clone.bgPriority, firstLine: clone.firstLine,
                doubleSizeAffine: clone.scale != CGSize(width: 1, height: 1) && clone.mosaicSize == nil
                    ? .init(center: clone.center, scale: clone.scale.width, scaleY: clone.scale.height, pivot: clone.pivot) : nil)
        }
    }

    /// OBJ mosaic state carried into this frame: every displayed frame since the first task 69 is run
    /// through the reference core's latch (two display frames per main tick).
    var mosaicLatch: HGSSSpritePlaneCompositor.MosaicLatch? {
        guard let receipt = nativeReceipt, let tick = frame.originalFrame else { return nil }
        let mosaics = receipt.script.tasks.filter { !$0.sprite && $0.id == 69 }
        guard let start = mosaics.map(\.frame).min(), start < tick else { return nil }
        // Ticks advance one at a time, so carry on from the last latch instead of replaying from `start`
        // (that replay grew with every tick: Transform reached 35 ms a frame). The key holds everything
        // the clone commands read; any change replays from the start as before.
        let key = MosaicKey(moveID: frame.originalMoveID, animationID: frame.originalBattleAnimationID,
            variant: frame.originalAnimationVariant, playerActs: frame.originalPlayerActs, player: frame.player,
            opponent: frame.opponent, light: brightness(for: 16), bundle: spriteBundle.bundlePath, start: start)
        var latch = HGSSSpritePlaneCompositor.MosaicLatch()
        var from = start
        if let last = Self.lastMosaic, last.key == key, last.tick <= tick { latch = last.latch; from = last.tick }
        defer { Self.lastMosaic = (key, tick, latch) }
        for time in from..<tick {
            guard let task = mosaics.last(where: { $0.frame <= time }),
                  let sample = HGSSMoveMosaicTracks.sample(taskID: 69, args: task.arguments, at: time - task.frame + 1) else { continue }
            let commands = cloneCommands(behindParticles: nil, tick: time)
            for _ in 0..<Self.mosaicDisplayFramesPerTick {
                HGSSSpritePlaneCompositor.advanceMosaic(&latch, commands: commands,
                    size: CGSize(width: sample.width, height: sample.height))
            }
        }
        return latch
    }
    static let mosaicDisplayFramesPerTick = 2
    struct MosaicKey: Equatable {
        let moveID: Int?, animationID: Int?, variant: Int?, playerActs: Bool?
        let player: GamePokemon, opponent: GamePokemon
        let light: Double, bundle: String, start: Int
    }
    @MainActor private static var lastMosaic: (key: MosaicKey, tick: Int, latch: HGSSSpritePlaneCompositor.MosaicLatch)?

    /// Opcode58 copies the current Pokepic header and original species palette.
    /// Resolve pushes at creation time, so later restore/push operations do not
    /// change an already-copied OBJ (Transform's second mosaic is target artwork).
    func clonePictureImage(_ clone: HGSSMoveCloneTracks.Sample, receipt: HGSSOriginalMovePlayback) -> NSImage? {
        let choice: HGSSMovePictureTracks.Choice
        if clone.source == .actor {
            choice = HGSSMovePictureTracks.frame(events: receipt.script.pictures, at: clone.snapshotFrame,
                actorIsPlayer: receipt.actorIsPlayer, targetIsActor: receipt.targetIsActor).actor
        } else {
            choice = .init(source: .target, back: clone.snapshotPose.back)
        }
        return pictureImage(choice, receipt: receipt)
    }

    func cloneContext(_ receipt: HGSSOriginalMovePlayback, at tick: Int, bundle: Bundle) -> HGSSMoveCloneTracks.Context {
        let visual = receipt.visualFrame(at: tick)
        func pose(player: Bool, offset: CGPoint, opacity: Double) -> HGSSMoveCloneTracks.Pose {
            var pokemon = player ? frame.player : frame.opponent
            if frame.originalMoveID == 144, player == receipt.actorIsPlayer,
               HGSSMovePictureTracks.frame(events:receipt.script.pictures,at:tick,
                    actorIsPlayer:receipt.actorIsPlayer,targetIsActor:receipt.targetIsActor).actor.source == .actor {
                let name = pokemon.battlePreviousAppearanceName, gender = pokemon.battlePreviousAppearanceGender
                pokemon.battleSpeciesName = name; pokemon.battleGender = gender
            }
            let image = HGSSBattleSpriteStore.image(name: pokemon.battleAppearanceName, back: player, shiny: pokemon.isShiny, tick: 0, bundle: bundle)
            let point = player ? playerPoint : opponentPoint
            let baseline = player ? HGSSBattleLayout.playerBaseline : HGSSBattleLayout.opponentBaseline
            let y = HGSSPokemonPictureMetadata.bodyCenter(pokemon: pokemon, back: player, bundle: bundle)?.y
                ?? image.map { baseline - HGSSBattleSpriteStore.footRow($0) * 2 + $0.size.height } ?? point.y
            return .init(center: CGPoint(x: point.x + offset.x, y: y + offset.y), back: player, visible: opacity > 0,
                footDistanceDS: HGSSPokemonPictureMetadata.footDistance(pokemon: pokemon, back: player, bundle: bundle),
                shadowHeightDS: HGSSPokemonPictureMetadata.shadowHeight(pokemon: pokemon, back: player, bundle: bundle))
        }
        let actor = pose(player: receipt.actorIsPlayer, offset: visual.actorOffset, opacity: visual.actorOpacity)
        let target = receipt.targetIsActor ? actor : pose(player: !receipt.actorIsPlayer, offset: visual.targetOffset, opacity: visual.targetOpacity)
        let targetPokemon = receipt.targetIsActor ? (receipt.actorIsPlayer ? frame.player : frame.opponent) : (receipt.actorIsPlayer ? frame.opponent : frame.player)
        let targetFacing = KantoSpecies.species(named:targetPokemon.battleAppearanceName).flatMap {
            HGSSPokemonPictureMetadata.loadCached(bundle:bundle)?.record(speciesID:$0.dexNumber)?
                .spriteYOffset(back:receipt.actorIsPlayer,female:targetPokemon.battleAppearanceGender == .female)
        }
        return .init(actorIsPlayer: receipt.actorIsPlayer, actor: actor, target: target, targetIsActor: receipt.targetIsActor,targetActorFacingYOffsetDS:targetFacing)
    }

    @ViewBuilder private var effects: some View {
        let assetBundle = bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle
        if let moveID = frame.originalMoveID ?? frame.originalBattleAnimationID.map({ _ in 0 }),
           nativeReceipt != nil {
            let playerActs = frame.originalPlayerActs ?? (frame.target != "player")
            HGSSOriginalParticleOverlay(progress: frame.effectProgress, source: originalEffectSource,
                target: playerActs ? opponentPoint : playerPoint, reducedMotion: !frame.weatherMotion,
                moveID: moveID, actorIsPlayer: playerActs, animationVariant: frame.originalAnimationVariant, tick: frame.originalFrame, bundle: assetBundle, drawsSprites: false,
                pokepics: usesNativePokepics ? nativePokepicCommands : [],
                actorFootDistanceDS: actorFootDistanceDS, targetFootDistanceDS: targetFootDistanceDS, movePower: nativeMovePower, actorPicturePoint: actorPicturePoint, targetPicturePoint: targetPicturePoint, actorShadowHeightDS: actorShadowHeightDS, targetShadowHeightDS: targetShadowHeightDS, bg0WindowMask: bg0WindowMask, bg0UnblendedMask: bg0UnblendedMask, bg0UnblendedObjectMask: bg0UnblendedObjectMask, bg0Underlay: bg0Underlay, bg0Brightness: Int((brightness(for: 1) * 16).rounded()), originalPlayback: nativeReceipt)
        } else {
            ZStack(alignment: .topLeading) {
                // An Image layer keeps nearest-neighbour sampling when the shell scales the screen down; a Canvas
                // layer is resampled linearly and blurs the Pokémon (user report 2026-12-03).
                if usesNativePokepics, let image = HGSSParticleCompositor.render(samples: [], programs: [:],
                    projection: { _ in .init() }, pokepics: nativePokepicCommands, bundle: assetBundle) {
                    Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                fallbackEffects
            }
        }
    }

    @ViewBuilder private var fallbackEffects: some View {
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
            HGSSResourceSprite(name: ball.hgssSpriteName, size: HGSS.Metrics.itemIcon)
                .position(x: floor(x / 2) * 2 + shake, y: floor(y / 2) * 2)
                .allowsHitTesting(false)
        }
    }
}

/// BLDY applies to OBJ pixels without whitening the3D BG0 layer underneath.
private struct HGSSPlaneBrightness: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View {
        content.overlay { if amount != 0 { (amount > 0 ? Color.white : Color.black).opacity(abs(amount)).mask(content).allowsHitTesting(false) } }
    }
}

private extension HGSSBattleScene {
    var spriteBundle: Bundle { bundle.bundleURL == Bundle.main.bundleURL ? environmentBundle : bundle }
    var actorFootDistanceDS: Double? {
        let player = frame.originalPlayerActs ?? true
        return HGSSPokemonPictureMetadata.footDistance(pokemon: player ? frame.player : frame.opponent, back: player, bundle: spriteBundle)
    }
    var targetFootDistanceDS: Double? {
        let player = !(frame.originalPlayerActs ?? true)
        return HGSSPokemonPictureMetadata.footDistance(pokemon: player ? frame.player : frame.opponent, back: player, bundle: spriteBundle)
    }
    var actorPicturePoint: CGPoint? {
        let player = frame.originalPlayerActs ?? true
        return HGSSPokemonPictureMetadata.picturePoint(pokemon: player ? frame.player : frame.opponent, back: player, bundle: spriteBundle)
    }
    var targetPicturePoint: CGPoint? {
        let player = !(frame.originalPlayerActs ?? true)
        return HGSSPokemonPictureMetadata.picturePoint(pokemon: player ? frame.player : frame.opponent, back: player, bundle: spriteBundle)
    }
    var actorShadowHeightDS: Int? {
        let player = frame.originalPlayerActs ?? true
        return HGSSPokemonPictureMetadata.shadowHeight(pokemon: player ? frame.player : frame.opponent, back: player, bundle: spriteBundle)
    }
    var targetShadowHeightDS: Int? {
        let player = !(frame.originalPlayerActs ?? true)
        return HGSSPokemonPictureMetadata.shadowHeight(pokemon: player ? frame.player : frame.opponent, back: player, bundle: spriteBundle)
    }
    var nativeMovePower: Int? {
        let actor = (frame.originalPlayerActs ?? true) ? frame.player : frame.opponent
        return frame.originalMovePower ?? actor.moves.first(where: { $0.moveId == frame.originalMoveID })?.power
    }
    var nativeReceipt: HGSSOriginalMovePlayback? {
        (frame.originalMoveID ?? frame.originalBattleAnimationID.map { _ in 0 }).flatMap { HGSSOriginalMovePlayback.cached(moveID: $0,
            battleAnimationID: frame.originalBattleAnimationID, actorIsPlayer: frame.originalPlayerActs ?? true, animationVariant: frame.originalAnimationVariant,
            actorFootDistanceDS: actorFootDistanceDS, targetFootDistanceDS: targetFootDistanceDS, movePower: nativeMovePower, actorPicturePoint: actorPicturePoint, targetPicturePoint: targetPicturePoint, actorShadowHeightDS: actorShadowHeightDS, targetShadowHeightDS: targetShadowHeightDS, actorDex: KantoSpecies.species(named:(frame.originalPlayerActs == false ? frame.opponent : frame.player).battleAppearanceName)?.dexNumber, targetDex: KantoSpecies.species(named:(frame.originalPlayerActs == false ? frame.player : frame.opponent).battleAppearanceName)?.dexNumber, bundle: spriteBundle) }
    }
    func brightness(for planes: Int) -> Double {
        if let visual = frame.originalVisuals, visual.screenBrightnessPlanes != 0 {
            return visual.screenBrightnessPlanes & planes != 0 ? visual.screenBrightness / 16 : 0
        }
        return planes & 0x3c != 0 ? screenBrightness : 0
    }
    func paletteFade(bank:Int) -> HGSSMovePaletteTracks.Sample? {
        frame.originalVisuals?.backgroundPaletteFades.last { $0.affects(bank:bank) }
    }
    func backgroundPalette(_ source:NSImage,bank:Int) -> NSImage {
        var image = source
        if bank < 8 && frame.originalVisuals?.backgroundPaletteGrayscale == true { image = HGSSSpritePalette.grayscale(image) }
        if let fade = paletteFade(bank:bank) { image = HGSSSpritePalette.image(image,tint:fade.rgb555,amount:Double(fade.amount) / 16) }
        return image
    }
    internal var normalBackgroundImage: NSImage? {
        let offset = frame.originalVisuals?.backgroundOffset ?? .zero
        if offset != .zero, let texture = HGSSBattleBackdrop.texture(bundle:spriteBundle, resource:battlefieldResource) {
            return HGSSNativeBackgroundSampler.sample(image:backgroundPalette(texture,bank:0),scrollDS:CGPoint(x:offset.x / 2,y:offset.y / 2))
        }
        if frame.introPlatforms != nil, let intro = HGSSBattleBackdrop.introBackground(bundle:spriteBundle, resource:battlefieldResource) {
            return backgroundPalette(intro,bank:0)
        }
        return HGSSBattleBackdrop.backgroundImage(bundle:spriteBundle, resource:battlefieldResource).map { backgroundPalette($0,bank:0) }
    }
    /// Texels outside the BG3 artwork show the backdrop, colour 0 of the faded background palette.
    var backdropColor: Color {
        guard let fade = paletteFade(bank:0) else { return .black }
        let value = HGSSSpritePalette.blend(0,with:fade.rgb555,coefficient:fade.amount)
        // The capture's display levels: RGB565 with the six-bit green replicating its top bit (moves 434 and 465).
        let channels = [0, 5, 10].map { Double(HGSSSpritePalette.display((value >> $0) & 31, green: $0 == 5)) / 255 }
        return Color(.sRGB,red:channels[0],green:channels[1],blue:channels[2])
    }
    /// BG2, BG3 and the backdrop under the master brightness, resolved in five-bit levels.
    @ViewBuilder var backgroundPixels: some View {
        if let image = backgroundPixelsImage {
            Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
        } else { backgroundLayers }
    }
    private var backgroundPixelsImage: NSImage? {
        memo("backgroundPixels") {
            let coefficient = Int((brightness(for: 4 | 8 | 32) * 16).rounded())
            // A native background palette fade is base + ((end − base) × c >> 4) on five-bit colours (move 148 capture).
            let tint = frame.originalVisuals?.backgroundTint.flatMap { $0.amount > 0 ? $0 : nil }
            guard coefficient != 0 || tint != nil, let image = raster(backgroundLayers) else { return nil }
            let faded = tint.map { HGSSSpritePalette.fade(image, to: $0.rgb555, coefficient: Int(($0.amount * 16).rounded())) } ?? image
            return HGSSSpritePalette.brightness(faded, coefficient: coefficient)
        }
    }
    var backgroundLayers: some View {
        ZStack(alignment: .topLeading) {
            backdropColor.frame(width:512,height:384)
            if let image = normalBackgroundImage {
                Image(nsImage:image).resizable().interpolation(.none).frame(width:512,height:384)
            } else { HGSSBattleBackdrop(bundle:spriteBundle, resource:battlefieldResource) }
            if let platforms = frame.introPlatforms {
                HGSSBattleIntroPlatforms(bundle:spriteBundle, resource:battlefieldResource, opponentX:platforms.opponent, playerX:platforms.player)
            }
            sourceBackground
        }
        .frame(width: 512, height: 384)
    }
    var backgroundStage: some View {
        backgroundPixels
    }
    @ViewBuilder var backgroundWithSprites: some View {
        if let image = backgroundWithSpritesImage {
            Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
        } else { backgroundStage }
    }
    private var backgroundWithSpritesImage: NSImage? {
        memo("backgroundWithSprites") { nativeBackgroundImage ?? compose(backgroundStage, behindActor: true) }
    }
    var usesNativePokepics: Bool {
        displayImage(frame.player, back: true, tick: frame.spriteTick, bundle: spriteBundle) != nil
            && displayImage(frame.opponent, back: false, tick: frame.spriteTick, bundle: spriteBundle) != nil
    }
    internal var nativePokepicCommands: [HGSSParticleCompositor.PokepicCommand] {
        guard usesNativePokepics, leaderFrame?.pokemonVisible != false else { return [] }
        var commands: [HGSSParticleCompositor.PokepicCommand] = []
        let receipt = nativeReceipt
        let tick = frame.originalFrame ?? 0
        let integerActorPose = receipt?.script.tasks.contains {
            let usesIntegerPose = $0.sprite ? [7, 12, 13].contains($0.id) : [5, 6, 13, 14, 19, 31, 53].contains($0.id)
            return usesIntegerPose && $0.frame <= tick && tick < $0.frame + $0.duration
        } ?? false
        // Every Pokepic rotation goes through FX_SinIdx/FX_CosIdx (4096-entry table, index
        // rotZ >> 4) about (xCenter + xPivot, yCenter + yPivot); the shadow height moves
        // only the quad. Tasks 4 and 25 pick the actor or the target picture.
        func nativeRotationPose(actorSide: Bool) -> Bool {
            receipt?.script.tasks.contains { task in
                guard !task.sprite, task.frame <= tick, tick < task.frame + task.duration else { return false }
                if task.id == 4 {
                    let selector = task.arguments.indices.contains(3) ? task.arguments[3] : 0
                    return (selector != 0 && selector != 2) == actorSide
                }
                if task.id == 25 { return ((task.arguments.first ?? 0) == 0) == actorSide }
                return actorSide && (task.id == 9 || (task.id == 27 && task.arguments.first == 0))
            } ?? false
        }
        let affineSelectors = receipt?.script.tasks.reduce(into: 0) { selectors, task in
            if !task.sprite, task.id == 42, task.frame <= tick, tick < task.frame + task.duration {
                selectors |= task.arguments.first ?? 0
            }
        } ?? 0
        let hidesShadow = frame.originalMoveID.map { HGSSMovePresentationFlags.hidesShadow(moveID: $0, bundle: spriteBundle) } ?? false
        // Native71 (2B898) sets POKEPIC_SHADOW_YADJ_REQ on the actor from its first callback until it
        // finishes, so that shadow follows the picture's row changes (move 289 variant 1 capture).
        let actorShadowFollowsY = receipt?.script.tasks.contains { task in
            !task.sprite && task.id == 71 && task.frame + HGSSMoveSnatchTracks.firstCallbackDelay <= tick
                && tick < task.frame + task.duration
        } ?? false
        // Native PokepicManager slot order: player0 then opponent1.
        for back in [true, false] {
            let pokemon = back ? frame.player : frame.opponent
            guard var image = displayImage(pokemon, back: back, tick: frame.spriteTick, bundle: spriteBundle) else { continue }
            // Measured before the tint: it keeps the alpha, but its new image would miss the foot row cache.
            let foot = HGSSBattleSpriteStore.footRow(image) * 2
            if let tint = originalTint(back: back) { image = HGSSSpritePalette.image(image, tint: tint.rgb555, amount: tint.amount) }
            // A Pokepic palette fade blends the picture's shadow palette with the same colour.
            func faded(_ shadow: NSImage) -> NSImage {
                originalTint(back: back).map { HGSSSpritePalette.image(shadow, tint: $0.rgb555, amount: $0.amount) } ?? shadow
            }
            let opacity = originalOpacity(back: back) * (back ? frame.playerOpacity : frame.opponentOpacity)
            let alpha = min(31, max(0, Int((opacity * 31).rounded())))
            guard alpha > 0 else { continue }
            let width = max(2, floor(image.size.width) * 2), height = max(2, floor(image.size.height) * 2)
            let x = (back ? playerPoint.x + frame.playerX : opponentPoint.x + frame.opponentX)
            let baseline = back ? HGSSBattleLayout.playerBaseline + frame.playerY : HGSSBattleLayout.opponentBaseline + frame.opponentY
            // The substitute doll carries its own picture offsets (back 16, front 24, no
            // shadow height), measured on the reference capture.
            let doll = displaysSubstitute(pokemon, back: back)
            let sourceY = doll ? CGFloat(back ? 256 : 148)
                : HGSSPokemonPictureMetadata.bodyCenter(pokemon: pokemon, back: back, bundle: spriteBundle)?.y ?? (baseline - (back ? frame.playerY : frame.opponentY) - foot + height / 2)
            let entry = entrySample(back: back)
            let center = CGPoint(x: HGSSBattleLayout.pixel(x + CGFloat(entry.x * 2)),
                y: sourceY + (back ? frame.playerY : frame.opponentY) + CGFloat(entry.y * 2))
            let actor = frame.originalPlayerActs ?? true
            let crop = back == actor ? frame.originalVisuals?.actorCrop : frame.originalVisuals?.targetCrop
            let scale = crop == nil ? originalScale(back: back) : CGSize(width:1,height:1)
            let scaleY = crop == nil && originalAnchorsFeet(back: back) ? foot - height / 2 : 0
            let rotation = originalRotation(back: back)
            let angle = rotation * .pi / 180
            let nativeRotation = nativeRotationPose(actorSide: back == actor)
            let angleIndex = Int((rotation * 65536 / 360).rounded())
            let sine = nativeRotation ? HGSSParticleSimulation.sine(angleIndex) / 4096 : sin(angle)
            let cosine = nativeRotation ? HGSSParticleSimulation.cosine(angleIndex) / 4096 : cos(angle)
            let sourcePivot = (back == actor ? frame.originalVisuals?.actorPivot : frame.originalVisuals?.targetPivot) ?? .zero
            let shadow = nativeRotation && !back ? (back == actor ? actorShadowHeightDS : targetShadowHeightDS) ?? 0 : 0
            let pivot = CGPoint(x: sourcePivot.x + CGFloat(entrySample(back: back).pivotX * 2), y: sourcePivot.y + CGFloat(shadow * 2))
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                let sx = x * scale.width, sy = (y - scaleY) * scale.height + scaleY
                let dx = sx - pivot.x, dy = sy - pivot.y
                return CGPoint(x: center.x + pivot.x + dx * cosine - dy * sine,
                    y: center.y + pivot.y + dx * sine + dy * cosine)
            }
            var rect = CGRect(x: 0, y: 0, width: width / 2, height: height / 2)
            if let crop {
                rect = crop.intersection(rect)
                guard !rect.isNull, rect.width > 0, rect.height > 0,
                      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                      let clipped = cg.cropping(to: rect) else { continue }
                image = NSImage(cgImage: clipped, size: rect.size)
            }
            let x0 = -width / 2 + rect.minX * 2, y0 = -height / 2 + rect.minY * 2
            let selfTarget = receipt?.targetIsActor == true
            let selectedByAffine = back == actor ? affineSelectors & 2 != 0 || (selfTarget && affineSelectors & 8 != 0)
                : !selfTarget && affineSelectors & 8 != 0
            // PokepicManager_DrawAll always submits an integer quad: (80 * affine) >> 8
            // wide and tall, starting at centre - size / 2.
            let integerQuad = crop == nil && angle == 0
                && (scaleY == 0 || selectedByAffine || (back == actor && integerActorPose))
            let corners: [CGPoint]
            if integerQuad {
                let w = Int(rect.width * scale.width), h = Int(rect.height * scale.height)
                let left = center.x - Double(w / 2) * 2, top = center.y - Double(h / 2) * 2
                let right = left + Double(w) * 2, bottom = top + Double(h) * 2
                corners = [.init(x: left, y: top), .init(x: right, y: top),
                           .init(x: right, y: bottom), .init(x: left, y: bottom)]
            } else {
                corners = [point(x0, y0), point(x0 + rect.width * 2, y0),
                           point(x0 + rect.width * 2, y0 + rect.height * 2), point(x0, y0 + rect.height * 2)]
            }
            commands.append(.init(image: image, corners: corners,
                z: (back == actor ? frame.originalVisuals?.actorZ : frame.originalVisuals?.targetZ) ?? (back ? -512 : -640),
                polygonID: back ? 0 : 1, alpha: alpha, atlasOrigin: back ? (0, 0) : (0, 80)))
            // ov12_022612A4 leaves back-picture shadow.palSlot=0. Only front
            // pictures receive the source species shadow palette/size/alignment.
            if doll {
                // Its small shadow stays on the ground while the picture moves vertically.
                if !back, crop == nil, !hidesShadow, let shadow = HGSSPokepicShadowAtlas.image(size: 1, bundle: spriteBundle) {
                    let shadowY = sourceY + 24
                    commands.append(.init(image: faded(shadow), corners: [.init(x: center.x - 64, y: shadowY - 16),
                        .init(x: center.x + 64, y: shadowY - 16), .init(x: center.x + 64, y: shadowY + 16),
                        .init(x: center.x - 64, y: shadowY + 16)], z: -1000, polygonID: 1, alpha: alpha))
                }
            } else if !back, crop == nil, !hidesShadow, let species = KantoSpecies.species(named: pokemon.battleAppearanceName),
               let record = HGSSPokemonPictureMetadata.loadCached(bundle: spriteBundle)?.record(speciesID: species.dexNumber),
               let size = record.shadowSize, let yOffset = record.spriteYOffset(back: false, female: pokemon.gender == .female),
               let shadow = HGSSPokepicShadowAtlas.image(size: size, bundle: spriteBundle) {
                let shadowX = center.x + CGFloat(record.shadowXOffset * 2)
                // The battle controller clears the shadow's Y-follow and affine requests once
                // the picture has entered, so it stays on the ground at 64x16 and only tracks X.
                let followedY = actorShadowFollowsY && back == actor ? frame.opponentY : 0
                let shadowY = sourceY + followedY + CGFloat((entry.y + 36 - yOffset + record.shadowHeight) * 2)
                let w: CGFloat = 128, h: CGFloat = 32
                commands.append(.init(image: faded(shadow), corners: [.init(x: shadowX - w / 2, y: shadowY - h / 2),
                    .init(x: shadowX + w / 2, y: shadowY - h / 2), .init(x: shadowX + w / 2, y: shadowY + h / 2),
                    .init(x: shadowX - w / 2, y: shadowY + h / 2)], z: -1000, polygonID: 1, alpha: alpha))
            }
        }
        return commands
    }
    var actorStage: some View {
        ZStack(alignment: .topLeading) {
            backgroundWithSprites
            if !usesNativePokepics {
            Ellipse().fill(Color.black.opacity(0.18)).frame(width: 92, height: 16)
                .position(x: opponentPoint.x + frame.opponentX, y: HGSSBattleLayout.opponentBaseline - 2).opacity(frame.opponentOpacity)
            Ellipse().fill(Color.black.opacity(0.22)).frame(width: 132, height: 22)
                .position(x: playerPoint.x + frame.playerX, y: HGSSBattleLayout.playerBaseline - 4).opacity(frame.playerOpacity)
            pokemon(frame.opponent, back: false, x: opponentPoint.x + frame.opponentX, baseline: HGSSBattleLayout.opponentBaseline + frame.opponentY)
                .opacity(leaderFrame?.pokemonVisible == false ? 0 : frame.opponentOpacity).modifier(HGSSPlaneBrightness(amount: brightness(for: 1)))
            pokemon(frame.player, back: true, x: playerPoint.x + frame.playerX, baseline: HGSSBattleLayout.playerBaseline + frame.playerY)
                .opacity(leaderFrame?.pokemonVisible == false ? 0 : frame.playerOpacity).modifier(HGSSPlaneBrightness(amount: brightness(for: 1)))
            }
            if let trainer = frame.playerTrainer {
                HGSSTrainerBackSprite(pose: trainer, bundle: spriteBundle).modifier(HGSSPlaneBrightness(amount: brightness(for: 1)))
            }
            if let leader = frame.opponentTrainer,
               let cells = HGSSGymLeaderArtwork.load(bundle: spriteBundle)?.leaders[leader.gymId]?.front.cells, leader.cell < cells.count {
                HGSSArtworkCell(cell: cells[leader.cell], x: leader.x, y: leader.y, bundle: spriteBundle)
                    .modifier(HGSSPlaneBrightness(amount: brightness(for: 1)))
            }
            // The native BG0 plane applies its brightness in five-bit levels itself.
            effects.modifier(HGSSPlaneBrightness(amount: nativeReceipt != nil && (frame.originalMoveID != nil || frame.originalBattleAnimationID != nil) ? 0 : brightness(for: 1)))
            statStageOverlay
        }.frame(width: 512, height: 384)
    }
    @ViewBuilder private var statStageOverlay: some View {
        if let stage = frame.statStage {
            let pokemon = stage.isPlayer ? frame.player : frame.opponent
            if let picture = displayImage(pokemon, back: stage.isPlayer, tick: 0, bundle: spriteBundle),
               let center = HGSSPokemonPictureMetadata.bodyCenter(pokemon: pokemon, back: stage.isPlayer, bundle: spriteBundle),
               let image = HGSSStatStageEffects.image(direction: stage.direction, picture: picture,
                    center: center, at: stage.frame, bundle: spriteBundle) {
                Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
            }
        }
    }

    @ViewBuilder var composedStage: some View {
        if let image = memo("composedStage", { compose(actorStage, behindActor: false) }) {
            Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
        } else { actorStage }
    }
    /// `view` is built only when there is something to compose: callers draw it themselves on nil.
    func compose<V: View>(_ view: @autoclosure () -> V, behindActor: Bool) -> NSImage? {
        let sprites = spriteCommands(behindActor: behindActor), clones = cloneCommands(behindParticles: behindActor)
        let commands = behindActor ? sprites + clones : ghostCommands + clones + sprites
        let frontBG = behindActor ? nil : nativeBG2Layer.flatMap { $0.front ? $0 : nil }
        guard !commands.isEmpty || frontBG != nil else { return nil }
        guard var base = raster(view()) else { return nil }
        if let frontBG { base = merge(frontBG, over: base) ?? base }
        guard !commands.isEmpty else { return base }
        return HGSSSpritePlaneCompositor.render(base: base, commands: commands,
            occludingCommands: (behindActor ? ghostCommands + cloneCommands(behindParticles: false) + spriteCommands(behindActor: false) : []) + objectLayerOccluders,
            mosaicLatch: mosaicLatch)
    }
    func spriteCommands(behindActor: Bool) -> [HGSSSpritePlaneCompositor.Command] {
        guard let receipt = nativeReceipt, let catalog = receipt.spriteCatalog else { return [] }
        // The OBJ transfer reaches the display one main tick after the background palette.
        let tick = (frame.originalFrame ?? 0) - (frame.weatherMotion ? 1 : 0)
        guard tick >= 0 else { return [] }
        var result: [HGSSSpritePlaneCompositor.Command] = []
        for task in receipt.script.tasks where task.sprite {
            guard let resource = catalog.resource(for: task.spriteResources) else { continue }
            // These tasks delete their sprite before the frame's OAM is built, so it is gone on the
            // tick the task ends instead of one tick later (move 81, 226, 265, 269, 306 and 337 captures).
            if [1, 13, 19, 22, 25].contains(task.id), let life = HGSSMoveSpriteTracks.duration(for: task, animationDuration: resource.duration(), sequenceDuration: { resource.duration(sequence: $0) }),
               (frame.originalFrame ?? 0) - task.frame >= life { continue }
            let points = receipt.spritePoints(taskID:task.id)
            var samples = HGSSMoveSpriteTracks.samples(for: task, at: tick, actor: points.actor, target: points.target,
                attackerIsPlayer: receipt.actorIsPlayer, animationDuration: resource.duration(), sequenceDuration: { resource.duration(sequence: $0) },
                seed: task.id == 23 ? HGSSMoveSpriteTracks.capturedIngrainSeed : 0, siblings: receipt.script.tasks)
            if task.id == -1,
               let native = receipt.script.tasks.last(where: { !$0.sprite && $0.id == 49 && $0.frame >= task.frame && $0.frame <= tick }),
               let pose = HGSSMoveAssetNativeTasks.frames(task: native, at: tick, attackerIsPlayer: receipt.actorIsPlayer).first(where: { $0.slot == task.spriteSlot }) {
                samples = pose.visible ? [.init(position: pose.position, sequence: pose.sequence, tick: pose.animationTick,
                    scaleX: pose.scale.width, scaleY: pose.scale.height, behindActor: pose.bgPriorityOffset != nil,
                    blendAlphaA: pose.alphaA, blendAlphaB: pose.alphaB)] : []
            }
            // Lower OAM slots win ties. The compositor takes back-to-front commands.
            if [1, 2, 5, 12, 20, 21].contains(task.id) { samples.reverse() }
            // Ingrain roots: the y+0 pair covers the y+4 pair on the player side and the reverse on
            // the opponent side (move 275 captures).
            if task.id == 23, samples.count == 4 {
                samples = (receipt.actorIsPlayer ? [3, 1, 2, 0] : [0, 2, 3, 1]).map { samples[$0] }
            }
            for sample in samples where sample.behindActor == behindActor {
                guard let cell = resource.frame(at: sample.tick, sequence: sample.sequence) else { continue }
                // Native task 49 scales its water column, so each OBJ samples its own tiles, including the
                // column a lower-index OBJ covers in the composed cell image (move 57 and 330 captures).
                let waterColumn = task.id == -1 && cell.width == 190
                guard let original = waterColumn ? catalog.objectSheet(for: cell, bundle: spriteBundle) : catalog.image(for: cell, bundle: spriteBundle) else { continue }
                var image = sample.tintRGB555.map { HGSSSpritePalette.image(original, tint: $0, amount: sample.tintAmount) } ?? original
                let light = brightness(for: 16)
                if light != 0 { image = HGSSSpritePalette.image(image, tint: light > 0 ? 32767 : 0, amount: abs(light)) }
                let angle = sample.rotation * .pi / 180
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    let dx = (x - sample.pivot.x) * sample.scaleX, dy = (y - sample.pivot.y) * sample.scaleY
                    return CGPoint(x: sample.position.x + sample.pivot.x + dx * cos(angle) - dy * sin(angle),
                        y: sample.position.y + sample.pivot.y + dx * sin(angle) + dy * cos(angle))
                }
                let x = CGFloat(cell.originX * 2), y = CGFloat(cell.originY * 2), w = CGFloat(cell.width * 2), h = CGFloat(cell.height * 2)
                let a = sample.blendAlphaA ?? Int((sample.opacity * 16).rounded()), b = sample.blendAlphaB ?? 16 - a
                let exactAffine = [4, 10, 17, 26].contains(task.id) && (sample.rotation != 0 || sample.scaleX != 1)
                // Sprite task 7's face cells (a/0/2/4): two 64x64 eye OBJs, plus a mouth OBJ in the 99-row cell.
                let faceObjects = [(x: 64, y: 0, width: 64, height: 64, rows: 0..<(cell.height > 64 ? 46 : 64)),
                    (x: 0, y: 0, width: 64, height: 64, rows: 0..<(cell.height > 64 ? 46 : 64))]
                    + (cell.height > 64 ? [(x: 32, y: 35, width: 64, height: 64, rows: 46..<99)] : [])
                let affine: HGSSSpritePlaneCompositor.DoubleSizeAffine? = task.id == 7 && cell.width == 128
                    ? .init(center: sample.position, scale: sample.scaleX, cellOrigin: (x: -cell.originX, y: -cell.originY), objects: faceObjects,
                        flippedObjects: [0])
                    : waterColumn
                    // Native task 49's water column: three 64x64 double-size OBJs about the cell origin.
                    ? .init(center: sample.position, scale: sample.scaleX, scaleY: sample.scaleY,
                        cellOrigin: (x: -cell.originX, y: -cell.originY),
                        objects: [0, 63, 126].map { (x: $0, y: 0, width: 64, height: 64, rows: 0..<64) },
                        textureColumns: [0, 64, 128])
                    : [1, 5, 11, 21].contains(task.id)
                    ? .init(center: sample.position, scale: sample.scaleX, scaleY: sample.scaleY)
                    : exactAffine ? .init(center: sample.position, scale: sample.scaleX,
                        rotation: Int((sample.rotation * 65536 / 360).rounded()), pivot: sample.pivot,
                        objectOffset: CGPoint(x: x + w / 2, y: y + h / 2)) : nil
                result.append(.init(image: image, corners: [point(x, y), point(x + w, y), point(x + w, y + h), point(x, y + h)],
                    alphaA: a, alphaB: b, doubleSizeAffine: affine))
            }
        }
        return result
    }
    func renderBackgroundSample(_ input: HGSSMoveBackgrounds.Sample,base:NSImage,raster:[CGPoint]?) -> NSImage? {
        var sample = input
        let offset = frame.originalVisuals?.backgroundOffset ?? .zero
        // The move 69 capture shows no task 68 shake on the axis the scroll task is writing.
        if !sample.scrollWritesX { sample.scroll.x += offset.x }
        if !sample.scrollWritesY { sample.scroll.y += offset.y }
        func fade(for resource: HGSSMoveBackgrounds.Resource?) -> HGSSMovePaletteTracks.Sample? {
            let fade = paletteFade(bank: resource == nil ? 0 : 9)
            if resource != nil, sample.paletteCycleActive, fade?.yieldsToPaletteCycle == true { return nil }
            return fade
        }
        return HGSSMoveBackgroundCompositor.render(sample:sample,base:base,bundle:spriteBundle,raster:raster,
            foregroundFade:fade(for: sample.resource),underlayFade:fade(for: sample.underlayResource),
            foregroundGrayscale:sample.resource == nil && frame.originalVisuals?.backgroundPaletteGrayscale == true,
            underlayGrayscale:sample.underlayResource == nil && frame.originalVisuals?.backgroundPaletteGrayscale == true)
    }
    /// The scroll step of the tick before a sprite-system load (opcode 56) is not displayed: the
    /// capture repeats the previous scroll there and catches up on the next tick (moves 413 and 461).
    func backgroundSample(_ receipt: HGSSOriginalMovePlayback, _ catalog: HGSSMoveBackgrounds) -> HGSSMoveBackgrounds.Sample? {
        let tick = frame.originalFrame ?? 0
        func sample(at tick: Int) -> HGSSMoveBackgrounds.Sample? {
            catalog.sample(events: receipt.script.backgrounds, at: tick, actorIsPlayer: receipt.actorIsPlayer, targetIsActor: receipt.targetIsActor)
        }
        guard var result = sample(at: tick) else { return nil }
        if tick > 0, receipt.script.clones.contains(where: { $0.opcode == 56 && $0.frame == tick + 1 }), let previous = sample(at: tick - 1) {
            result.scroll = previous.scroll
        }
        return result
    }
    @ViewBuilder var sourceBackground: some View {
        if let receipt = nativeReceipt, let catalog = receipt.backgroundCatalog, let base = HGSSBattleBackdrop.mapImage(bundle:spriteBundle, resource:battlefieldResource),
           let sample = backgroundSample(receipt, catalog) {
            let raster = receipt.script.tasks.last(where: { $0.id == 76 && $0.frame <= (frame.originalFrame ?? 0) })
                .flatMap { HGSSMoveRasterTracks.sample(taskID: $0.id, args: $0.arguments, at: (frame.originalFrame ?? 0) - $0.frame)?.offsets }
            if let image = renderBackgroundSample(sample,base:base,raster:raster) {
                Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
            }
        } else if let receipt = nativeReceipt, let base = HGSSBattleBackdrop.mapImage(bundle:spriteBundle, resource:battlefieldResource),
                  let task = receipt.script.tasks.last(where: { $0.id == 76 && $0.frame <= (frame.originalFrame ?? 0) }),
                  let raster = HGSSMoveRasterTracks.sample(taskID: 76, args: task.arguments, at: (frame.originalFrame ?? 0) - task.frame), raster.active,
                  let image = HGSSMoveBackgroundCompositor.render(sample: .init(resource: nil, variant: 0, tint: 0, tintAmount: 0, scroll: .zero), base: base, bundle: spriteBundle, raster: raster.offsets) {
            Image(nsImage: image).resizable().interpolation(.none).frame(width: 512, height: 384)
        }
    }
    struct BG2Layer {
        let image: NSImage
        let a: Int
        let b: Int
        var front = false
        var priority = 1
    }
    func activeTask(_ id: Int) -> HGSSMoveScript.TaskEvent? {
        guard let receipt = nativeReceipt else { return nil }
        let tick = frame.originalFrame ?? 0
        return receipt.script.tasks.last { !$0.sprite && $0.id == id && $0.frame <= tick && tick < $0.frame + $0.duration }
    }
    var objectWindowSample: HGSSMoveObjectWindowTracks.Sample? {
        guard let receipt = nativeReceipt else { return nil }
        let tick = frame.originalFrame ?? 0
        return receipt.script.tasks.last { !$0.sprite && (80...83).contains($0.id) && $0.frame <= tick && tick < $0.frame + $0.duration }
            .flatMap { HGSSMoveObjectWindowTracks.sample(taskID:$0.id,args:$0.arguments,at:tick - $0.frame) }
    }
    var hyperVoiceSample: HGSSMoveHyperVoiceTracks.Sample? {
        activeTask(55).flatMap { HGSSMoveHyperVoiceTracks.sample(taskID:55,at:(frame.originalFrame ?? 0) - $0.frame) }
    }
    var superpowerSample: HGSSMoveSuperpowerTracks.Frame? {
        activeTask(56).flatMap { HGSSMoveSuperpowerTracks.frame(at:(frame.originalFrame ?? 0) - $0.frame) }
    }
    var hasObjectWindow: Bool {
        objectWindowSample?.windowEnabled == true || hyperVoiceSample?.windowEnabled == true || superpowerSample?.windowEnabled == true
    }
    var objectWindowMask: NSImage? {
        guard hasObjectWindow else { return nil }
        return HGSSSpritePlaneCompositor.objectWindowMask(commands:cloneCommands(behindParticles:true,objectWindowOnly:true) + cloneCommands(behindParticles:false,objectWindowOnly:true))
    }
    var bg0WindowMask: NSImage? { objectWindowSample?.windowEnabled == true ? objectWindowMask : nil }
    /// The 2D screen beneath BG0. Only valid while the Pokémon are drawn inside the BG0 plane.
    var bg0Underlay: NSImage? {
        guard usesNativePokepics else { return nil }
        return backgroundWithSpritesImage ?? memo("backgroundStage") { raster(backgroundStage) }
    }
    /// The Surf and Muddy Water BG2 wave and the Acid Armor BG2 picture: BG0 pixels over them are not blended.
    var bg0UnblendedMask: NSImage? {
        guard activeTask(44) != nil || activeTask(45) != nil || activeTask(12) != nil, let layer = nativeBG2Layer, !layer.front else { return nil }
        return layer.image
    }
    /// Pokémon-copy OBJs beneath BG0 are not a second blend target, so a translucent BG0 pixel
    /// replaces them instead of blending (move 325 capture).
    var bg0UnblendedObjectMask: NSImage? {
        HGSSSpritePlaneCompositor.objectWindowMask(commands: cloneCommands(behindParticles: true))
    }
    var objectLayerOccluders: [HGSSSpritePlaneCompositor.Command] {
        var masks: [NSImage] = []
        if superpowerSample?.windowEnabled == true, let mask = objectWindowMask { masks.append(mask) }
        if let task = activeTask(75), let window = HGSSMoveDarkVoidTracks.sample(args:task.arguments,at:(frame.originalFrame ?? 0) - task.frame,originalCenter:.zero), window.windowEnabled {
            masks.append(HGSSNativeBackgroundSampler.rectangleMask(left:Int(window.windowDS.minX),right:Int(window.windowDS.maxX),top:Int(window.windowDS.minY),bottom:Int(window.windowDS.maxY)))
        }
        return masks.map { .init(image:$0,corners:[.zero,CGPoint(x:512,y:0),CGPoint(x:512,y:384),CGPoint(x:0,y:384)],alphaA:16,alphaB:0) }
    }
    var irisSample: HGSSMoveIrisTracks.Sample? {
        activeTask(41).flatMap { HGSSMoveIrisTracks.sample(taskID:41,at:(frame.originalFrame ?? 0) - $0.frame) }
    }
    var nightmareSample: HGSSMoveNightmareTracks.Sample? {
        guard let task = activeTask(79), let point = nativeReceipt?.targetPicturePoint, let height = targetShadowHeightDS else { return nil }
        return HGSSMoveNightmareTracks.sample(taskID:79,at:(frame.originalFrame ?? 0) - task.frame,
            targetCenterDS:CGPoint(x:point.x / 2,y:point.y / 2 - CGFloat(height)))
    }
    /// DS-resolution (256×192) raster of a 512×384 view. AppKit's display cache, not ImageRenderer:
    /// on macOS 14 ImageRenderer resampled NSImage pixels even at 1:1 and softened the background.
    internal func raster<V: View>(_ view: V) -> NSImage? {
        let host = NSHostingView(rootView:view.environment(\.colorScheme,.light))
        host.frame = NSRect(x:0,y:0,width:512,height:384); host.layoutSubtreeIfNeeded()
        guard let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:256,pixelsHigh:192,bitsPerSample:8,samplesPerPixel:4,
            hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else { return nil }
        rep.size = NSSize(width:512,height:384)
        host.cacheDisplay(in:host.bounds,to:rep)
        let image = NSImage(size:NSSize(width:512,height:384)); image.addRepresentation(rep)
        return image
    }
    func merge(_ layer: BG2Layer, over base: NSImage) -> NSImage? {
        HGSSSpritePlaneCompositor.render(base:base,commands:[.init(image:layer.image,
            corners:[.zero,CGPoint(x:512,y:0),CGPoint(x:512,y:384),CGPoint(x:0,y:384)],alphaA:layer.a,alphaB:layer.b)])
    }
    var nativeBackgroundImage: NSImage? { memo("nativeBackground") { makeNativeBackgroundImage() } }
    private func makeNativeBackgroundImage() -> NSImage? {
        guard let layer = nativeBG2Layer ?? (irisSample != nil || hasObjectWindow ? raster(Color.clear.frame(width:512,height:384)).map { BG2Layer(image:$0,a:0,b:16) } : nil),
              var base = raster(backgroundPixels) else { return nil }
        let black = raster(Color.black.frame(width:512,height:384))
        if let iris = irisSample {
            let amount = Double(iris.paletteAmount) / 16
            if iris.paletteAmount > 0 { base = HGSSSpritePalette.image(base,tint:32767,amount:amount) }
            if iris.windowEnabled, let black {
                let mask = HGSSNativeBackgroundSampler.rectangleMask(left:iris.left,right:iris.right,top:iris.top,bottom:iris.bottom)
                // WIN0 hides BG3 outside the rectangle, exposing the same faded palette's backdrop.
                let backdrop = HGSSSpritePalette.image(black,tint:32767,amount:amount)
                if let clipped = HGSSSpritePlaneCompositor.applyWindowMask(image:base,mask:mask,inside:true) {
                    base = HGSSSpritePlaneCompositor.overlay(clipped,over:backdrop) ?? base
                }
            }
        }
        if let mask = objectWindowMask, let black,
           let clipped = HGSSSpritePlaneCompositor.applyWindowMask(image:base,mask:mask,inside:false) { base = HGSSSpritePlaneCompositor.overlay(clipped,over:black) ?? base }
        if !layer.front && layer.priority >= 3 { base = merge(layer,over:base) ?? base }
        if !layer.front && layer.priority == 2 { base = merge(layer,over:base) ?? base }
        let behind = spriteCommands(behindActor:true) + cloneCommands(behindParticles:true)
        if !behind.isEmpty { base = HGSSSpritePlaneCompositor.render(base:base,commands:behind,
            occludingCommands:ghostCommands + cloneCommands(behindParticles:false) + spriteCommands(behindActor:false) + objectLayerOccluders,
            mosaicLatch:mosaicLatch) ?? base }
        if !layer.front && layer.priority <= 1 { base = merge(layer,over:base) ?? base }
        return base
    }
    var bg2ScrollDS: CGPoint {
        let offset = frame.originalVisuals?.bg2Offset ?? .zero
        return CGPoint(x:offset.x / 2,y:offset.y / 2)
    }
    func bg2Scroll(_ point:CGPoint) -> CGPoint { CGPoint(x:point.x + bg2ScrollDS.x,y:point.y + bg2ScrollDS.y) }
    var nativeBG2Layer: BG2Layer? {
        guard let receipt = nativeReceipt else { return nil }
        let tick = frame.originalFrame ?? 0
        if let window = objectWindowSample, window.backgroundVisible,
           let original = HGSSNativeWindowArtworkStore.image(group:String(window.artworkGroup),bundle:spriteBundle),
           let sampled = HGSSNativeBackgroundSampler.sample(image:backgroundPalette(original,bank:8),scrollDS:bg2Scroll(window.scrollDS)),
           let mask = objectWindowMask,
           let clipped = HGSSSpritePlaneCompositor.applyWindowMask(image:sampled,mask:mask,inside:true) {
            return BG2Layer(image:clipped,a:window.alphaA ?? 16,b:window.alphaB ?? 0)
        }
        if let voice = hyperVoiceSample, voice.windowEnabled, let texture = HGSSBattleBackdrop.texture(bundle:spriteBundle, resource:battlefieldResource),
           let sampled = HGSSNativeBackgroundSampler.sample(image:backgroundPalette(texture,bank:0),scrollDS:bg2ScrollDS,rowOffsetsDS:voice.scanlineXDS.map { CGPoint(x:$0,y:0) }),
           let mask = objectWindowMask, let clipped = HGSSSpritePlaneCompositor.applyWindowMask(image:sampled,mask:mask,inside:true) {
            return BG2Layer(image:clipped,a:16,b:0,priority:voice.backgroundPriority)
        }
        if let power = superpowerSample, power.windowEnabled, let texture = HGSSBattleBackdrop.texture(bundle:spriteBundle, resource:battlefieldResource),
           let sampled = HGSSNativeBackgroundSampler.sample(image:backgroundPalette(texture,bank:0),scrollDS:bg2ScrollDS),
           let mask = objectWindowMask, let clipped = HGSSSpritePlaneCompositor.applyWindowMask(image:sampled,mask:mask,inside:true) {
            return BG2Layer(image:clipped,a:16,b:0,priority:power.backgroundPriority)
        }
        if let task = activeTask(45), let water = HGSSMoveMuddyWaterTracks.sample(taskID:45,args:task.arguments,at:tick - task.frame,attackerIsPlayer:receipt.actorIsPlayer), water.backgroundVisible,
           let original = HGSSNativeWindowArtworkStore.image(group:"muddy-water-\(water.artworkVariant)",bundle:spriteBundle),
           let sampled = HGSSNativeBackgroundSampler.sample(image:backgroundPalette(original,bank:9),scrollDS:bg2Scroll(water.scrollDS)) {
            return BG2Layer(image:sampled,a:water.alphaA,b:water.alphaB)
        }
        if let task = activeTask(44), let surf = HGSSMoveSurfTracks.sample(taskID:44,args:task.arguments,at:tick - task.frame,attackerIsPlayer:receipt.actorIsPlayer), surf.backgroundVisible,
           let original = HGSSNativeWindowArtworkStore.image(group:"surf-\(surf.artworkVariant)",bundle:spriteBundle),
           let sampled = HGSSNativeBackgroundSampler.sample(image:backgroundPalette(original,bank:9),scrollDS:bg2Scroll(surf.scrollDS)) {
            return BG2Layer(image:sampled,a:surf.alphaA,b:surf.alphaB)
        }
        if let task = activeTask(12), tick - task.frame < 67,
           let height = actorShadowHeightDS,
           let state = HGSSMoveAcidArmorTracks.frame(at:tick - task.frame,actorPicturePoint:CGPoint(x:receipt.actorPicturePoint.x - bg2ScrollDS.x * 2,y:receipt.actorPicturePoint.y - bg2ScrollDS.y * 2),shadowHeightDS:height,attackerIsPlayer:receipt.actorIsPlayer),
           let original = pictureImage(.init(source:.actor,back:receipt.actorIsPlayer),receipt:receipt),
           let sampled = HGSSMoveAcidArmorRenderer.render(image:backgroundPalette(original,bank:8),frame:state) {
            return BG2Layer(image:sampled,a:state.blendAlphaA,b:state.blendAlphaB)
        }
        guard let copy = pictureFrame?.copy, let image = pictureImage(copy.choice,receipt:receipt) else { return nil }
        let player = copy.actor ? receipt.actorIsPlayer : !receipt.actorIsPlayer
        let pokemon = player ? frame.player : frame.opponent
        guard var center = HGSSPokemonPictureMetadata.bodyCenter(pokemon:pokemon,back:player,bundle:spriteBundle) else { return nil }
        let pose = receipt.visualFrame(at:copy.positionFrame), offset = copy.actor ? pose.actorOffset : pose.targetOffset
        center.x += offset.x; center.y += offset.y
        let spite = activeTask(20).flatMap { HGSSMoveSpiteTracks.sample(taskID:20,at:tick - $0.frame,targetCenterDS:CGPoint(x:receipt.targetPicturePoint.x / 2,y:receipt.targetPicturePoint.y / 2 - CGFloat(targetShadowHeightDS ?? 0))) }
        let sensory = activeTask(37).flatMap { HGSSMoveExtrasensoryTracks.sample(taskID:37,at:tick - $0.frame,targetCenterDS:CGPoint(x:receipt.targetPicturePoint.x / 2,y:receipt.targetPicturePoint.y / 2 - CGFloat(targetShadowHeightDS ?? 0))) }
        if spite?.completed == true || sensory?.completed == true { return nil }
        let rows = (spite?.scanlineXDS ?? sensory?.scanlineXDS).map { $0.map { CGPoint(x:$0,y:0) } }
        guard var sampled = HGSSNativeBackgroundSampler.picture(image:backgroundPalette(image,bank:8),originDS:CGPoint(x:center.x / 2 - 40 - bg2ScrollDS.x,y:center.y / 2 - 40 - bg2ScrollDS.y),rowOffsetsDS:rows) else { return nil }
        if let nightmare = nightmareSample, nightmare.windowEnabled {
            let mask = HGSSNativeBackgroundSampler.rectangleMask(left:nightmare.windowLeft,right:nightmare.windowRight,top:nightmare.windowTop,bottom:nightmare.windowBottom)
            sampled = HGSSSpritePlaneCompositor.applyWindowMask(image:sampled,mask:mask,inside:true) ?? sampled
        }
        return BG2Layer(image:sampled,a:spite?.alphaA ?? 16,b:spite?.alphaB ?? 0,front:spite != nil)
    }
    var pictureFrame: HGSSMovePictureTracks.Frame? {
        nativeReceipt.map { HGSSMovePictureTracks.frame(events: $0.script.pictures, at: frame.originalFrame ?? 0,
            actorIsPlayer: $0.actorIsPlayer, targetIsActor: $0.targetIsActor) }
    }
    func pictureImage(_ choice: HGSSMovePictureTracks.Choice, receipt: HGSSOriginalMovePlayback, tick: Int = 0) -> NSImage? {
        if choice.source == .substitute {
            let name = choice.back ? "substitute-back" : "substitute-front"
            return HGSSBattleSpriteStore.picture(named: name, bundle: spriteBundle)
        }
        let actor = receipt.actorIsPlayer ? frame.player : frame.opponent
        let target = receipt.targetIsActor ? actor : (receipt.actorIsPlayer ? frame.opponent : frame.player)
        if choice.source == .target, !receipt.targetIsActor, target.battleSubstitute == true {
            return HGSSBattleSpriteStore.picture(named:choice.back ? "substitute-back" : "substitute-front",bundle:spriteBundle)
        }
        // Local move receipts contain committed post-action Pokémon. Transform's
        // actor choice before opcode68 must still show its captured pre-form art.
        let actorName = frame.originalMoveID == 144 ? actor.battlePreviousAppearanceName : actor.battleAppearanceName
        return HGSSBattleSpriteStore.image(name: choice.source == .actor ? actorName : target.battleAppearanceName, back: choice.back,
            shiny: (choice.source == .actor ? actor : target).isShiny, tick: tick, bundle: spriteBundle)
    }
    private func displaysSubstitute(_ pokemon: GamePokemon, back: Bool) -> Bool {
        guard let receipt = nativeReceipt, back == receipt.actorIsPlayer, let choice = pictureFrame?.actor else {
            return pokemon.battleSubstitute == true
        }
        if choice.source == .substitute { return true }
        let actor = receipt.actorIsPlayer ? frame.player : frame.opponent
        let target = receipt.targetIsActor ? actor : (receipt.actorIsPlayer ? frame.opponent : frame.player)
        return choice.source == .target && !receipt.targetIsActor && target.battleSubstitute == true
    }
    internal func displayImage(_ pokemon: GamePokemon, back: Bool, tick: Int, bundle: Bundle) -> NSImage? {
        if let receipt = nativeReceipt, back == receipt.actorIsPlayer, let state = pictureFrame {
            return pictureImage(state.actor, receipt: receipt, tick: tick)
        }
        if pokemon.battleSubstitute == true {
            return HGSSBattleSpriteStore.picture(named:back ? "substitute-back" : "substitute-front",bundle:bundle)
        }
        return HGSSPokemonEntry.image(pokemon: pokemon, back: back,
            tick: back ? frame.playerEntryTick : frame.opponentEntryTick, bundle: bundle)
            ?? HGSSBattleSpriteStore.image(name: pokemon.battleAppearanceName, back: back, shiny: pokemon.isShiny, tick: 0, bundle: bundle)
            ?? (back ? nil : sprite(pokemon.battleAppearanceName))
    }

}

@MainActor
private enum HGSSPokepicShadowAtlas {
    private static let cache: NSCache<NSString, NSImage> = {
        let value = NSCache<NSString, NSImage>(); value.countLimit = 12; return value
    }()
    static func image(size: Int, bundle: Bundle) -> NSImage? {
        guard (1...3).contains(size) else { return nil }
        let key = "\(bundle.bundlePath):\(size)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let sheet = HGSSBattleSpriteStore.picture(named: "shadow", bundle: bundle),
              let cg = sheet.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let crop = cg.cropping(to: CGRect(x: 0, y: (size - 1) * 16, width: 64, height: 16)) else { return nil }
        let result = NSImage(cgImage: crop, size: CGSize(width: 64, height: 16))
        cache.setObject(result, forKey: key)
        return result
    }
}
