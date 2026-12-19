import AppKit
import PetDomain
import SwiftUI

extension PetView {
    /// The saved active Pokémon, except during a defeat's pages (`LocalBattleDialoguePresentation.desktopPokemon`).
    var desktopPokemon: GamePokemon? { LocalBattleDialoguePresentation.desktopPokemon(store.game.active, in: battleSteps) }

    var petSurface: some View {
        let hasPokemon = store.game.active != nil
        let surface = PetSurfaceMetrics.size(hasPokemon: hasPokemon, mini: usesMiniPet)
        let scaled = PetSurfaceMetrics.size(hasPokemon: hasPokemon, scale: petScale, mini: usesMiniPet)
        return ZStack(alignment: .center) {
            if let pet = desktopPokemon {
                desktopPet(pet, zoom: scaled.width / surface.width)
            } else {
                StarterInvitationView()
                    .onAppear {
                        onTopContentInsetChange(0)
                        onBottomContentInsetChange(0)
                        onWalkingBoundsChange(nil)
                    }
            }
        }
        .frame(width: surface.width, height: surface.height)
        .scaleEffect(scaled.width / surface.width, anchor: .topLeading)
        .frame(width: scaled.width, height: scaled.height, alignment: .topLeading)
        .contentShape(Rectangle())

        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(petAccessibilityLabel)
        .accessibilityAction { toggleStatusByUser() }
        .onChange(of: allowsPetWalking, initial: true) { _, enabled in onWalkingEnabledChange(enabled) }
        .onChange(of: store.isAgentActive, initial: true) { _, active in onRoamingActivityChange(active) }
        .contextMenu {
            if hasPokemon {
                // The toggles read the @AppStorage values so the menu redraws; pressing one goes through
                // performPetMenu like settings and the menu bar (spec 2026-12-17-pet-menu-discoverability).
                ForEach(Array(zip(PetMenuItem.toggles, [!allowsPetWalking, usesMiniPet, showsPetName, showsPetExperience])), id: \.0) { item, on in
                    Toggle(item.title, isOn: Binding(get: { on }, set: { _ in performPetMenu(item, from: .pet) }))
                }
                Divider()
                // ⌘+/⌘−/⌘0 zoom the game panel instead (spec 2026-12-14-browser-like-panel-resize).
                Button(PetMenuItem.larger.title) { performPetMenu(.larger, from: .pet) }
                    .disabled(petScale >= PetDisplayPreferences.petScaleRange.upperBound)
                Button(PetMenuItem.smaller.title) { performPetMenu(.smaller, from: .pet) }
                    .disabled(petScale <= PetDisplayPreferences.petScaleRange.lowerBound)
                Divider()
            }
            Button(PetMenuItem.quit.title) { performPetMenu(.quit, from: .pet) }
        }
        .onReceive(NotificationCenter.default.publisher(for: PetMenuCommand.notification)) { note in
            if let item = PetMenuCommand.item(in: note) { performPetMenu(item, from: .menuBar) }
        }
        .onReceive(NotificationCenter.default.publisher(for: PetMenuCommand.openPanelNotification)) { _ in
            if !showsStatus { toggleStatusByUser() }
        }
        .gesture(
            DragGesture(minimumDistance: 5)
                .exclusively(before: TapGesture().onEnded { toggleStatusByUser() })
        )
        .pixelGamePanel(isPresented: $showsStatus, dualScreen: panelIsDualScreen,
                        keepsWaitingPanelOpen: store.online == nil && destination == .battle && !showsMainMenu && !showsConnectionPanel
                            && !updateState.visible && !updateState.blocksGameplay && versionNoticeLines.isEmpty && evolutionPlayback == nil) {
            Group {
                if updateState.visible || updateState.blocksGameplay {
                    HGSSAppUpdateView(state: updateState, onInstall: onInstallUpdate, onRetry: { onCheckUpdates(true) },
                                      onLater: onDismissUpdate, onCancel: onCancelUpdate, onOpenInstalled: onOpenInstalledApp)
                } else if !versionNoticeLines.isEmpty, !usesBattleCanvas {
                    HGSSVersionNoticeView(version: HGSSVersionNoticeView.currentVersion, lines: versionNoticeLines) {
                        lastSeenAppVersion = HGSSVersionNoticeView.currentVersion
                        versionNoticeLines = []
                    }
                } else if showsConnectionPanel {
                    connectionPanel
                } else if store.savedAdventureUnreadable, store.game.pokemon.isEmpty {
                    unreadableSavePanel
                } else if destination == .party, !showsMainMenu, store.game.pokemon.isEmpty, !startsNewAdventure {
                    adventureEntry
                } else if destination == .party, !showsMainMenu, let pokemon = store.firstPokemonGuide {
                    firstPokemonGuide(pokemon)
                } else if let region = redRewardRegion {
                    redRewardScreen(region)
                } else {
                    statusContent
                        .disabled(store.gameCommandInFlight || (store.online?.accountOperationInFlight == true))
                }
            }
            .frame(width: 512, height: panelIsDualScreen ? 768 : 384)
            .panelModal(isPresented: pokemonBeingNamed != nil) { namingOverlay }
            // Rebuild the panel in the new language; navigation state above this view is kept.
            .id(LanguagePreference(storedValue: languagePreference).resolved())
        }
    }

