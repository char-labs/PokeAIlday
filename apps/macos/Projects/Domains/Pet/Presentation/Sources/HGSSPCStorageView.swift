import AppKit
import PetDomain
import SwiftUI

/// HGSS Pokémon Storage System on the dual-screen canvas (spec 2026-11-15-pc-storage, stage 1).
/// Original artwork from overlay 14 (`scripts/export-hgss-box-artwork.py`), laid out at 2× DS pixels:
/// top screen = info panel, bottom screen = wallpapered box, party tray and hand cursor.
struct HGSSPCStorageView: View {
    let game: TrainerGame
    let sprite: (String) -> NSImage?
    let menuIcon: (String) -> NSImage?
    /// Applies a storage change through the store (save first, then publish).
    let apply: ((inout TrainerGame) -> StorageRejection?) -> StorageRejection?
    let onClose: () -> Void
    /// Opens the nickname screen for a party or box Pokémon.
    var onNickname: (UUID) -> Void = { _ in }

    /// `bar` is the bottom button row (0 party, 1 exit); `close` is the open tray's button.
    enum Focus: Hashable { case slot(Int), party(Int), header, bar(Int), close }
    enum Overlay: Equatable { case menu(Int), release(Int), boxList(Int), boxMenu(Int), wallpaper(Int), rename }
    enum BoxAction: CaseIterable { case jump, wallpaper, name, cancel }
    enum Action { case move, withdraw, deposit, nickname, release, cancel }

    @State var focus = Focus.slot(0)
    @State var held: StorageLocation?
    @State var overlay: Overlay?
    @State var notice: String?
    /// HGSS shows "{X} was released." and, after a press, "Bye-bye, {X}!".
    @State var nextNotice: String?
    /// The place whose icon is shrinking away, in sixteenths of its size.
    @State private var releasing: (location: StorageLocation, sixteenths: Int)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// HGSS keeps the party tray hidden until "지닌 포켓몬"; it then rises to (168, 48) DS.
    @State var partyOpen = false
    @State private var renameText = ""
    @FocusState private var renameFocused: Bool
    @Environment(\.hgssAssetBundle) private var bundle

    private var box: Int { game.storage.currentBox }
    /// HGSS window text (palette dark gray) and the box cream.
    static let text = Color(red: 90 / 255, green: 90 / 255, blue: 107 / 255)
    static let cream = Color(red: 1, green: 247 / 255, blue: 222 / 255)

    var body: some View {
        VStack(spacing: 0) {
            topScreen.frame(width: 512, height: 384).clipped()
            bottomScreen.frame(width: 512, height: 384).clipped()
        }
        .frame(width: 512, height: 768)
        .font(HGSS.font(16))
        .foregroundStyle(Self.text)
        .gameKeyboard(priority: 20, handle: handle)
    }

    // MARK: Layout (2× DS pixels)

    /// Box slot centres = ov14_021F864C hitbox centres (DS x 24+24c, y 52+24r).
    static func slotCenter(_ slot: Int) -> CGPoint {
        CGPoint(x: 48 + 48 * (slot % PokemonStorage.columns), y: 104 + 48 * (slot / PokemonStorage.columns))
    }

    /// Party tray at DS (168, 48), flush with the bottom edge; oval centres measured from the
    /// tray art and matching the ov14_021F8630 hitboxes.
    static let trayOrigin = CGPoint(x: 336, y: 96)
    static func partyCenter(_ index: Int) -> CGPoint {
        let left = index % 2 == 0, row = index / 2
        return CGPoint(x: left ? 385 : 464, y: (left ? 137 : 153) + 64 * CGFloat(row))
    }
    static let closeCenter = CGPoint(x: 424, y: 353)
    /// Extend the cream middle by 12 DS rows while keeping the bottom edge anchored.
    static let messageY: CGFloat = 298 - HGSS.ds(12)
    static var messageFrameTop: CGFloat { messageY + 20 }

    /// The box or party place under a drag point (24 pt = half a 48 pt cell), party only while the tray is open.
    static func place(at point: CGPoint, partyOpen: Bool) -> Focus? {
        let near = { (center: CGPoint) in abs(center.x - point.x) <= 24 && abs(center.y - point.y) <= 24 }
        if partyOpen, let index = (0..<TrainerGame.maximumPokemonCount).first(where: { near(partyCenter($0)) }) {
            return .party(index)
        }
        if partyOpen, point.x >= trayOrigin.x { return nil }
        return (0..<PokemonStorage.slotsPerBox).first(where: { near(slotCenter($0)) }).map { .slot($0) }
    }
    /// Bottom row at the original "지닌 포켓몬" and "돌아간다" places (88 and 64 px wide), DS y 168..191.
    /// HGSS's middle mode button ("포켓몬 이동") is omitted: this PC has a single mode.
    static let barFrames = [CGRect(x: 4, y: 336, width: 176, height: 48),
                            CGRect(x: 380, y: 336, width: 128, height: 48)]
    static var barTitles: [String] { [L10n.t("지닌 포켓몬"), L10n.t("돌아간다")] }
    static let tabCenter = CGPoint(x: 168, y: 56)

    private func art(_ name: String) -> NSImage? {
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSBoxArtwork")
            ?? bundle.url(forResource: name, withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    @ViewBuilder private func artwork(_ name: String, width: CGFloat, height: CGFloat, fallback: Color = .clear) -> some View {
        if let image = art(name) { Image(nsImage: image).resizable().interpolation(.none).frame(width: width, height: height) }
        else { fallback.frame(width: width, height: height) }
    }

    // MARK: Top screen

    /// Sub-screen text windows from ov14_021F84B4 (8px tiles, ×16pt): title (1,0) 30×3,
    /// No. (1,5), species (8,5), gender (16,5), nickname (1,7), level (4,9), then the
    /// nature/ability/held-item label and value windows at y 11/13, 15/17, 19/21.
    private var topScreen: some View {
        ZStack(alignment: .topLeading) {
            artwork("pc-info-panel", width: 512, height: 384, fallback: HGSS.shopBlue)
            line(L10n.t("박스를 정리한다"), x: 1, y: 0.375, width: 30, height: 3)
            if let pet = focusedPokemon {
                let species = KantoSpecies.species(named: pet.name)
                let name = PokemonDisplayName.markedName(of: pet)
                line(species.map { String(format: "No.%03d", $0.dexNumber) } ?? "No.---", x: 1, y: 5, width: 6)
                line(PokemonDisplayName.name(for: pet.name), x: 8, y: 5, width: 8)
                // Gender then the original 32×16 type icons (NARC a/0/0/8; Korean ones keep the frame
                // with Hangul), right-aligned 4 DS px inside the panel's cream edge (x 211 DS).
                HStack(spacing: 4) {
                    if pet.gender != .genderless {
                        Text(pet.gender == .female ? "♀" : "♂").font(HGSS.text())
                            .foregroundStyle(pet.gender == .female ? Self.female : Self.male)
                    }
                    ForEach(pet.speciesTypes, id: \.self) { type in
                        artwork("pc-type-\(type)\(GameText.isTranslated() ? "" : "-ko")", width: 64, height: 32)
                            .accessibilityLabel(PokemonTypeName.name(for: type) ?? type)
                    }
                }
                .frame(width: 414 - 248, height: 32, alignment: .trailing)
                .offset(x: 248, y: 80)
                line(name, x: 1, y: 7, width: 8)
                HStack(alignment: .lastTextBaseline, spacing: 0) {
                    Text("Lv.").font(HGSS.text(.secondary))
                    Text("\(pet.progression.profile.level)").font(HGSS.text())
                }
                .foregroundStyle(Self.text).shadow(color: Self.textShadow, radius: 0, x: 2, y: 2)
                .frame(width: 96, height: 32, alignment: .leading).offset(x: 24, y: 144)
                // Every 80×80 front frame (all species and poses) clears the type row, the move window and
                // the markings here; only five full-frame sprites still reach the ability window, so that
                // window's art is drawn again above the sprite and stays in front.
                Group {
                    if let image = HGSSBattleSpriteStore.image(name: pet.appearanceName, back: false, shiny: pet.isShiny) ?? sprite(pet.appearanceName) {
                        Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                    } else { Color.clear }
                }
                .frame(width: 160, height: 160)
                .saturation(pet.hp == 0 ? 0 : 1)
                .position(x: 264, y: 192)
                .accessibilityHidden(true)
                artwork("pc-info-panel", width: 512, height: 384)
                    .mask(alignment: .topLeading) { Rectangle().frame(width: 192, height: 64).offset(y: 240) }
                    .accessibilityHidden(true)
                line(L10n.t("성격"), x: 1, y: 11, width: 8)
                line(NatureDisplayName.name(for: pet.serverStats?.nature), x: 1, y: 13, width: 8)
                line(L10n.t("특성"), x: 1, y: 15, width: 11)
                line(pet.ability?.summary ?? "—", x: 1, y: 17, width: 11)
                line(L10n.t("지닌 물건"), x: 1, y: 19, width: 12)
                line(pet.heldItemDisplayName ?? L10n.t("없음"), x: 1, y: 21, width: 12)
                moves(pet)
            }
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    static let male = Color(red: 49 / 255, green: 123 / 255, blue: 214 / 255)
    static let female = Color(red: 239 / 255, green: 82 / 255, blue: 74 / 255)
    static let textShadow = Color(red: 165 / 255, green: 165 / 255, blue: 173 / 255)

    /// One HGSS text window: dark ink with the one-pixel lower-right shadow, left aligned.
    private func line(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat = 2) -> some View {
        Text(text).font(HGSS.text()).hgssFit(minimumScale: HGSS.Fit.tight)
            .foregroundStyle(Self.text).shadow(color: Self.textShadow, radius: 0, x: 2, y: 2)
            .frame(width: width * 16 - 8, height: height * 16, alignment: .leading)
            .offset(x: x * 16 + 4, y: y * 16)
    }

    /// Sub BG2 move list (windows 9..16): four 16 DS px lines, each sitting on a rule of the paper
    /// (ruled every 16 px), framed on all four sides inside the screen, right of the sprite.
    private func moves(_ pet: GamePokemon) -> some View {
        ZStack(alignment: .topLeading) {
            artwork("pc-moves-paper", width: 176, height: 128, fallback: Self.cream)
                .frame(width: 152, height: 128, alignment: .leading).clipped()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<4, id: \.self) { index in
                    Text(pet.moves.indices.contains(index) ? MoveDisplayName.name(for: pet.moves[index]) : "—")
                        .font(HGSS.text()).hgssFit(minimumScale: HGSS.Fit.tight)
                        .foregroundStyle(Self.text).shadow(color: Self.textShadow, radius: 0, x: 2, y: 2)
                        .padding(.bottom, 4) // glyphs end just above the rule at the line's last 2 DS px
                        .frame(width: 136, height: 32, alignment: .leading)
                }
            }
            .padding(.leading, 10)
        }
        .frame(width: 152, height: 128)
        .padding(4)
        .background(Self.outline)
        // Level with the Lv. row, 8 pt off the screen edge and 8 pt above the markings.
        .offset(x: 344, y: 144)
    }

    // MARK: Bottom screen

    private var bottomScreen: some View {
        ZStack(alignment: .topLeading) {
            Self.cream
            artwork(Self.wallpaperArt(game.storage.wallpaper(of: box)), width: 336, height: 320, fallback: HGSS.green)
                .offset(y: 16)
            artwork("pc-box-frame", width: 512, height: 384)
            Text(game.storage.name(of: box)).font(HGSS.font(18, bold: true)).foregroundStyle(Self.text)
                .shadow(color: .white, radius: 0, x: 1, y: 1)
                .frame(width: 200).position(Self.tabCenter)
                .accessibilityAddTraits(.isHeader)
            Button { focus = .header; overlay = .boxMenu(0) } label: { Color.clear.frame(width: 228, height: 40) }
                .buttonStyle(.plain).position(Self.tabCenter).accessibilityLabel(L10n.t("박스 메뉴"))
            Button { turnBox(-1) } label: { artwork("pc-arrow-left", width: 48, height: 48) }
                .buttonStyle(.plain).position(x: 28, y: 56).accessibilityLabel(L10n.t("이전 박스"))
            Button { turnBox(1) } label: { artwork("pc-arrow-right", width: 48, height: 48) }
                .buttonStyle(.plain).position(x: 308, y: 56).accessibilityLabel(L10n.t("다음 박스"))
            ForEach(0..<PokemonStorage.slotsPerBox, id: \.self) { slot in
                place(.box(box, slot), at: Self.slotCenter(slot)) { focus = .slot(slot); activate() }
            }
            bottomBar
            if partyOpen {
                artwork("pc-party-tray", width: 176, height: 288, fallback: Self.cream)
                    .offset(x: Self.trayOrigin.x, y: Self.trayOrigin.y)
                ForEach(0..<TrainerGame.maximumPokemonCount, id: \.self) { index in
                    place(.party(index), at: Self.partyCenter(index)) { focus = .party(index); activate() }
                }
                Button(action: closeParty) {
                    Text(L10n.t("돌아간다")).font(HGSS.text()).foregroundStyle(Self.text)
                        .shadow(color: Self.textShadow, radius: 0, x: 2, y: 2).frame(width: 136, height: 52)
                }
                .buttonStyle(.plain).position(Self.closeCenter)
            }
            // The hand is only a marker: clicks and drags reach the place under it.
            hand.allowsHitTesting(false)
            overlayView
        }
        .frame(width: 512, height: 384, alignment: .topLeading)
        .coordinateSpace(name: Self.dragSpace)
    }

    /// [지닌 포켓몬] … [돌아간다].
    private var bottomBar: some View {
        ForEach(Self.barFrames.indices, id: \.self) { index in
            let frame = Self.barFrames[index]
            Button { focus = .bar(index); pressBar(index) } label: {
                Text(Self.barTitles[index])
                    .font(HGSS.text()).hgssFit(minimumScale: HGSS.Fit.tight)
                    .foregroundStyle(Self.text).shadow(color: Self.textShadow, radius: 0, x: 2, y: 2)
                    .padding(.bottom, 6).padding(.horizontal, HGSS.Metrics.buttonLabelInset)
                    .frame(width: frame.width, height: frame.height)
                    .background { nineSlice("pc-button", inset: 8) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .position(x: frame.midX, y: frame.midY)
        }
    }

    /// One box or party place: the Pokémon icon (lifted while held) and an invisible hit target.
    private func place(_ location: StorageLocation, at center: CGPoint, action: @escaping () -> Void) -> some View {
        let pet = held == location ? nil : game.pokemon(at: location)
        return Button(action: action) {
            ZStack {
                Color.clear
                // Party icons: centre the drawn Pokémon (not the 32×32 frame) on the oval.
                if let pet {
                    Group {
                        if case .party = location { icon(pet).offset(Self.centring(menuIcon(pet.appearanceName))) } else { icon(pet) }
                    }
                    .scaleEffect(releasing?.location == location ? CGFloat(releasing?.sixteenths ?? 16) / 16 : 1)
                } else if holdsEgg(location), let egg = HGSSEggArtwork.icon(bundle: bundle) {
                    // The Lounge egg takes the place after the last Pokémon (`partyRoom`); HGSS shows it in the tray too.
                    Image(decorative: egg, scale: 1).resizable().interpolation(.none).frame(width: 64, height: 64)
                }
            }
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .highPriorityGesture(drag(from: location), including: overlay == nil ? .all : .subviews)
        .position(center)
        .accessibilityLabel(accessibilityLabel(location, pet: pet))
    }

    static let dragSpace = "pc-box"

    /// HGSS stylus drag: picks the Pokémon up, the hand follows the place under the pointer, and letting go puts it
    /// down there (moving or swapping) or back where it was.
    private func drag(from location: StorageLocation) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.dragSpace))
            .onChanged { value in
                if held == nil {
                    guard releasing == nil, game.pokemon(at: location) != nil else { return }
                    notice = nil; nextNotice = nil
                    held = location
                }
                guard held == location, let over = Self.place(at: value.location, partyOpen: partyOpen) else { return }
                focus = over
            }
            .onEnded { value in
                guard held == location else { return }
                if let over = Self.place(at: value.location, partyOpen: partyOpen) {
                    focus = over
                    activate()
                } else {
                    held = nil
                }
            }
    }

    /// Offset (pt, 2×) that moves an icon's opaque bounds onto the frame centre.
    static func centring(_ image: NSImage?, size: CGFloat = 64) -> CGSize {
        guard let image, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return .zero }
        var minX = bitmap.pixelsWide, maxX = -1, minY = bitmap.pixelsHigh, maxY = -1
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return .zero }
        let scale = size / CGFloat(max(bitmap.pixelsWide, bitmap.pixelsHigh))
        return CGSize(width: (CGFloat(bitmap.pixelsWide) - CGFloat(minX + maxX + 1)) / 2 * scale,
                      height: (CGFloat(bitmap.pixelsHigh) - CGFloat(minY + maxY + 1)) / 2 * scale)
    }