    /// The one answer to "is the panel two DS screens tall": the panel size and the content height both read it, and
    /// any two-screen content (battle scene, PC, trade, relearner) must be gated on the flag that feeds it.
    var panelIsDualScreen: Bool {
        (usesBattleCanvas || usesStorageCanvas || usesTradeSequenceCanvas || usesRelearnerCanvas)
            && !showsConnectionPanel && !updateState.visible && !updateState.blocksGameplay
    }

    private var petAccessibilityLabel: String {
        guard let pet = desktopPokemon else { return L10n.t("가방을 열어 첫 포켓몬 고르기") }
        let displayName = PokemonDisplayName.name(of: pet)
        if let pendingRequestLabel, let pendingTrainerName {
            return [displayName, pendingTrainerName, pendingRequestLabel].joined(separator: ", ")
        }
        if showsFainted(pet) { return L10n.t("{displayName}, 기절", ["displayName": displayName]) }
        return store.isAgentActive ? L10n.t("AI와 함께 작업 중인 {displayName}", ["displayName": displayName]) : displayName
    }

    private var encounterAlert: some View {
        HGSSFieldExclamation()
            .accessibilityLabel(store.game.pendingEncounter?.trainer?.trainerClass.map { L10n.t("{name|이/가} 승부를 걸어왔어요!", ["name": $0.name]) }
                ?? L10n.t("야생 포켓몬이 나타났습니다"))
    }

    /// Game panel screens draw the battle's HGSS front sprite; the B/W `sprite` set is only the desktop pet's.
    func frontSprite(_ pokemon: GamePokemon) -> NSImage? {
        HGSSBattleSpriteStore.image(name: pokemon.name, back: false, shiny: pokemon.isShiny, bundle: environmentAssetBundle)
    }

    /// The HGSS front sprite at 2× DS pixels, as in battle. `standsOnBottom` moves the feet to the view's bottom edge.
    @ViewBuilder
    func frontSpriteView(_ pokemon: GamePokemon, standsOnBottom: Bool = false) -> some View {
        if let image = frontSprite(pokemon) {
            let width = HGSS.ds(floor(image.size.width)), height = HGSS.ds(floor(image.size.height))
            Image(nsImage: image).resizable().interpolation(.none)
                .frame(width: width, height: height)
                .offset(y: standsOnBottom ? height - HGSS.ds(HGSSBattleSpriteStore.footRow(image)) : 0)
                .accessibilityLabel(PokemonDisplayName.name(of: pokemon))
        }
    }