    private func icon(_ pet: GamePokemon) -> some View {
        Group {
            if let image = menuIcon(pet.appearanceName) { Image(nsImage: image).resizable().interpolation(.none).scaledToFit() }
            else { Image(systemName: "questionmark.circle") }
        }
        .frame(width: 64, height: 64)
        .opacity(pet.hp == 0 ? 0.55 : 1)
        .accessibilityHidden(true)
    }

    /// HGSS hand: open above the focus, closed with the held Pokémon hanging under it.
    @ViewBuilder private var hand: some View {
        let point: CGPoint = switch focus {
        case .slot(let slot): Self.slotCenter(slot)
        case .party(let index): Self.partyCenter(index)
        case .header: CGPoint(x: Self.tabCenter.x, y: Self.tabCenter.y + 8)
        // On a button the hand (and a held Pokémon) hovers above its top edge, never over its label.
        // Open hand art ends 16 px below its centre: -18 leaves the fingertip 2 px above the button.
        case .bar(let index): CGPoint(x: Self.barFrames[index].midX, y: Self.barFrames[index].minY - (held == nil ? -18 : 12))
        case .close: CGPoint(x: Self.closeCenter.x, y: Self.closeCenter.y - 26 - (held == nil ? -34 : 12))
        }
        if let held, let moving = game.pokemon(at: held) {
            // The drop shadow marks a place to put the Pokémon down; buttons are not one.
            if focusedLocation != nil {
                artwork("pc-hand-shadow", width: 64, height: 64).position(x: point.x, y: point.y + 8)
            }
            icon(moving).position(x: point.x, y: point.y - 20)
            artwork("pc-hand-grab", width: 64, height: 64, fallback: .clear).position(x: point.x + 4, y: point.y - 48)
                .accessibilityLabel(L10n.t("{pokemon|을/를} 들고 있어요", ["pokemon": PokemonDisplayName.name(of: moving)]))
        } else {
            // Over a Pokémon the fingertip rests just above its icon (measured in the app: 14 px lower leaves a
            // ~2 px gap), instead of up on the box header; over the header and buttons the hand keeps its place.
            let drop: CGFloat = switch focus {
            case .slot, .party: 14
            default: 0
            }
            artwork("pc-hand-open", width: 64, height: 64, fallback: .clear).position(x: point.x + 4, y: point.y - 36 + drop)
                .accessibilityHidden(true)
        }
    }

    // MARK: Windows

    private func window<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(12)
            .background(Self.cream, in: HGSSFrame())
            .overlay { HGSSFrame().stroke(Self.text, lineWidth: 4) }
            .overlay { HGSSFrame().stroke(Color(red: 165 / 255, green: 165 / 255, blue: 156 / 255), lineWidth: 2).padding(4) }
    }

    /// HGSS right-hand command column: nine-slice buttons (char 64, pressed palette when
    /// selected) under the red 88×16 OBJ cursor, stacked up from the message window.
    private func sideMenu(_ titles: [String], selected: Int, isConfirmation: Bool = false, action: @escaping (Int) -> Void) -> some View {
        VStack(spacing: 4) {
            ForEach(titles.indices, id: \.self) { index in
                let chosen = index == selected
                Button { action(index) } label: {
                    // 24 DS px like the original 3-tile menu windows; the label is centred on the face
                    // between the 2 px top outline and the 4 DS px lower band.
                    Group {
                        if isConfirmation {
                            Text(titles[index]).hgssDialogue(ink: chosen ? .white : Self.text)
                        } else {
                            Text(titles[index]).font(HGSS.text())
                                .foregroundStyle(chosen ? .white : Self.text)
                                .shadow(color: chosen ? Self.selectedShadow : Self.textShadow, radius: 0, x: 2, y: 2)
                        }
                    }
                    .hgssFit(minimumScale: HGSS.Fit.tight)
                    .padding(.bottom, 8)
                    .frame(width: Self.menuWidth - 16, height: 48)
                    .background { nineSlice(chosen ? "pc-button-selected" : "pc-button", inset: 8) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(8)
        .frame(width: Self.menuWidth)
        // One panel wrapping the whole column, outlined like the tray it covers.
        .background(Self.cream)
        .overlay { Rectangle().strokeBorder(Self.outline, lineWidth: 4) }
        // Bottom edge meets the message window's frame (`messageFrameTop`).
        .offset(x: Self.menuX, y: Self.messageFrameTop - (52 * CGFloat(titles.count) + 12))
    }

    /// The command panel takes the tray's outer bounds (DS x 168..256).
    static let menuX: CGFloat = 336
    static let menuWidth: CGFloat = 176
    static let outline = Color(red: 90 / 255, green: 90 / 255, blue: 107 / 255)
    static let selectedShadow = Color(red: 189 / 255, green: 82 / 255, blue: 90 / 255)

    private func frameButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(HGSS.text()).foregroundStyle(Self.text)
                .frame(width: 112, height: 44).background { nineSlice("pc-button", inset: 8) }
        }
        .buttonStyle(.plain)
    }

    /// Stretches a DS-pixel artwork at 2× while keeping `inset` DS pixels of each edge crisp.
    @ViewBuilder private func nineSlice(_ name: String, inset: CGFloat) -> some View {
        if let image = art(name) {
            HGSSNineSlice(art: image, inset: Int(inset))
        } else { Self.cream }
    }

    private var messageVisible: Bool { notice != nil || overlay != nil }

    @ViewBuilder private var overlayView: some View {
        if messageVisible {
            ZStack(alignment: .topLeading) {
                if let image = art("pc-message") {
                    // Rows 23...24 of the 256×48 art are the same, so 23-pixel caps keep its frame.
                    HGSSNineSlice(art: image, inset: 23).frame(width: 512, height: HGSS.ds(60))
                } else {
                    Self.cream.frame(width: 512, height: 88).offset(y: HGSS.ds(10))
                }
                // Start at the top of the text area inside the cream frame.
                HGSSDialogueText(text: prompt, ink: Self.text).hgssDialogueArea().frame(width: 464)
                    .offset(x: 24, y: HGSS.Metrics.dialogueLine)
            }
            .frame(width: 512, height: HGSS.ds(60), alignment: .topLeading)
            .offset(y: Self.messageY)
            .onTapGesture { if overlay == nil { dismissNotice() } }
        }
        switch overlay {
        case .menu(let selected):
            let items = menuItems
            sideMenu(items.map(title), selected: selected) { perform(items[$0]) }
        case .release(let selected):
            sideMenu([L10n.t("예"), L10n.t("아니요")], selected: selected, isConfirmation: true) { $0 == 0 ? confirmRelease() : (overlay = nil) }
        case .boxList(let selected):
            window {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(150), spacing: 6), count: 3), spacing: 4) {
                    ForEach(0..<PokemonStorage.boxCount, id: \.self) { index in
                        Button { selectBox(index) } label: {
                            HStack(spacing: 4) {
                                Text("▶").opacity(selected == index ? 1 : 0)
                                Text(game.storage.name(of: index)).hgssFit()
                                Spacer(minLength: 2)
                                Text("\(game.storage.boxes[index].count)").font(HGSS.font(12))
                            }
                            .font(HGSS.font(16)).padding(.vertical, 4).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .offset(x: 8, y: 8)
        case .boxMenu(let selected):
            sideMenu(BoxAction.allCases.map(title), selected: selected) { perform(BoxAction.allCases[$0]) }
        case .wallpaper(let selected):
            window {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<4, id: \.self) { row in
                        HStack(spacing: 6) {
                            Text(Self.wallpaperCategory(row)).font(HGSS.font(14)).frame(width: 64, alignment: .leading)
                            ForEach(0..<4, id: \.self) { column in
                                let index = row * 4 + column
                                Button { setWallpaper(index) } label: {
                                    artwork(Self.wallpaperArt(index), width: 64, height: 61, fallback: HGSS.slate)
                                        .overlay {
                                            Rectangle().stroke(selected == index ? HGSS.selection : Self.text.opacity(0.4), lineWidth: selected == index ? 3 : 1)
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Self.wallpaperName(index))
                                .accessibilityAddTraits(selected == index ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            .offset(x: 56, y: 6)
        case .rename:
            window {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L10n.t("박스 이름")).font(HGSS.font(16, bold: true))
                        Spacer()
                        Text("\(renameText.count)/\(PokemonStorage.nameLimit)").font(HGSS.font(14))
                    }
                    TextField(PokemonStorage.defaultName(box), text: $renameText)
                        .textFieldStyle(.plain).font(HGSS.font(20))
                        .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 4))
                        .overlay { RoundedRectangle(cornerRadius: 4).stroke(Self.text, lineWidth: 2) }
                        .focused($renameFocused)
                        .onSubmit(applyRename)
                        .onExitCommand { overlay = nil }
                        .onChange(of: renameText) { _, text in
                            if text.count > PokemonStorage.nameLimit { renameText = String(text.prefix(PokemonStorage.nameLimit)) }
                        }
                    HStack {
                        frameButton(L10n.t("취소")) { overlay = nil }
                        Spacer()
                        frameButton(L10n.t("결정"), action: applyRename)
                    }
                }
                .frame(width: 280)
            }
            .offset(x: 100, y: 60)
            .onAppear { renameText = game.storage.boxes[box].name ?? ""; renameFocused = true }
        case nil:
            EmptyView()
        }
    }

    static func wallpaperArt(_ index: Int) -> String { String(format: "pc-wallpaper-%02d", index) }
    static func wallpaperName(_ index: Int) -> String {
        switch index {
        case 0: L10n.t("숲")
        case 1: L10n.t("시티")
        case 2: L10n.t("사막")
        case 3: L10n.t("사바나")
        case 4: L10n.t("바위산")
        case 5: L10n.t("화산")
        case 6: L10n.t("눈")
        case 7: L10n.t("동굴")
        case 8: L10n.t("해변")
        case 9: L10n.t("해저")
        case 10: L10n.t("강")
        case 11: L10n.t("하늘")
        case 12: L10n.t("포켓몬센터")
        case 13: L10n.t("머신")
        case 14: L10n.t("체크")
        default: L10n.t("심플")
        }
    }
    static func wallpaperCategory(_ row: Int) -> String {
        row == 3 ? L10n.t("기타") : L10n.t("풍경 {number}", ["number": "\(row + 1)"])
    }

    // MARK: State

    private var focusedLocation: StorageLocation? {
        switch focus {
        case .slot(let slot): .box(box, slot)
        case .party(let index): .party(index)
        default: nil
        }
    }

    private var focusedPokemon: GamePokemon? {
        if let held, let pet = game.pokemon(at: held) { return pet }
        return focusedLocation.flatMap(game.pokemon(at:))
    }

    /// Message window text; HGSS shows no window while browsing or holding.
    var prompt: String {
        if let notice { return notice }
        if case .release = overlay, let pet = focusedPokemon {
            return L10n.t("정말 {pokemon|을/를} 놓아줄까요?", ["pokemon": PokemonDisplayName.name(of: pet)])
        }
        if case .boxList = overlay { return L10n.t("어느 박스로 갈까요?") }
        if case .boxMenu = overlay { return L10n.t("{box}에서 무엇을 할까요?", ["box": game.storage.name(of: box)]) }
        if case .wallpaper(let index) = overlay { return L10n.t("어느 벽지로 할까요? {wallpaper}", ["wallpaper": Self.wallpaperName(index)]) }
        if case .rename = overlay { return L10n.t("박스 이름을 입력해 주세요. 비우면 기본 이름으로 돌아가요.") }
        if case .menu = overlay, let pet = focusedPokemon {
            return L10n.t("{pokemon|을/를} 어떻게 할까요?", ["pokemon": PokemonDisplayName.name(of: pet)])
        }
        return L10n.t("포켓몬을 선택해 주세요.")
    }

    var menuItems: [Action] {
        if case .party = focus { return [.move, .deposit, .nickname, .release, .cancel] }
        return [.move, .withdraw, .nickname, .release, .cancel]
    }

    private func title(_ action: Action) -> String {
        switch action {
        case .move: L10n.t("이동")
        case .withdraw: L10n.t("데려가기")
        case .deposit: L10n.t("맡기기")
        case .nickname: L10n.t("이름 바꾸기")
        case .release: L10n.t("놓아주기")
        case .cancel: L10n.t("그만두기")
        }
    }

    private func title(_ action: BoxAction) -> String {
        switch action {
        case .jump: L10n.t("점프")
        case .wallpaper: L10n.t("벽지")
        case .name: L10n.t("이름")
        case .cancel: L10n.t("그만두기")
        }
    }

    func perform(_ action: BoxAction) {
        switch action {
        case .jump: overlay = .boxList(box)
        case .wallpaper: overlay = .wallpaper(game.storage.wallpaper(of: box))
        case .name: overlay = .rename
        case .cancel: overlay = nil
        }
    }

    private func setWallpaper(_ index: Int) {
        overlay = nil
        let target = box
        _ = run { $0.setWallpaper(target, to: index) }
    }

    private func applyRename() {
        overlay = nil
        let target = box, name = renameText
        _ = run { $0.renameBox(target, to: name) }
    }

    private func holdsEgg(_ location: StorageLocation) -> Bool {
        game.egg != nil && location == .party(game.pokemon.count)
    }

    private func accessibilityLabel(_ location: StorageLocation, pet: GamePokemon?) -> String {
        let place: String
        switch location {
        case .box(let box, let slot): place = L10n.t("{box}, {slot}번 칸", ["box": game.storage.name(of: box), "slot": "\(slot + 1)"])
        case .party(let index): place = L10n.t("파티 {slot}번", ["slot": "\(index + 1)"])
        }
        if pet == nil, holdsEgg(location) { return "\(place), " + L10n.t("알") }
        guard let pet else { return L10n.t("{place}, 비어 있음", ["place": place]) }
        let state = pet.hp == 0 ? ", " + L10n.t("기절") : ""
        return "\(place), \(PokemonDisplayName.name(of: pet)) Lv.\(pet.progression.profile.level)\(state)"
    }

    // MARK: Actions

    private func run(_ change: (inout TrainerGame) -> StorageRejection?) -> Bool {
        if let rejection = apply(change) { notice = rejection.message; return false }
        return true
    }

    /// Enter / click on the focused place.
    func activate() {
        notice = nil; nextNotice = nil
        // Touching another place closes an open menu first (it belonged to the old focus).
        overlay = nil
        guard let location = focusedLocation else { return }
        if let source = held {
            let target: StorageLocation = if case .party(let index) = location, index >= game.pokemon.count { .party(game.pokemon.count) } else { location }
            let now = Date()
            if run({ $0.move(from: source, to: target, now: now) }) { held = nil }
            return
        }
        guard game.pokemon(at: location) != nil else { return }
        overlay = .menu(0)
    }

    func perform(_ action: Action) {
        overlay = nil
        guard let location = focusedLocation, game.pokemon(at: location) != nil else { return }
        switch action {
        case .move:
            held = location
            // Unlike HGSS, moving a boxed Pokémon opens the party tray with the hand on the first free place
            // (the last one when full), so it can go straight into the party (2026-11-25 user request).
            if case .box = location, !partyOpen {
                partyOpen = true
                focus = .party(min(game.pokemon.count, TrainerGame.maximumPokemonCount - 1))
            }
        case .withdraw:
            if case .box(let box, let slot) = location {
                let now = Date()
                _ = run { $0.withdraw(box: box, slot: slot, now: now) }
            }
        case .deposit:
            if case .party(let index) = location {
                let target = box
                let now = Date()
                _ = run { $0.deposit(partyIndex: index, toBox: target, now: now) }
            }
        case .nickname: if let pet = game.pokemon(at: location) { onNickname(pet.id) }
        case .release:
            // HGSS refuses (last Pokémon) before asking, then defaults to NO.
            var probe = game
            if let rejection = probe.release(at: location) { notice = rejection.message } else { overlay = .release(1) }
        case .cancel: break
        }
    }

    /// Box release animation (PL box.narc NANR 22, seq 1): 2 frames at full size, then 1/16 smaller every 6 frames.
    func confirmRelease() {
        overlay = nil
        guard let location = focusedLocation, let pet = game.pokemon(at: location) else { return }
        let name = PokemonDisplayName.name(of: pet)
        let finish = {
            releasing = nil
            if run({ $0.release(at: location) }) {
                notice = L10n.t("{pokemon|을/를} 놓아주었다.", ["pokemon": name])
                nextNotice = L10n.t("잘 가, {name}!", ["name": name])
            }
        }
        if reduceMotion { finish(); return }
        releasing = (location, 16)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.0 / 60))
            for sixteenths in stride(from: 15, through: 0, by: -1) {
                releasing = (location, sixteenths)
                try? await Task.sleep(for: .seconds(6.0 / 60))
            }
            finish()
        }
    }

    /// A press closes the message, or moves on to its second line.
    func dismissNotice() {
        notice = nextNotice
        nextNotice = nil
    }

    private func turnBox(_ step: Int) {
        notice = nil; nextNotice = nil
        overlay = nil
        let next = (box + step + PokemonStorage.boxCount) % PokemonStorage.boxCount
        _ = run { game in game.selectBox(next); return nil }
    }

    private func selectBox(_ index: Int) {
        overlay = nil
        _ = run { game in game.selectBox(index); return nil }
        focus = .slot(0)
    }

    private func close() {
        if held != nil { held = nil; return }
        if partyOpen { closeParty(); return }
        onClose()
    }

    func pressBar(_ index: Int) {
        notice = nil; nextNotice = nil
        overlay = nil
        if index == 0 { partyOpen = true; focus = .party(0) } else { close() }
    }

    private func closeParty() {
        partyOpen = false
        focus = .bar(0)
    }

    // MARK: Keyboard

    func handle(_ key: GameKey) -> Bool {
        if releasing != nil { return true }
        switch overlay {
        case .menu(let selected):
            let count = menuItems.count
            switch key {
            case .up: overlay = .menu((selected + count - 1) % count)
            case .down: overlay = .menu((selected + 1) % count)
            case .confirm: perform(menuItems[selected])
            case .cancel, .back: overlay = nil
            default: return false
            }
            return true
        case .release(let selected):
            switch key {
            case .up, .down: overlay = .release(1 - selected)
            case .confirm: if selected == 0 { confirmRelease() } else { overlay = nil }
            case .cancel, .back: overlay = nil
            default: return false
            }
            return true
        case .boxList(let selected):
            let count = PokemonStorage.boxCount
            switch key {
            case .left: overlay = .boxList((selected + count - 1) % count)
            case .right: overlay = .boxList((selected + 1) % count)
            case .up: overlay = .boxList((selected + count - 3) % count)
            case .down: overlay = .boxList((selected + 3) % count)
            case .confirm: selectBox(selected)
            case .cancel, .back: overlay = nil
            default: return false
            }
            return true
        case .boxMenu(let selected):
            let count = BoxAction.allCases.count
            switch key {
            case .up: overlay = .boxMenu((selected + count - 1) % count)
            case .down: overlay = .boxMenu((selected + 1) % count)
            case .confirm: perform(BoxAction.allCases[selected])
            case .cancel, .back: overlay = nil
            default: return false
            }
            return true
        case .wallpaper(let selected):
            switch key {
            case .left, .right, .up, .down: overlay = .wallpaper(Self.moveWallpaper(selected, key: key))
            case .confirm: setWallpaper(selected)
            case .cancel, .back: overlay = .boxMenu(1)
            default: return false
            }
            return true
        case .rename:
            switch key {
            case .confirm: applyRename()
            case .cancel, .back: overlay = nil
            default: return false
            }
            return true
        case nil: break
        }
        if notice != nil, key == .confirm || key == .cancel || key == .back { dismissNotice(); return true }
        let columns = PokemonStorage.columns, rows = PokemonStorage.slotsPerBox / columns
        switch key {
        case .previousPage: turnBox(-1)
        case .nextPage: turnBox(1)
        case .confirm:
            switch focus {
            case .header: overlay = .boxMenu(0)
            case .bar(let index): pressBar(index)
            case .close: closeParty()
            default: activate()
            }
        case .cancel, .back: close()
        case .up, .down, .left, .right:
            notice = nil; nextNotice = nil
            focus = Self.move(focus, key: key, columns: columns, rows: rows, partyOpen: partyOpen, onHeader: turnBox)
        default: return false
        }
        return true
    }

    /// 4×4 wallpaper picker: rows are Scenery 1–3 and Etc.; arrows wrap inside the row/column.
    static func moveWallpaper(_ index: Int, key: GameKey) -> Int {
        let row = index / 4, column = index % 4
        switch key {
        case .left: return row * 4 + (column + 3) % 4
        case .right: return row * 4 + (column + 1) % 4
        case .up: return ((row + 3) % 4) * 4 + column
        case .down: return ((row + 1) % 4) * 4 + column
        default: return index
        }
    }

    /// Grid ↔ name tab above and the bottom button row below; with the tray open the grid's right
    /// edge leads into the two staggered party columns and their "돌아간다" button.
    static func move(_ focus: Focus, key: GameKey, columns: Int, rows: Int, partyOpen: Bool = false,
                     onHeader: (Int) -> Void = { _ in }) -> Focus {
        let party = TrainerGame.maximumPokemonCount, last = (rows - 1) * columns
        switch (focus, key) {
        case (.slot(let slot), .up): return slot < columns ? .header : .slot(slot - columns)
        case (.slot(let slot), .down):
            guard slot >= last else { return .slot(slot + columns) }
            return partyOpen ? focus : .bar((slot % columns) * 2 / columns)
        case (.slot(let slot), .left): return slot % columns == 0 ? .slot(slot) : .slot(slot - 1)
        case (.slot(let slot), .right):
            guard slot % columns == columns - 1 else { return .slot(slot + 1) }
            return partyOpen ? .party(min(slot / columns, 2) * 2) : focus
        case (.party(let index), .up): return index < 2 ? .header : .party(index - 2)
        case (.party(let index), .down): return index >= party - 2 ? .close : .party(index + 2)
        case (.party(let index), .left): return index % 2 == 1 ? .party(index - 1) : .slot(min(index / 2, rows - 1) * columns + columns - 1)
        case (.party(let index), .right): return index % 2 == 0 ? .party(index + 1) : focus
        case (.header, .down): return .slot(0)
        case (.header, .left): onHeader(-1); return focus
        case (.header, .right): onHeader(1); return focus
        case (.bar(let index), .up): return .slot(last + index * (columns - 1))
        case (.bar, .left): return .bar(0)
        case (.bar, .right): return .bar(1)
        case (.close, .up): return .party(party - 2)
        case (.close, .left): return .slot(last + columns - 1)
        default: return focus
        }
    }
}