    /// The pet's first frame; a shiny Pokémon's comes from `PokemonSprites/<dex>-shiny.png`
    /// (`scripts/export-shiny-pet-colors.py`). A shiny mini pet uses `ShinyPetSprite.menuIcon` (`petArtwork`).
    func petSprite(_ name: String, shiny: Bool) -> NSImage? {
        (shiny ? ShinyPetSprite.image(name: name, bundle: environmentAssetBundle) : nil) ?? sprite(name)
    }

    private func spriteScale(_ name: String, width: CGFloat, height: CGFloat) -> CGFloat {
        EvolutionSpriteSizing.scale(for: name, canvas: CGSize(width: width, height: height)) {
            spriteMetrics($0) ?? sprite($0).map {
                SpriteDisplayMetrics(size: $0.size, opaquePixels: Int($0.size.width * $0.size.height))
            }
        }
    }

    /// The desktop pet's artwork with its scale and canvas fit before the zoom and pixel snapping.
    private func petArtwork(_ pet: GamePokemon) -> (icon: NSImage?, image: NSImage?, scale: CGFloat, fit: CGFloat?) {
        let shinyIcon = usesMiniPet && pet.isShiny ? ShinyPetSprite.menuIcon(name: pet.appearanceName, bundle: environmentAssetBundle) : nil
        let icon = usesMiniPet ? shinyIcon ?? menuIcon(pet.appearanceName) : nil
        let regular = petSprite(pet.appearanceName, shiny: pet.isShiny)
        let image = icon ?? regular
        let canvas = PetSurfaceMetrics.canvas(mini: usesMiniPet)
        let standardCanvas = PetSurfaceMetrics.spriteCanvas
        let standardScale = spriteScale(pet.appearanceName, width: standardCanvas.width, height: standardCanvas.height)
        let scale: CGFloat
        if let icon, let regular {
            let original = DesktopPetLayout.visibleSize(regular, canvas: standardCanvas, scale: standardScale)
            let miniature = DesktopPetLayout.visibleSize(icon, canvas: canvas, scale: 1)
            scale = DesktopPetLayout.halfSizeScale(original: original, icon: miniature)
        } else {
            scale = icon == nil ? standardScale : 1
        }
        let fit = image.flatMap { $0.size.width > 0 && $0.size.height > 0
            ? min(canvas.width / $0.size.width, canvas.height / $0.size.height) : nil }
        return (icon, image, scale, fit)
    }

    /// Screen pixels per art pixel at a pet scale, for `PetDisplayPreferences.stepPetScale`.
    var petPicture: ((Double) -> CGFloat)? {
        guard let pet = desktopPokemon else { return nil }
        let artwork = petArtwork(pet)
        guard let fit = artwork.fit else { return nil }
        let design = fit * artwork.scale, displayScale = displayScale
        return { PetPixelGrid.pixels(design, zoom: $0, displayScale: displayScale) }
    }

    /// The desktop pet's picture and its placement in the pet window at a zoom (the 크게/작게 scale).
    /// `screenPixels` is screen pixels per point of the drawn window, the display's when 0.
    private func desktopPetPlacement(_ pet: GamePokemon, zoom: CGFloat, walkingRight: Bool?, screenPixels: CGFloat = 0)
        -> (image: NSImage?, layout: DesktopPetLayout, mirrored: Bool, pixelsPerPoint: CGFloat) {
        let artwork = petArtwork(pet)
        let icon = artwork.icon, image = artwork.image
        let mirrored = DesktopPetLayout.mirrorsSprite(species: pet.name, miniIcon: icon != nil, walkingRight: walkingRight)
        var scale = artwork.scale
        // Whole screen pixels per sprite pixel after the zoom, so the art stays even and sharp.
        let pixelsPerPoint = zoom * (screenPixels > 0 ? screenPixels : displayScale)
        if let fit = artwork.fit { scale = PetPixelGrid.unit(fit * scale, pixelsPerPoint: pixelsPerPoint) / fit }
        let layout = DesktopPetLayout(mini: usesMiniPet, imageSize: image?.size ?? .zero, imageScale: scale,
            footRow: image.map(HGSSBattleSpriteStore.footRow) ?? 0,
            nameplateHeight: PetNameplate.height(showsName: showsPetName, showsExperience: showsPetExperience))
            .centringBody(at: image.flatMap { image in
                HGSSBattleSpriteStore.bodyCentreX(image).map { mirrored ? image.size.width - $0 : $0 }
            }, pixelsPerPoint: pixelsPerPoint)
        return (image, layout, mirrored, pixelsPerPoint)
    }

    /// The pet and its nameplate exactly as the pet window draws them at the current size, for the 펫 page preview:
    /// the same artwork, per-species sizing, pixel grid and window size, without the window's effects and alerts.
    /// The stage passes its own walking direction and jump while the pet is not pinned.
    func petFigure(walkingRight: Bool?, jump: PetJump?, screenPixels: CGFloat = 0) -> some View {
        let mini = usesMiniPet
        let surface = PetSurfaceMetrics.size(hasPokemon: true, mini: mini)
        let scaled = PetSurfaceMetrics.size(hasPokemon: true, scale: petScale, mini: mini)
        let zoom = scaled.width / surface.width
        return ZStack {
            if let pet = desktopPokemon {
                let placed = desktopPetPlacement(pet, zoom: zoom, walkingRight: walkingRight, screenPixels: screenPixels)
                desktopPetSprite(pet, image: placed.image, layout: placed.layout, mirrored: placed.mirrored, jump: jump)
                PetNameplate(pokemon: pet, showsName: showsPetName, showsExperience: showsPetExperience,
                             pixelsPerPoint: placed.pixelsPerPoint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .offset(y: placed.layout.nameplate.top)
            }
        }
        .frame(width: surface.width, height: surface.height)
        .scaleEffect(zoom, anchor: .topLeading)
        .frame(width: scaled.width, height: scaled.height, alignment: .topLeading)
    }

    private func desktopPet(_ pet: GamePokemon, zoom: CGFloat) -> some View {
        let placed = desktopPetPlacement(pet, zoom: zoom, walkingRight: walkingRight)
        let image = placed.image, layout = placed.layout, mirrored = placed.mirrored, pixelsPerPoint = placed.pixelsPerPoint
        let effectScale: CGFloat = usesMiniPet ? 0.5 : 1
        let effectY = PetSurfaceMetrics.alertHeadroom / 2
        let columns: [CGPoint] = image.map {
            let tops = HGSSBattleSpriteStore.columnTops($0)
            return mirrored ? DesktopPetLayout.mirrorColumns(tops, imageWidth: $0.size.width) : tops
        } ?? []
        let fainted = showsFainted(pet)
        let evolution = !fainted && pet.progression.pendingEvolution != nil && !awaitsLevelUpDialogue(pet.id)
            ? layout.evolutionAnchor(columnTops: columns) : nil
        let encounter = !fainted && evolution == nil && store.game.pendingEncounter != nil
            ? layout.encounterOrigin(columnTops: columns, bodyColumns: image.map { image -> [CGPoint] in
                let body = HGSSBattleSpriteStore.encounterBodyColumns(image)
                return mirrored ? DesktopPetLayout.mirrorColumns(body, imageWidth: image.size.width) : body
            } ?? [])
            : nil
        let walkingBounds = !showsStatus && !reduceMotion && !fainted
            ? layout.walkingBounds(columnTops: columns, zoom: zoom) : nil
        let faintBadge = fainted ? layout.faintBadge(columnTops: columns) : nil
        let faintTop = faintBadge.map { $0.center.y - HGSSStatusBadge.size.height * $0.scale / 2 }
        let topInset = layout.topContentInset(columnTops: columns, alertTop: evolution?.y ?? encounter?.y ?? faintTop, zoom: zoom)
        let bottomInset = layout.bottomContentInset(zoom: zoom)
        return ZStack {
            if showsPetCompletionEffect, !fainted {
                Circle().fill(.white.opacity(0.85))
                    .frame(width: 76, height: 76).blur(radius: 6)
                    .scaleEffect(effectScale).offset(y: effectY)
                Circle().stroke(.white, lineWidth: 4)
                    .frame(width: 60, height: 60)
                    .scaleEffect(effectScale * (completionBurst ? 1.5 : 0.4))
                    .opacity(completionBurst ? 0 : 1).offset(y: effectY)
            }
            desktopPetSprite(pet, image: image, layout: layout, mirrored: mirrored, jump: jump)
            PetNameplate(pokemon: pet, showsName: showsPetName, showsExperience: showsPetExperience, pixelsPerPoint: pixelsPerPoint,
                         heldExperience: LocalBattleDialoguePresentation.heldExperience(of: pet.id, in: store.localBattleSteps))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .offset(y: layout.nameplate.top)
            if showsPetCompletionEffect, !fainted {
                Image(systemName: "sparkles")
                    .font(.system(size: 27, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(color: .mint, radius: 4)
                    .scaleEffect(effectScale)
                    .offset(x: 32 * effectScale, y: effectY - 32 * effectScale)
            }
            if let badge = faintBadge {
                HGSSStatusBadge(status: nil, fainted: true)
                    .scaleEffect(badge.scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: badge.center.x - HGSSStatusBadge.size.width / 2, y: badge.center.y - HGSSStatusBadge.size.height / 2)
            }
            if let anchor = evolution {
                evolutionAlert
                    .scaleEffect(layout.evolutionAlertScale, anchor: .topTrailing)
                    .frame(width: anchor.x, alignment: .trailing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(y: anchor.y)
            } else if let origin = encounter {
                encounterAlert
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(x: origin.x, y: origin.y)
            }
        }
        .onChange(of: topInset, initial: true) { _, value in onTopContentInsetChange(value) }
        .onChange(of: bottomInset, initial: true) { _, value in onBottomContentInsetChange(value) }
        .onChange(of: walkingBounds, initial: true) { _, value in onWalkingBoundsChange(value) }
    }

    private func desktopPetSprite(_ pet: GamePokemon, image: NSImage?, layout: DesktopPetLayout, mirrored: Bool,
                                  jump: PetJump?) -> some View {
        let name = pet.name
        let fainted = showsFainted(pet)
        let dancing = !fainted && store.isAgentActive && !reduceMotion
        let jump = reduceMotion ? nil : jump.flatMap { Date() < $0.end ? $0 : nil }
        return TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !dancing && jump == nil)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.36) / 0.36
            let jumping = jump.map { context.date < $0.end } ?? false
            // The dance pauses in the air so the jump's own squash and stretch reads clearly.
            let bounce = dancing && !jumping ? (1 - cos(phase * 2 * .pi)) / 2 : 0
            let squash = jump?.scale(at: context.date) ?? CGSize(width: 1, height: 1)
            Group {
                if let image {
                    Image(nsImage: image)
                        .interpolation(.none).resizable().scaledToFit()
                        .frame(width: layout.canvas.width, height: layout.canvas.height)
                        .scaleEffect(layout.imageScale)
                        .scaleEffect(x: mirrored ? -1 : 1, y: 1)
                } else {
                    Text(String(name.prefix(1)))
                }
            }
            .frame(width: layout.canvas.width, height: layout.canvas.height)
            .scaleEffect(x: squash.width, y: squash.height, anchor: layout.footAnchor)
            .saturation(fainted ? 0 : 1)
            .opacity(fainted ? 0.55 : 1)
            .offset(x: layout.shift, y: layout.spriteOffset - bounce * layout.bounce)
            .rotationEffect(.degrees(bounce * (mirrored ? -DesktopPetLayout.tilt : DesktopPetLayout.tilt)))
            .transaction { $0.animation = nil }
        }
    }
}
