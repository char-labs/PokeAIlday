import AppKit
import CoreText
import ImageIO
import PetDomain
import SwiftUI
import Testing
@testable import PetPresentation

private final class HGSSAuditResources: NSObject {}

/// Offscreen only: no NSWindow, NSApplication.run, or production application launch.
@MainActor
@Suite(.serialized)
struct HGSSVisualAuditTests {
    @Test func technicalMachinePreviewCoversEveryHGSSDiscTypeOnce() throws {
        let samples = InventoryItem.technicalMachineTypeSamples
        #expect(InventoryCategory.technicalMachines.displayName == "TM/HM")
        #expect(samples.count == 17)
        #expect(Set(samples.compactMap(\.technicalMachineType)) == [
            "normal", "fire", "water", "electric", "grass", "ice", "fighting", "poison", "ground",
            "flying", "psychic", "bug", "rock", "ghost", "dragon", "dark", "steel",
        ])
        // The first TM of each type: TM04 (Calm Mind) for psychic since the 2026-12-03 BP additions.
        #expect(samples.contains(.tm04))
        #expect(samples.allSatisfy { $0.bagPocket == .technicalMachines && $0.technicalMachineMoveID != nil })
        let bundle = try resources()
        for offset in stride(from: 0, to: samples.count, by: 6) {
            let entries = samples.dropFirst(offset).prefix(6).map { item in
                let description = MoveInformation.catalog.first { $0.id == item.technicalMachineMoveID }?.localizedDescription ?? ""
                return HGSSItemBrowser.Entry(item: item, detail: "×1", explanation: description, actionTitle: "", canAct: false)
            }
            let browser = HGSSItemBrowser(categories: InventoryCategory.bagPockets, category: .constant(.technicalMachines),
                entries: entries, money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
                showsBagInspector: true)
            try render(browser.environment(\.hgssAssetBundle, bundle), name: "tm-type-preview-\(offset / 6 + 1)")
        }
    }

    @Test func machineTeachingRendersAFullPartyWithDifferentCompatibilityStates() throws {
        let party = ["Squirtle", "Charmander", "Bulbasaur", "Pikachu", "Mew", "Psyduck"].map {
            GamePokemon(species: $0, level: 5)
        }
        let view = MachineTeachingPanel(item: .tm03, party: party, canUse: false, icon: { _ in AnyView(Color.clear) },
            onBack: {}, onTeach: { _, _ in false })
        try render(view, name: "tm-teaching-compatibility")
    }

    /// HGSS PP items keep the party on screen and list the moves and QUIT in the party menu window.
    @Test func ppItemMoveListUsesThePartyMenuWindow() throws {
        let party = ["Charmander", "Pikachu", "Squirtle"].map { GamePokemon(species: $0, level: 30) }
        let moves = ["Double-Edge", "Thunderbolt", "Hydro Pump", "Dragon Rage"].map { "\(MoveDisplayName.name(for: $0))  15/15" }
        let view = HGSSPartyGrid(maximum: 6) { slot in
            if party.indices.contains(slot) {
                HGSSPartyCard(pokemon: party[slot], isSelected: slot == 0, isActive: false, isLead: slot == 0) { Color.clear }
            } else { Color.clear.frame(width: 256, height: 96) }
        }
        .overlay(alignment: .bottomTrailing) {
            HGSSContextMenuWindow(titles: moves + [L10n.t("그만두기")], selectedIndex: 0, isEnabled: { $0 != 1 },
                                  width: HGSS.ds(112), accessibilityLabel: L10n.t("어느 기술을 회복할까요?")) { _ in }
                .padding(HGSS.Metrics.gap)
        }
        try render(view.environment(\.hgssAssetBundle, try resources()), name: "pp-item-move-list")
    }

    /// HGSS battle party restore-PP screen: original b_plist artwork, an empty slot uses the disabled button.
    @Test func battleRestorePPScreenUsesTheBattlePartyArtwork() throws {
        var pikachu = GamePokemon(species: "Pikachu", level: 30)
        pikachu.moves = Array(pikachu.moves.prefix(3))
        let bundle = try resources()
        #expect(HGSSBattleRestorePPScreen<EmptyView>.image("restore-pp-background", bundle: bundle)?.size == CGSize(width: 256, height: 192))
        #expect(HGSSBattleRestorePPScreen<EmptyView>.image("cursor-0", bundle: bundle)?.size == CGSize(width: 16, height: 16))
        let view = HGSSBattleRestorePPScreen(pokemon: pikachu, icon: Color.clear, selectedIndex: 0,
            message: nil, onMove: { _ in }, onCancel: {})
        try render(view.environment(\.hgssAssetBundle, bundle), name: "battle-restore-pp")
    }

    @Test func battleResultFootersCoverButtonsForDifferentPokemon() throws {
        let bundle = try resources()
        let pokemon = GamePokemon(species: "Charizard", level: 36)
        for text in [HGSSBattleRestorePPScreen<EmptyView>.noEffect, L10n.t("PP가 회복되었다.")] {
            let screen = HGSSBattleRestorePPScreen(pokemon: pokemon, icon: Color.clear, selectedIndex: 0,
                message: text, onMove: { _ in }, onCancel: {})
            let pixels = PixelMeasure(try render(screen.environment(\.hgssAssetBundle, bundle),
                name: text == HGSSBattleRestorePPScreen<EmptyView>.noEffect ? "battle-pp-no-effect" : "battle-pp-restored"))
            #expect(pixels.columns(inRows: 304..<384) { $0.blueComponent - $0.redComponent > 0.20 }.isEmpty)
        }
        for (species, fainted) in [("Blastoise", true), ("Pikachu", false), ("Gyarados", false)] {
            var pet = GamePokemon(species: species)
            if fainted { pet.hp = 0 }
            if species == "Gyarados" { pet.nickname = "ABCDEFGHIJKL" }
            let message = try #require(HGSSBattleSelectPokemonScreen<EmptyView>.cantSwitchMessage(for: pet,
                activeID: fainted ? nil : pet.id))
            let screen = HGSSBattleSelectPokemonScreen(pokemon: pet, icon: Color.clear, selectedIndex: 3,
                message: message, onSelect: { _ in })
            let pixels = PixelMeasure(try render(screen.environment(\.hgssAssetBundle, bundle), name: "battle-refusal-" + species))
            // Former command buttons must be completely covered inside the white dialogue page.
            let buttons = pixels.columns(inRows: 300..<372) { abs($0.blueComponent - $0.redComponent) > 0.20 }
            #expect(buttons.filter { (16..<496).contains($0) }.isEmpty)
        }
    }

    @Test func namingPromptKeepsEqualFrameEdges() throws {
        let screen = HGSSNamingScreen(prompt: "이름을 지어 주세요.", initialText: "", gender: .male,
            dualScreen: true, onCommit: { _ in }, onCancel: {}) { EmptyView() }
        let image = try render(screen.environment(\.hgssAssetBundle, try resources()),
                               name: "naming-dialogue", size: CGSize(width: 512, height: 768))
        let white = PixelMeasure(image).columns(inRows: 350..<351) {
            $0.redComponent > 0.98 && $0.greenComponent > 0.98 && $0.blueComponent > 0.98
        }
        #expect(white.first == 20 && white.last == 491)
    }

    @Test func sharedBattleMessageFooterHasOpaqueCorners() throws {
        let box = HGSSDialogueWindow(text: "OK")
        let pixels = PixelMeasure(try #require(ImageRenderer(content: box).cgImage))
        for x in [0, pixels.width - 1] {
            for y in [0, pixels.height - 1] {
                #expect(pixels.color(x: x, y: y)?.alphaComponent == 1)
            }
        }
    }

    /// HGSS battle party select-Pokémon screen (b_plist_gra screens 18+19): Shift, Summary, Check moves, return.
    @Test func battleSelectPokemonScreenUsesTheBattlePartyArtwork() throws {
        let pikachu = GamePokemon(species: "Pikachu", level: 30)
        let bundle = try resources()
        #expect(HGSSBattleRestorePPScreen<EmptyView>.image("select-pokemon-background", bundle: bundle)?.size == CGSize(width: 256, height: 192))
        let view = HGSSBattleSelectPokemonScreen(pokemon: pikachu, icon: Color.clear, selectedIndex: 0, message: nil, onSelect: { _ in })
        try render(view.environment(\.hgssAssetBundle, bundle), name: "battle-select-pokemon")
        let blocked = HGSSBattleSelectPokemonScreen(pokemon: pikachu, icon: Color.clear, selectedIndex: 0,
            message: HGSSBattleSelectPokemonScreen<EmptyView>.cantSwitchMessage(for: pikachu, activeID: pikachu.id), onSelect: { _ in })
        try render(blocked.environment(\.hgssAssetBundle, bundle), name: "battle-select-pokemon-already-in-battle")
        var fainted = GamePokemon(species: "Bulbasaur", level: 5)
        fainted.hp = 0
        let unavailable = HGSSBattleSelectPokemonScreen(pokemon: fainted, icon: Color.clear, selectedIndex: 0,
            message: HGSSBattleSelectPokemonScreen<EmptyView>.cantSwitchMessage(for: fainted, activeID: nil), onSelect: { _ in })
        let refusal = try render(unavailable.environment(\.hgssAssetBundle, bundle), name: "battle-select-pokemon-fainted")
        // The blue action buttons are baked into the artwork and must be covered edge to edge.
        let exposed = PixelMeasure(refusal).columns(inRows: 304..<384) {
            $0.blueComponent - $0.redComponent > 0.20
        }
        #expect(exposed.isEmpty)
    }

    /// sSelectPokemonScreenCursorPositions: Shift over three bottom buttons; down from Shift returns to the last bottom button.
    @Test func battleSelectPokemonCursorFollowsTheOriginalStops() {
        typealias Screen = HGSSBattleSelectPokemonScreen<EmptyView>
        #expect(Screen.cursor(after: .down, from: 0, previous: nil) == 1)
        #expect(Screen.cursor(after: .down, from: 0, previous: 3) == 3)
        #expect(Screen.cursor(after: .right, from: 1, previous: nil) == 2)
        #expect(Screen.cursor(after: .right, from: 2, previous: nil) == 3)
        #expect(Screen.cursor(after: .right, from: 3, previous: nil) == 3)
        #expect(Screen.cursor(after: .left, from: 3, previous: nil) == 2)
        #expect(Screen.cursor(after: .left, from: 1, previous: nil) == 1)
        #expect(Screen.cursor(after: .up, from: 2, previous: nil) == 0)
        #expect(Screen.cursor(after: .left, from: 0, previous: nil) == 0)
    }

    /// CheckCanSwitchPokemon: a fainted Pokémon is refused before one already in battle; others can switch in.
    @Test func battleSelectPokemonRefusesFaintedAndActivePokemon() {
        typealias Screen = HGSSBattleSelectPokemonScreen<EmptyView>
        var fainted = GamePokemon(species: "Pikachu", level: 30)
        fainted.hp = 0
        let reserve = GamePokemon(species: "Squirtle", level: 30)
        #expect(Screen.cantSwitchMessage(for: fainted, activeID: fainted.id)
            == L10n.t("{name|은/는} 싸우기 위한 기력이 남아있지 않습니다!", ["name": PokemonDisplayName.name(of: fainted)]))
        #expect(Screen.cantSwitchMessage(for: reserve, activeID: reserve.id)
            == L10n.t("{name|은/는} 이미 배틀에 나가 있습니다", ["name": PokemonDisplayName.name(of: reserve)]))
        #expect(Screen.cantSwitchMessage(for: reserve, activeID: fainted.id) == nil)
        // CheckCanSwitchPokemon checks the held-in active Pokémon last and names it (BattleParty_Text_CantSwitchPokemon).
        let active = GamePokemon(species: "Rhyhorn", level: 44)
        #expect(Screen.cantSwitchMessage(for: reserve, activeID: active.id, trappedActive: active)
            == L10n.t("{name|을/를} 돌아오게 할 수 없습니다!", ["name": PokemonDisplayName.name(of: active)]))
        #expect(Screen.cantSwitchMessage(for: fainted, activeID: active.id, trappedActive: active)
            == L10n.t("{name|은/는} 싸우기 위한 기력이 남아있지 않습니다!", ["name": PokemonDisplayName.name(of: fainted)]))
    }

    /// BattlePartyTask_UseRestorationItem: the shown PP rises by one per frame up to the restored value.
    @Test func battleRestorePPCountsUpOnePointPerFrame() {
        typealias Screen = HGSSBattleRestorePPScreen<EmptyView>
        #expect(Screen.countUp(.ether, pp: 3, maxPP: 35) == Array(4...13))
        #expect(Screen.countUp(.ether, pp: 30, maxPP: 35) == Array(31...35))
        #expect(Screen.countUp(.maxEther, pp: 0, maxPP: 5) == Array(1...5))
        #expect(Screen.countUp(.maxEther, pp: 5, maxPP: 5).isEmpty)
    }

    @Test func battleRestorePPCursorFollowsTheOriginalStops() {
        typealias Screen = HGSSBattleRestorePPScreen<EmptyView>
        #expect(Screen.cursor(after: .right, from: 0, moveCount: 4) == 1)
        #expect(Screen.cursor(after: .down, from: 1, moveCount: 4) == 3)
        #expect(Screen.cursor(after: .down, from: 3, moveCount: 4) == Screen.cancelIndex)
        #expect(Screen.cursor(after: .up, from: Screen.cancelIndex, moveCount: 4) == 3)
        #expect(Screen.cursor(after: .up, from: 2, moveCount: 4) == 0)
        // Three moves: the fourth slot is empty, so down from slot 1 goes to the return button and right from slot 2 stays.
        #expect(Screen.cursor(after: .down, from: 1, moveCount: 3) == Screen.cancelIndex)
        #expect(Screen.cursor(after: .right, from: 2, moveCount: 3) == 2)
        #expect(Screen.cursor(after: .up, from: Screen.cancelIndex, moveCount: 3) == 2)
        // Up from the return button goes back to the move it was entered from.
        #expect(Screen.cursor(after: .up, from: Screen.cancelIndex, moveCount: 4, previous: 2) == 2)
    }

    @Test func technicalMachinePocketRendersEmptyAndWithHeldRewards() throws {
        let bundle = try resources()
        let held = [InventoryItem.tm03, .tm29, .tm06, .tm19, .tm34, .tm80].map {
            HGSSItemBrowser.Entry(item: $0, detail: "×1", explanation: "", actionTitle: "", canAct: false)
        }
        for (name, entries) in [("tm-pocket-empty", []), ("tm-pocket-rewards", held)] {
            let browser = HGSSItemBrowser(categories: InventoryCategory.bagPockets, category: .constant(.technicalMachines),
                entries: entries, money: nil, notice: nil, emptyMessage: "",
                emptyAction: nil, onCancel: {}, action: { _ in })
            try render(browser.environment(\.hgssAssetBundle, bundle), name: name)
        }
    }

    /// Original HGSS pocket icons and TM/HM discs (`scripts/export-hgss-bag-artwork.py`).
    @Test func bagUsesTheOriginalPocketIconsAndMachineArtwork() throws {
        let bundle = try resources()
        for pocket in ["items", "medicine", "balls", "machines"] {
            for suffix in ["", "-selected"] {
                let image = try #require(HGSSBagArtwork.image("bag-pocket-\(pocket)\(suffix)", in: bundle))
                #expect(image.representations.first.map { [$0.pixelsWide, $0.pixelsHigh] } == [32, 32])
            }
        }
        for item in InventoryItem.allCases where item.category == .technicalMachines {
            let image = try #require(HGSSBagArtwork.image("item-\(item.rawValue)", in: bundle), "\(item)")
            #expect(image.representations.first.map { [$0.pixelsWide, $0.pixelsHigh] } == [32, 32])
        }
        #expect(InventoryItem.tm03.technicalMachineNumber == 3 && InventoryItem.hm01.technicalMachineNumber == 1)
        let held = [InventoryItem.tm03, .tm29, .tm91, .hm01, .hm03, .hm08].map {
            HGSSItemBrowser.Entry(item: $0, detail: "×1", explanation: "", actionTitle: "", canAct: false)
        }
        for (name, inspector) in [("bag-original-tm-pocket", false), ("bag-original-tm-pocket-inspector", true)] {
            let browser = HGSSItemBrowser(categories: InventoryCategory.bagPockets, category: .constant(.technicalMachines),
                entries: held, money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
                showsBagInspector: inspector)
            try render(browser.environment(\.hgssAssetBundle, bundle), name: name)
        }
        let medicine = [InventoryItem.potion, .ether].map {
            HGSSItemBrowser.Entry(item: $0, detail: "×3", explanation: "", actionTitle: "", canAct: true)
        }
        let browser = HGSSItemBrowser(categories: InventoryCategory.bagPockets, category: .constant(.medicine),
            entries: medicine, money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
            showsBagInspector: true)
        try render(browser.environment(\.hgssAssetBundle, bundle), name: "bag-original-medicine-pocket")
        let scale = HGSSItemBrowser(categories: InventoryCategory.bagPockets + [.items], category: .constant(.items),
            entries: [.init(item: .heartScale, detail: "×10", explanation: InventoryItem.heartScale.effectDescription,
                            actionTitle: L10n.t("사용한다"), canAct: true)],
            money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
            showsBagInspector: true, showsAction: true)
        try render(scale.environment(\.hgssAssetBundle, bundle), name: "bag-original-items-pocket-heart-scale")
    }

    @Test func machineDescriptionOnlyAppearsInTheOpenedDetail() throws {
        func renderMachine(description: String, detailOpen: Bool, name: String) throws -> Data {
            let browser = HGSSItemBrowser(categories: InventoryCategory.bagPockets, category: .constant(.technicalMachines),
                entries: [.init(item: .tm02, detail: "×1", explanation: description, actionTitle: "호환 확인", canAct: true)],
                money: nil, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
                showsBagInspector: true, showsAction: detailOpen)
            let image = try render(browser, name: name)
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        let description = "날카로운 발톱으로 상대를 베어 공격한다."
        let list = try renderMachine(description: description, detailOpen: false, name: "tm-list-without-description")
        let emptyList = try renderMachine(description: "", detailOpen: false, name: "tm-list-description-control")
        let detail = try renderMachine(description: description, detailOpen: true, name: "tm-opened-detail")
        let emptyDetail = try renderMachine(description: "", detailOpen: true, name: "tm-opened-detail-control")
        #expect(list == emptyList)
        #expect(detail != emptyDetail)
    }

    @Test func technicalMachineDiscsUseTheColorOfTheTaughtMove() throws {
        func sample(_ view: some View) throws -> NSColor {
            let image = try #require(ImageRenderer(content: view.frame(width: 32, height: 32)).cgImage)
            let pixel = NSBitmapImageRep(cgImage: image).colorAt(x: 18, y: 6)
            return try #require(pixel?.usingColorSpace(.sRGB))
        }
        func renderDisc(_ item: InventoryItem) throws -> NSColor {
            try sample(TechnicalMachineIcon(item: item))
        }
        func renderSwatch(red: Double, green: Double, blue: Double) throws -> NSColor {
            try sample(Canvas { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255)))
            })
        }
        let water = try renderDisc(.tm03)
        let psychic = try renderDisc(.tm29)
        let earlierPsychic = try renderDisc(.tm48)
        #expect(water == (try renderSwatch(red: 165, green: 206, blue: 247)))
        #expect(psychic == (try renderSwatch(red: 255, green: 214, blue: 206)))
        #expect(water != psychic)
        #expect(psychic == earlierPsychic)
        #expect(water == (try renderDisc(.hm03)))
    }

    @Test func machineIconsKeepSeventeenTypeVariantsAndDistinguishHiddenMachines() throws {
        func fingerprint(_ item: InventoryItem, at size: CGFloat) throws -> Data {
            let view = TechnicalMachineIcon(item: item).frame(width: size, height: size)
            let image = try #require(ImageRenderer(content: view).cgImage)
            return try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        }
        for size: CGFloat in [32, 42, 44] {
            let variants = try InventoryItem.technicalMachineTypeSamples.map { try fingerprint($0, at: size) }
            #expect(Set(variants).count == 17)
            #expect(try fingerprint(.tm03, at: size) != fingerprint(.hm03, at: size))
            #expect(try fingerprint(.tm29, at: size) == fingerprint(.tm48, at: size))
        }
        let machines: [InventoryItem] = [.tm03, .hm03, .tm29, .tm48]
        try render(HStack(spacing: 12) {
            ForEach(machines) { item in
                VStack(spacing: 6) {
                    TechnicalMachineIcon(item: item).frame(width: 42, height: 42)
                    Text(item.rawValue.uppercased()).font(HGSS.font(16))
                }
            }
        }.foregroundStyle(HGSS.ink).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(HGSS.paper), name: "tm-hm-disc-comparison", size: CGSize(width: 284, height: 96))
    }

    @Test func originalPartyNumbersPreserveFixedDigitSpacing() throws {
        let bundle = try resources()
        for name in (0...9).map(String.init) + ["slash", "level"] {
            let url = try #require(bundle.url(forResource: "party-number-\(name)", withExtension: "png"))
            let image = try #require(NSImage(contentsOf: url))
            #expect(image.size == NSSize(width: name == "level" ? 16 : 8, height: 8))
        }
        for number in [0, 9, 10, 100, 999] {
            let view = HGSSPartyNumber(value: number).environment(\.hgssAssetBundle, bundle)
            let renderer = ImageRenderer(content: view)
            let image = try #require(renderer.cgImage)
            #expect(image.width == String(number).count * 16 && image.height == 16)
        }
    }
    @Test func partyCardsKeepOriginalDimensionsAndHPColors() throws {
        let bundle = try resources()
        for name in ["lead", "lead-selected", "member", "member-selected", "empty"] {
            let url = try #require(bundle.url(forResource: "party-\(name)", withExtension: "png"))
            #expect(NSImage(contentsOf: url)?.size == NSSize(width: 128, height: 48))
        }
        for (name, fraction) in [("green", 1.0), ("yellow", 0.4), ("red", 0.1), ("fainted", 0.0)] {
            var pokemon = GamePokemon(species: "Bulbasaur", level: 25)
            pokemon.hp = Int(Double(pokemon.maxHP) * fraction)
            let card = HGSSPartyCard(pokemon: pokemon, isSelected: false, isActive: false) { Color.clear.frame(width: 64, height: 64) }
                .environment(\.hgssAssetBundle, bundle)
            let image = try render(Button(action: {}, label: { card }).buttonStyle(.plain), name: "party-hp-\(name)", size: CGSize(width: 256, height: 96))
            let color = try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 126, y: 57)?.usingColorSpace(.deviceRGB))
            if name == "green" { #expect(color.greenComponent > color.redComponent) }
            if name == "yellow" { #expect(color.redComponent > 0.8 && color.greenComponent > 0.8) }
            if name == "red" { #expect(color.redComponent > color.greenComponent) }
            if name == "fainted" { #expect(color.redComponent < 0.5 && color.greenComponent < 0.5) }
        }
    }
    @Test func menuIconsRemainAtLeadingEdgeForDifferentTitleLengths() throws {
        let bundle = try resources()
        for name in ["pokemon", "bag", "account", "battle", "store"] {
            let url = try #require(bundle.url(forResource: "hgss-menu-\(name)", withExtension: "png"))
            let image = try #require(NSImage(contentsOf: url))
            #expect(image.size == NSSize(width: 40, height: 32))
        }
        func label(_ title: String, notices: [String] = []) -> some View {
            HGSSMenuButtonLabel(title: title, icon: "hgss-menu-pokemon", notices: notices)
                .foregroundStyle(.white).background(HGSS.darkGreen).environment(\.hgssAssetBundle, bundle)
        }
        let short = try render(label("포켓몬"), name: "menu-label-short", size: CGSize(width: 244, height: 44))
        let long = try render(label("프렌들리숍"), name: "menu-label-long", size: CGSize(width: 244, height: 44))
        let shortIcon = try #require(short.cropping(to: CGRect(x: 0, y: 0, width: 40, height: 44)))
        let longIcon = try #require(long.cropping(to: CGRect(x: 0, y: 0, width: 40, height: 44)))
        let first = try #require(shortIcon.dataProvider?.data) as Data
        let second = try #require(longIcon.dataProvider?.data) as Data
        #expect(first == second)
        #expect(Set(first).count > 8)

        let badged = try render(label("포켓몬", notices: ["기술 1"]), name: "menu-label-with-badge",
            size: CGSize(width: 244, height: 44))
        let titleBounds = CGRect(x: 40, y: 0, width: 78, height: 44)
        let plainTitle = try #require(short.cropping(to: titleBounds)?.dataProvider?.data) as Data
        let badgedTitle = try #require(badged.cropping(to: titleBounds)?.dataProvider?.data) as Data
        #expect(plainTitle == badgedTitle)
    }

    /// Each main-menu entry has its own icon, and every added picture (the Lounge's Center emblem, the badges and the
    /// crown) sits inside the button's border (x 2…37, y 2…23), centred to within a pixel.
    @Test func everyMenuEntryHasItsOwnIconAndAddedPicturesAreCentredInsideTheBorder() throws {
        let bundle = try resources()
        // The pet entry draws the pet's own party icon over its fallback (spec 2026-12-17-pet-menu-discoverability).
        let icons = PopoverDestination.menuOrder.filter { $0 != .pet }.map(\.icon)
        #expect(Set(icons).count == icons.count)
        func pixels(_ name: String) throws -> NSBitmapImageRep {
            let url = try #require(bundle.url(forResource: name, withExtension: "png"), "\(name)")
            return try #require(NSBitmapImageRep(data: try Data(contentsOf: url)))
        }
        for icon in icons { #expect(try pixels(icon).size == NSSize(width: 40, height: 32), "\(icon)") }
        let empty = try pixels("hgss-menu-pokemon")
        let added = [PopoverDestination.lounge.icon] + (0...8).map { PopoverDestination.badgeIcon(badges: $0, beatGreenAndRed: false) }
            + (1...8).map { PopoverDestination.badgeIcon(badges: 8, johtoBadges: $0, beatGreenAndRed: false) }
            + [PopoverDestination.badgeIcon(badges: 8, beatGreenAndRed: true), PopoverDestination.badgeIcon(badges: 8, beatGreenAndRed: true, beatLance: true)]
        for name in added {
            let icon = try pixels(name)
            // The empty button's colour in each row is the one at x 5, beside the Pokémon button's ball.
            var ink: [(x: Int, y: Int)] = []
            for y in 0..<32 { for x in 0..<40 where icon.colorAt(x: x, y: y) != empty.colorAt(x: x < 5 || x > 34 ? x : 5, y: y) {
                ink.append((x, y))
            } }
            let left = try #require(ink.map(\.x).min()), right = try #require(ink.map(\.x).max())
            let top = try #require(ink.map(\.y).min()), bottom = try #require(ink.map(\.y).max())
            let place = "\(name): \(left)…\(right), \(top)…\(bottom)"
            #expect(left >= 2 && right <= 37 && top >= 2 && bottom <= 23, "\(place)")
            #expect(abs((left - 2) - (37 - right)) <= 1 && abs((top - 2) - (23 - bottom)) <= 1, "\(place)")
        }
    }

    /// The badge entry shows the latest badge (Boulder before any: four is Rainbow, eight Earth) and a crown once both
    /// Green and Red are beaten (spec 2026-12-01-menu-badge-icon-and-wild-title).
    @Test func theBadgeIconFollowsTheLatestBadgeAndCrownsGreenAndRed() {
        #expect(PopoverDestination.badgeIcon(badges: 0, beatGreenAndRed: false) == "hgss-menu-badge-boulder")
        #expect(PopoverDestination.badgeIcon(badges: 1, beatGreenAndRed: false) == "hgss-menu-badge-boulder")
        #expect(PopoverDestination.badgeIcon(badges: 4, beatGreenAndRed: false) == "hgss-menu-badge-rainbow")
        #expect(PopoverDestination.badgeIcon(badges: 8, beatGreenAndRed: false) == "hgss-menu-badge-earth")
        #expect(PopoverDestination.badgeIcon(badges: 8, beatGreenAndRed: true) == "hgss-menu-badge-crown")
        // 2026-12-20 request: a Johto badge is the latest; the crown then waits for all eight.
        #expect(PopoverDestination.badgeIcon(badges: 8, johtoBadges: 1, beatGreenAndRed: false) == "hgss-menu-badge-zephyr")
        #expect(PopoverDestination.badgeIcon(badges: 8, johtoBadges: 7, beatGreenAndRed: false) == "hgss-menu-badge-glacier")
        #expect(PopoverDestination.badgeIcon(badges: 8, johtoBadges: 7, beatGreenAndRed: true) == "hgss-menu-badge-glacier")
        #expect(PopoverDestination.badgeIcon(badges: 8, johtoBadges: 8, beatGreenAndRed: false) == "hgss-menu-badge-rising")
        #expect(PopoverDestination.badgeIcon(badges: 8, johtoBadges: 8, beatGreenAndRed: true) == "hgss-menu-badge-crown")
        // 2026-12-22 request: the Champion Ribbon once Lance is beaten, whether or not Green and Red are.
        #expect(PopoverDestination.badgeIcon(badges: 8, johtoBadges: 8, beatGreenAndRed: false, beatLance: true) == "hgss-menu-badge-champion")
        #expect(PopoverDestination.badgeIcon(badges: 8, johtoBadges: 8, beatGreenAndRed: true, beatLance: true) == "hgss-menu-badge-champion")
    }

    /// 2026-12-14 request: the badge entry reads 체육관, and 체육관·보스 once Green is revealed (eight badges, local).
    /// With the "새 보스" notice the longer title still fits its half of the menu in Korean and English.
    @Test func theGymEntryNamesTheBossesOnceTheyAppear() throws {
        #expect(PopoverDestination.badgesTitle(bossesRevealed: false) == "체육관")
        #expect(PopoverDestination.badgesTitle(bossesRevealed: true) == "체육관·보스")
        let bundle = try resources()
        let label = HGSSMenuButtonLabel(title: PopoverDestination.badgesTitle(bossesRevealed: true),
                                        icon: "hgss-menu-badge-earth", notices: [L10n.t("새 보스")])
            .foregroundStyle(.white).background(HGSS.darkGreen).environment(\.hgssAssetBundle, bundle)
        _ = try render(label, name: "menu-label-gyms-and-bosses", size: CGSize(width: 244, height: 44))
    }

    /// Frame edge → icon and badge → frame edge use the same `menuSpacing` step as icon → title.
    @Test func menuButtonKeepsEqualInsetsAroundIconAndBadge() throws {
        let bundle = try resources()
        let size = CGSize(width: 300, height: 56)
        let image = try render(HGSSMenuButtonLabel(title: "배틀", icon: "hgss-menu-battle", notices: ["새 출현"])
            .pixelPanel(fill: HGSS.menuGreen, lineWidth: 1).foregroundStyle(.white)
            .environment(\.hgssAssetBundle, bundle), name: "menu-button-spacing", size: size)
        let measure = PixelMeasure(image)
        let row = Int(size.height / 2)
        func color(_ x: Int) -> NSColor? { measure.color(x: x, y: row) }
        let fill = try #require(color(8))
        let spacing = Int(HGSS.Metrics.menuSpacing)
        // Fill colour right up to the icon, which starts exactly one step in.
        #expect(color(spacing - 1) == fill)
        #expect(color(spacing) != fill)
        let badgeRight = try #require((0..<Int(size.width)).last { x in
            guard let c = color(x) else { return false }
            return c.redComponent > 0.9 && c.greenComponent > 0.8 && c.blueComponent < 0.6
        })
        // The badge's 1pt ink outline sits between its yellow fill and the inset.
        #expect((spacing...spacing + 2).contains(Int(size.width) - 1 - badgeRight))

        // The icon art (not its transparent canvas) sits with equal space above and below.
        let iconColumn = spacing + 20, height = Int(size.height)
        let artRows = measure.rows(inColumns: iconColumn..<iconColumn + 1) { $0 != fill }.filter { (6..<height - 6).contains($0) }
        let art = try #require(measure.span(artRows))
        #expect(abs(art.lowerBound - (height - 1 - art.upperBound)) <= 1)
    }

    /// The heading's title ink and the sprite art share a vertical centre (within 1pt).
    @Test func menuHeadingCentresTitleOnTheIcon() throws {
        let bundle = try resources()
        let size = CGSize(width: 240, height: 60)
        let image = try render(HGSSMenuHeading(title: "포켓몬", icon: "hgss-menu-pokemon")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color.white).environment(\.hgssAssetBundle, bundle), name: "menu-heading", size: size)
        let measure = PixelMeasure(image)
        let icon = try #require(measure.span(measure.rows(inColumns: 0..<40) { $0.redComponent < 0.97 || $0.greenComponent < 0.97 }))
        let text = try #require(measure.span(measure.rows(inColumns: 54..<200) { $0.redComponent < 0.5 && $0.greenComponent < 0.5 }))
        #expect(abs((icon.lowerBound + icon.upperBound) - (text.lowerBound + text.upperBound)) <= 2)
    }

    @Test func pvpBattleAndRestoredResultRenderOffscreen() throws {
        let bundle = try resources()
        let owner = UUID(), opponent = UUID()
        let pokemon = GamePokemon(species: "Bulbasaur", level: 20)
        let foe = GamePokemon(species: "Charmander", level: 20)
        let encoder = JSONEncoder()
        let ownObject = try JSONSerialization.jsonObject(with: encoder.encode(pokemon))
        let foeObject = try JSONSerialization.jsonObject(with: encoder.encode(foe))
        for status in ["ACTIVE", "VOID", "FINISHED"] {
            let object: [String: Any] = ["id": UUID().uuidString, "turn": 1, "version": 2, "status": status,
                "deadline": Date().addingTimeInterval(60).timeIntervalSinceReferenceDate, "seedCommit": String(repeating: "a", count: 64),
                "participants": [["owner": owner.uuidString, "pokemon": ownObject, "submitted": false],
                                 ["owner": opponent.uuidString, "pokemon": foeObject, "submitted": true]],
                "inventory": ["stacks": ["potion": 2]], "events": []]
            let battle = try JSONDecoder().decode(PvpBattle.self, from: JSONSerialization.data(withJSONObject: object))
            #expect(battle.inventory.quantity(of: .potion) == 2)
            let panel = PvpBattlePanel(battle: battle, owner: owner, inventory: battle.inventory,
                busy: false, feedback: nil, sprite: { _ in nil }, onAction: { _ in }, onRefresh: {}, onClose: {})
                .environment(\.hgssAssetBundle, bundle)
            let image = try render(panel, name: "pvp-\(status.lowercased())", size: CGSize(width: 512, height: 768))
            #expect(image.width == 512 && image.height == 768)
        }
    }

    @Test func invitationInboxRendersEmptyAndPendingOffscreen() throws {
        _ = try resources()
        let owner = UUID()
        let invitation = BattleInvitation(id: UUID(), senderId: UUID(), recipientId: owner,
            senderName: "밤샘트레이너", recipientName: "나", status: .pending,
            createdAt: Date(), expiresAt: Date().addingTimeInterval(300))
        for (name, values) in [("invitation-inbox", [invitation]), ("invitation-empty", [])] {
            let view = BattleInvitationPanel(owner: owner, invitations: values, busy: false, message: nil,
                onSend: { _ in }, onRespond: { _, _ in }, onRefresh: {}, onBack: {})
                .frame(width: 512, height: 384).background(HGSS.aqua).environment(\.colorScheme, .light)
            // Native TextField/ScrollView need AppKit rasterization; ImageRenderer substitutes a yellow unsupported-view tile.
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 512, height: 384)
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let png = try #require(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: artifactDirectory().appendingPathComponent("\(name).png"))
        }
    }

    @Test func updateOfferAndDownloadProgressRenderOffscreen() throws {
        _ = try resources()
        let release = AppUpdateRelease(id: UUID(), version: "0.2.6", buildNumber: 2, minimumOSVersion: "14.0.0", architecture: "universal",
            artifactURL: URL(string: "https://updates.example.test/app.zip")!, artifactBytes: 100, sha256: String(repeating: "a", count: 64),
            edSignature: Data(repeating: 1, count: 64).base64EncodedString(),
            releaseNotes: "교환 장면에서 포켓몬이 Mac에서 나가고 Mac으로 들어옵니다. 0.2.5에서 생긴 근처 교환도 그대로 쓸 수 있습니다. 같은 Wi‑Fi의 트레이너와 메뉴의 교환에서 포켓몬을 바꿀 수 있습니다.")
        var state = AppUpdateDisplayState()
        state.policy = AppUpdatePolicy(decision: .required, currentBuild: 1, minimumSupportedBuild: 2, policyVersion: 1, targetRelease: release)
        state.stage = .available; state.visible = true; state.installationConfigured = true
        try render(HGSSAppUpdateView(state: state, onInstall: {}, onRetry: {}, onLater: {}, onCancel: {}), name: "app-update-required")
        state.stage = .downloading; state.received = 72; state.total = 100
        #expect(state.progress == 0.72)
        try render(HGSSAppUpdateView(state: state, onInstall: {}, onRetry: {}, onLater: {}, onCancel: {}), name: "app-update-progress")
        state.policy = AppUpdatePolicy(decision: .optional, currentBuild: 1, minimumSupportedBuild: 0, policyVersion: 1, targetRelease: release)
        state.stage = .downloading
        for language in AppLanguage.allCases {
            try L10n.with(language) {
                try render(HGSSAppUpdateView(state: state, onInstall: {}, onRetry: {}, onLater: {}, onCancel: {}),
                           name: "\(language.rawValue)-app-update-downloading")
            }
        }
        state.stage = .available
        let optional = HGSSAppUpdateView(state: state, onInstall: {}, onRetry: {}, onLater: {}, onCancel: {}, currentVersion: "0.2.4")
            .environment(\.colorScheme, .light)
        let host = NSHostingView(rootView: optional)
        host.frame = NSRect(x: 0, y: 0, width: 512, height: 384)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let png = try #require(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: artifactDirectory().appendingPathComponent("app-update-available.png"))

        state.installedVersion = "0.2.6"
        #expect(state.canOpenInstalled && !state.canInstall)
        for language in AppLanguage.allCases {
            try L10n.with(language) {
                try render(HGSSAppUpdateView(state: state, onInstall: {}, onRetry: {}, onLater: {}, onCancel: {}, onOpenInstalled: {}),
                           name: "\(language.rawValue)-app-update-open-installed")
            }
        }
        let page = URL(string: "https://pokeailday.vercel.app/#download")!
        var manual = AppUpdateDisplayState()
        manual.policy = AppUpdatePolicy(decision: .optional, currentBuild: 1, minimumSupportedBuild: 0, policyVersion: 0,
            targetRelease: AppUpdateRelease(id: UUID(), version: "0.1.1", buildNumber: 2, minimumOSVersion: "", architecture: "universal",
                artifactURL: page, artifactBytes: 0, sha256: "", edSignature: "", releaseNotes: "새로운 기능", downloadPageURL: page))
        manual.stage = .available; manual.visible = true
        try render(HGSSAppUpdateView(state: manual, onInstall: {}, onRetry: {}, onLater: {}, onCancel: {}), name: "app-update-download-page")
    }

    @Test func learningChoicesAndElementalEffectsFitOffscreen() throws {
        let bundle = try resources()
        let pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(pokemon)) as? [String: Any])
        func move(_ id: Int, _ name: String, _ display: String, _ power: Int, _ pp: Int) -> [String: Any] {
            ["moveId": id, "name": name, "displayName": display, "type": "grass", "damageClass": power == 0 ? "status" : "physical",
             "power": power, "pp": pp, "maxPP": pp, "basePP": pp, "ppUps": 0, "supported": true]
        }
        object["moves"] = [move(33, "Tackle", "몸통박치기", 35, 35), move(45, "Growl", "울음소리", 0, 40),
            move(73, "Leech Seed", "씨뿌리기", 0, 10), move(22, "Vine Whip", "덩굴채찍", 35, 15)]
        object["learning"] = ["catalogVersion": "hgss-battle-v1", "level": 25, "species": 1, "processed": [33,45,73,22],
            "pending": [move(75, "Razor Leaf", "잎날가르기", 55, 25)]]
        let learned = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: object))
        let pending = try #require(learned.learning?.pending.first)
        try render(MoveLearningPanel(pokemon: learned, move: pending, onLearn: { _, _ in }, onLater: {}), name: "move-learning")
        let catalog = try #require(BattleAnimationCatalog.load(bundle: bundle))
        let image = try pokemonSprite(bundle)
        for (species, level, name, effect) in [
            ("Charmander", 7, "Ember", "flame"), ("Squirtle", 13, "Water Gun", "water"),
            ("Pikachu", 26, "Thunderbolt", "electric"), ("Bulbasaur", 9, "Vine Whip", "leaf"),
            ("Lapras", 32, "Ice Beam", "ice"), ("Kadabra", 40, "Psychic", "psychic"),
        ] {
            let actor = try HGSSBattleFixture.pokemon(species, level: level, moves: [name])
            let value = BattlePresentation(id: UUID(), player: actor, opponent: pokemon, events: [
                .init(kind: "move", side: "player", hpBefore: pokemon.hp, hpAfter: pokemon.hp - 20, maxHP: pokemon.maxHP, move: name),
            ])
            let frame = BattleTimeline(value, catalog: catalog, reducedMotion: false).frame(at: 20)
            #expect(frame.effect == effect)
            try render(HGSSBattleScene(frame: frame, sprite: { _ in image }, bundle: bundle), name: "battle-\(effect)")
        }
    }
    @Test func battleImpactAndRecoveryRenderOffscreen() throws {
        let bundle = try resources()
        let image = try pokemonSprite(bundle)
        let player = try HGSSBattleFixture.pokemon("Bulbasaur", level: 25, moves: ["Tackle"])
        let opponent = try HGSSBattleFixture.pokemon("Bulbasaur", level: 20, moves: ["Tackle"])
        let catalog = try #require(BattleAnimationCatalog.load(bundle: bundle))
        #expect(catalog.profile(for: "Tackle").lunge == 12)
        #expect(catalog.profile(for: "Unknown").lunge == 0)
        #expect(catalog.profile(for: "Wing Attack").effect == "wing")
        let presentation = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: 60, hpAfter: 40, maxHP: 60, move: "Tackle"),
            .init(kind: "recovery", side: "player", hpBefore: 40, hpAfter: 60, maxHP: 70, move: "상처약"),
        ])
        let timeline = BattleTimeline(presentation, catalog: catalog, reducedMotion: false)
        for (name, index) in [("battle-impact", 18), ("battle-recovery", 60)] {
            let frame = timeline.frame(at: index)
            let view = HGSSBattleScene(frame: frame, sprite: { _ in image }, bundle: bundle)
                .environment(\.hgssAssetBundle, bundle)
            try render(view, name: name)
        }
        let wingActor = try HGSSBattleFixture.pokemon("Charizard", level: 36, moves: ["Wing Attack"])
        let wing = BattlePresentation(id: UUID(), player: wingActor, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: 60, hpAfter: 40, maxHP: 60, move: "Wing Attack"),
        ])
        try render(HGSSBattleScene(frame: BattleTimeline(wing, catalog: catalog, reducedMotion: false).frame(at: 24),
            sprite: { _ in image }, bundle: bundle), name: "battle-wing")
        let demo = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
            .init(kind: "move", side: "player", hpBefore: 60, hpAfter: 40, maxHP: 60, move: "Tackle"),
            .init(kind: "move", side: "opponent", hpBefore: 70, hpAfter: 55, maxHP: 70, move: "Tackle"),
        ])
        let demoTimeline = BattleTimeline(demo, catalog: catalog, reducedMotion: false)
        let indices = Array(stride(from: 0, through: demoTimeline.totalFrames, by: 4))
        let gifURL = try artifactDirectory().appendingPathComponent("battle-demo.gif")
        let destination = try #require(CGImageDestinationCreateWithURL(gifURL as CFURL, "com.compuserve.gif" as CFString, indices.count, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for index in indices {
            let frame = demoTimeline.frame(at: index)
            let view = VStack(spacing: 0) {
                HGSSBattleScene(frame: frame, sprite: { _ in image }, bundle: bundle)
                HGSSBattleCommandScreen(mode: .waiting)
            }.frame(width: 512, height: 768).background(HGSS.paper).environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let cg = try #require(renderer.cgImage)
            CGImageDestinationAddImage(destination, cg,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 4.0 / 60]] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(destination))
    }
    @Test func shopPriceAndEndingShareTheFirstLineWhenTheyFit() throws {
        try L10n.with(.korean) {
            let bundle = try resources()
            let font = try #require(NSFont(name: "Galmuri11-Regular", size: HGSS.ds(10)))
            // The window spans the screen (2026-12-06); its text starts `dialogueInset` in from each edge.
            let textWidth = HGSS.Metrics.canvas.width - 2 * HGSS.Metrics.dialogueInset
            func fits(_ line: String) -> Bool {
                (line as NSString).size(withAttributes: [.font: font]).width <= textWidth
            }
            func screen(_ prompt: String, mode: HGSSShopScreen.Mode) -> some View {
                HGSSShopScreen(mode: mode, money: 300, visible: [], selected: nil, returnSelected: false,
                    page: 0, pageCount: 1, quantity: 1, prompt: prompt, productDescription: nil, confirmYes: true,
                    onSlot: { _ in }, onPage: { _ in }, onBack: {}, onStep: { _ in }, onBuy: {}, onYes: {}, onNo: {})
                    .environment(\.hgssAssetBundle, bundle)
            }
            let dialogue = CGRect(x: HGSS.Metrics.dialogueInset, y: 16, width: textWidth, height: 64)
            for offer in StoreCatalog.offers {
                for quantity in [1, 99] {
                    let item = offer.item.displayName
                    let total = offer.price * quantity
                    let priceLine = "\(item) \(quantity)개, \(total)원이에요."
                    let whole = priceLine + " 괜찮을까요?"
                    let reference = !fits(whole) && fits(priceLine) ? priceLine + "\n괜찮을까요?" : whole
                    let prompt = HGSSCurrency.yen.confirmation(item: item, quantity: quantity, total: total)
                    let view = screen(prompt, mode: .confirm)
                    let actual: CGImage
                    if offer.item == .pokeBall && quantity == 1 {
                        actual = try render(view, name: "shop-poke-ball-confirm-ko")
                    } else {
                        actual = try #require(ImageRenderer(content: view).cgImage)
                    }
                    let expected = try #require(ImageRenderer(content: screen(reference, mode: .message(reference))).cgImage)
                    let actualText = try #require(actual.cropping(to: dialogue))
                    let expectedText = try #require(expected.cropping(to: dialogue))
                    #expect(NSBitmapImageRep(cgImage: actualText).representation(using: .png, properties: [:])
                            == NSBitmapImageRep(cgImage: expectedText).representation(using: .png, properties: [:]),
                            "\(item) × \(quantity)")
                }
            }
        }
    }

    /// docs/specs/2026-11-30-lounge-frontier-bp.md: the BP confirmation shows its whole two-line question, no longer
    /// squeezed into one line ending in "…", and the prize description sits in the bottom window as in the original
    /// (2026-12-03).
    @Test func bpConfirmationShowsTheWholeQuestionAndTheDescriptionBelow() throws {
        try L10n.with(.korean) {
            let bundle = try resources()
            func screen(description: String?) -> some View {
                HGSSShopScreen(mode: .confirm, money: 300, visible: [], selected: nil, returnSelected: false,
                    page: 0, pageCount: 1, quantity: 1,
                    prompt: HGSSCurrency.battlePoints.confirmation(item: "기합의머리띠", quantity: 1, total: 48),
                    productDescription: description, confirmYes: true,
                    onSlot: { _ in }, onPage: { _ in }, onBack: {}, onStep: { _ in }, onBuy: {}, onYes: {}, onNo: {},
                    currency: .battlePoints)
                    .environment(\.hgssAssetBundle, bundle)
            }
            let actual = try render(screen(description: "지니게 하는 도구. 기절할 공격을 받아도 가끔 HP 1로 버틴다."),
                                    name: "exchange-bp-confirm-held-item")
            let expected = try #require(ImageRenderer(content: screen(description: nil)).cgImage)
            let dialogue = CGRect(x: 0, y: 0, width: 512, height: 96)
            let actualText = try #require(actual.cropping(to: dialogue))
            let expectedText = try #require(expected.cropping(to: dialogue))
            #expect(NSBitmapImageRep(cgImage: actualText).representation(using: .png, properties: [:])
                    == NSBitmapImageRep(cgImage: expectedText).representation(using: .png, properties: [:]))
            let bottom = CGRect(x: 16, y: 288, width: 480, height: 96)
            let withDescription = try #require(actual.cropping(to: bottom))
            let withoutDescription = try #require(expected.cropping(to: bottom))
            #expect(NSBitmapImageRep(cgImage: withDescription).representation(using: .png, properties: [:])
                    != NSBitmapImageRep(cgImage: withoutDescription).representation(using: .png, properties: [:]))
        }
    }

    @Test func itemConfirmationAndEmptyActionsFitTheDSCanvas() throws {
        let bundle = try resources()
        for enabled in [true, false] {
            let view = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
                entries: [.init(item: .hyperPotion, detail: HGSSCurrency.yen.amount(1200), explanation: "보유 ×2 · 배지 3 / Lv.20",
                    actionTitle: enabled ? "1개 구입" : "잠김", canAct: enabled)],
                money: 3000, notice: nil, emptyMessage: "상품이 없습니다.", emptyAction: nil,
                onCancel: {}, action: { _ in }, showsAction: true)
                .environment(\.hgssAssetBundle, bundle)
            try render(view, name: enabled ? "item-confirmation" : "item-confirmation-disabled")
        }
        for (name, maximum, quantity, confirming) in [("shop-quantity", 15, 1, false), ("shop-quantity-single", 1, 1, false), ("shop-quantity-confirm", 15, 11, true)] {
            let view = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
                entries: [.init(item: .iceHeal, detail: HGSSCurrency.yen.amount(1200), explanation: "설명", actionTitle: "1개 구입", canAct: true,
                    maximumQuantity: maximum, unitPrice: 1200, heldQuantity: 3)],
                money: 18000, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
                quantity: quantity, confirmingQuantity: confirming, showsAction: true)
                .environment(\.hgssAssetBundle, bundle)
            let image = try render(view, name: name)
            // User report 2026-12-06: the question window had gaps on both sides; it spans the screen like the bag's.
            try expectEdgeToEdgeWindow(image, top: true, name)
            if confirming { try expectEdgeToEdgeWindow(image, top: false, name) }
        }
        // Battle Frontier exchange: the same screen paid in BP, with the widest balance (9999 BP).
        for (name, confirming) in [("exchange-bp", false), ("exchange-bp-confirm", true)] {
            let view = HGSSItemBrowser(categories: [.technicalMachines], category: .constant(.technicalMachines),
                entries: [.init(item: .tm26, detail: HGSSCurrency.battlePoints.amount(80), explanation: MoveInformation.catalog.first { $0.id == 89 }?.localizedDescription ?? "", actionTitle: L10n.t("1개 교환"),
                    canAct: true, maximumQuantity: 99, unitPrice: 80, heldQuantity: 0)],
                money: 9_999, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
                currency: .battlePoints, quantity: 99, confirmingQuantity: confirming, showsAction: true)
                .environment(\.hgssAssetBundle, bundle)
            try render(view, name: name)
        }
        // The left counter's longest prize description (Choice Specs) in the same quantity box.
        let prize = HGSSItemBrowser(categories: [.items], category: .constant(.items),
            entries: [.init(item: .choiceSpecs, detail: HGSSCurrency.battlePoints.amount(48), explanation: InventoryItem.choiceSpecs.shopUsageDescription,
                actionTitle: L10n.t("1개 교환"), canAct: true, maximumQuantity: 99, unitPrice: 48, heldQuantity: 0)],
            money: 9_999, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
            currency: .battlePoints, quantity: 99, confirmingQuantity: false, showsAction: true)
            .environment(\.hgssAssetBundle, bundle)
        try render(prize, name: "exchange-bp-longest-prize")
        let refused = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
            entries: Array(InventoryItem.allCases.prefix(8)).map { .init(item: $0, detail: HGSSCurrency.yen.amount(1200), explanation: "설명", actionTitle: "잠김", canAct: false,
                refusal: "아직 살 수 없는 상품이에요.", requirement: "배지 2개 · 대표 포켓몬 Lv.8 이상") },
            money: 18000, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in }, showsAction: true)
            .environment(\.hgssAssetBundle, bundle)
        try render(refused, name: "shop-message")
        for hasShop in [true, false] {
            let view = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
                entries: [], money: hasShop ? nil : 0, notice: nil,
                emptyMessage: "이 포켓에는 도구가 없습니다. 다른 포켓을 확인하거나 상점에서 구입하세요.",
                emptyAction: hasShop ? {} : nil, onCancel: {}, action: { _ in })
                .environment(\.hgssAssetBundle, bundle)
            try render(view, name: hasShop ? "item-empty-bag" : "item-empty-shop")
        }
    }

    @Test func shopShowsDistinctProductEffectsWhenQuantityOpensInBothLayouts() throws {
        let artwork = try resources()
        let descriptionArea = CGRect(x: 40, y: 48, width: 376, height: 36)
        for language in [AppLanguage.korean, .english] {
            try L10n.with(language) {
                let descriptions = StoreCatalog.offers.map { $0.item.shopUsageDescription }
                #expect(descriptions.allSatisfy { !$0.isEmpty })
                #expect(Set(descriptions).count == StoreCatalog.offers.count)

                for (style, bundle) in [("artwork", artwork), ("fallback", Bundle.main)] {
                    var renderedDescriptions: [Data] = []
                    for item in [InventoryItem.greatBall, .revivalHerb] {
                        let view = HGSSItemBrowser(categories: InventoryCategory.shopPockets, category: .constant(.balls),
                            entries: [.init(item: item, detail: HGSSCurrency.yen.amount(600), explanation: "구매 조건", actionTitle: "구입", canAct: true,
                                maximumQuantity: 5, unitPrice: 600)],
                            money: 3000, notice: nil, emptyMessage: "", emptyAction: nil, onCancel: {}, action: { _ in },
                            showsAction: true)
                            .environment(\.hgssAssetBundle, bundle)
                        let image = try render(view, name: "shop-quantity-description-\(language)-\(style)-\(item.rawValue)")
                        let crop = try #require(image.cropping(to: style == "artwork" ? descriptionArea : CGRect(x: 0, y: 192, width: 512, height: 192)))
                        let pixels = try #require(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
                        renderedDescriptions.append(pixels)
                    }
                    #expect(renderedDescriptions[0] != renderedDescriptions[1])
                }
            }
        }
    }

    @Test func itemScreensFitTheDSCanvas() throws {
        let bundle = try resources()
        let bagItems: [InventoryItem] = [.potion, .superPotion, .hyperPotion, .maxPotion, .antidote, .iceHeal]
        let shopItems = StoreCatalog.offers.dropFirst(6).prefix(6).map(\.item)
        for isShop in [false, true] {
            let view = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
                entries: (isShop ? shopItems : bagItems).map { .init(item: $0, detail: isShop ? HGSSCurrency.yen.amount(1200) : "×12",
                    explanation: "포켓몬이나 기술을 골라 사용하세요.", actionTitle: "사용", canAct: true) },
                money: isShop ? 3000 : nil, notice: nil, emptyMessage: "도구가 없습니다.",
                emptyAction: nil, onCancel: {}, action: { _ in })
            if isShop { try render(view.environment(\.hgssAssetBundle, Bundle.main), name: "shop-fallback") }
            let image = try render(view.environment(\.hgssAssetBundle, bundle), name: isShop ? "shop" : "bag")
            let bitmap = NSBitmapImageRep(cgImage: image)
            // The shop samples the blank space between the icon and name in both columns.
            for x in isShop ? [80, 336] : [240] {
                for y in [90, 170, 250] {
                    let color = try #require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    #expect(color.redComponent > 0.95 && color.greenComponent > 0.95 && color.blueComponent > 0.95)
                }
            }
        }
    }

    @Test func summaryFitsTheDSCanvas() throws {
        let bundle = try resources()
        let pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        let view = PartyPokemonSummaryView(pokemon: pokemon, sprite: try pokemonSprite(bundle), isActive: false,
            onBack: {}, onHeal: {}, onChooseActive: {}, canChooseActive: true, page: .stats)
        try render(view, name: "summary-stats")
    }

    @Test func everySummaryPageKeepsFooterAndMetadataInsideCanvasWhileEvolutionWaits() throws {
        let bundle = try resources()
        var pokemon = GamePokemon(species: "Bulbasaur", level: 16)
        pokemon.status = .poison; pokemon.heldItem = "oran-berry"
        pokemon.ability = GameAbility(catalogVersion: "local-abilities-v1", dexNumber: 1, slot: 1, abilityId: 65,
                                      identifier: "overgrow", displayName: "심록", supported: true)
        let sprite = try #require(HGSSBattleSpriteStore.image(name: pokemon.name, back: false, bundle: bundle))
        for page in PartyPokemonSummaryView.SummaryPage.allCases {
            let view = PartyPokemonSummaryView(pokemon: pokemon, sprite: sprite, isActive: true,
                onBack: {}, onHeal: {}, onChooseActive: {}, canChooseActive: true, page: page)
                .environment(\.hgssAssetBundle, bundle)
            let image = try render(view, name: "summary-evolution-\(page.rawValue)")
            let bitmap = NSBitmapImageRep(cgImage: image)
            var footerBlue = 0
            for y in 344..<380 { for x in 0..<512 {
                if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.blueComponent > c.redComponent + 0.15 { footerBlue += 1 }
            } }
            // The original "능력" page and Unown's forms page are top screens; only the touch-screen pages carry Cancel.
            if page != .stats && page != .forms { #expect(footerBlue > 1000, "Summary footer disappeared on \(page.rawValue)") }
        }
    }

    @Test func moveReceiptCoversAnAlreadyOpenPartyMenu() throws {
        let bundle = try resources()
        let team = [("Bulbasaur", 1), ("Eevee", 133), ("Vaporeon", 134), ("Eevee", 133), ("Bulbasaur", 1), ("Vaporeon", 134)]
        let icons = try team.map { member in
            try #require(bundle.url(forResource: "menu-\(member.1)", withExtension: "png").flatMap(NSImage.init(contentsOf:)))
        }
        func scene(menu: Bool) -> some View {
            VStack(spacing: 0) {
                HGSSPartyGrid(maximum: team.count, height: 328) { index in
                    // A fixed ID per slot: gender follows the ID, and the two renders are compared pixel for pixel.
                    var pet = GamePokemon(species: team[index].0, level: 18, id: UUID(uuidString: "00000000-0000-0000-0000-00000000010\(index)")!)
                    if [0, 1, 2, 5].contains(index) { pet.hp = 0 }
                    return HGSSPartyCard(pokemon: pet, isSelected: index == 2, isActive: index == 0, isLead: index == 0) {
                        Image(nsImage: icons[index]).resizable().interpolation(.none).scaledToFit().frame(width: 64, height: 64)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if menu {
                        HGSSPartyContextMenu(options: [.summary, .swap, .nickname, .quit], selectedIndex: 0) { _ in }
                    }
                }
                HGSSPromptBar(text: "포켓몬을 선택해 주세요.", onBack: {})
            }
            .frame(width: 512, height: 384)
            .environment(\.hgssAssetBundle, bundle)
            .panelModal(isPresented: true) {
                VStack(spacing: 0) {
                    Spacer()
                    HGSSDialogueWindow(text: "그리고...", showsContinue: true)
                }
            }
        }
        let control = scene(menu: false).environment(\.colorScheme, .light).buttonStyle(HGSSButtonStyle())
        let baseline = try #require(ImageRenderer(content: control).cgImage)
        let shown = try render(scene(menu: true), name: "party-learning-result")
        let expected = PixelMeasure(baseline), actual = PixelMeasure(shown)
        var differences = 0
        for y in stride(from: 100, to: 288, by: 4) {
            for x in stride(from: 344, to: 504, by: 4) where actual.color(x: x, y: y) != expected.color(x: x, y: y) {
                differences += 1
            }
        }
        #expect(differences == 0)
    }

    @Test func fullPartyFitsWithoutCompressingSlots() throws {
        let bundle = try resources()
        let iconURL = try #require(bundle.url(forResource: "menu-1", withExtension: "png"))
        let sprite = try #require(NSImage(contentsOf: iconURL))
        var pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        pokemon.hp = 12
        let view = VStack(spacing: 0) {
            HGSSPartyGrid(maximum: 6) { index in
                HGSSPartyCard(pokemon: pokemon, isSelected: index == 0, isActive: index == 0, isLead: index == 0) {
                    Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit().frame(width: 64, height: 64)
                }
            }
            Spacer(minLength: 0)
            HGSSPromptBar(text: "포켓몬을 선택해 주세요.", onBack: {})
        }
        .background(HGSS.aqua).environment(\.hgssAssetBundle, bundle)
        try render(view, name: "party")
    }

    @Test func keyboardHelpFitsTheGameCanvasOffscreen() throws {
        _ = try resources()
        try render(HGSSKeyboardHelp(onClose: {}), name: "keyboard-help")
    }

    @Test func gameShellKeepsTheFullCanvasOffscreen() throws {
        let bundle = try resources()
        let sprite = try pokemonSprite(bundle)
        let pokemon = GamePokemon(species: "Bulbasaur", level: 25)
        let party = VStack(spacing: 0) {
            HGSSPartyGrid(maximum: 6) { index in
                HGSSPartyCard(pokemon: pokemon, isSelected: index == 0, isActive: index == 0, isLead: index == 0) {
                    Image(nsImage: sprite).resizable().interpolation(.none).scaledToFit().frame(width: 64, height: 64)
                }
            }
            Spacer(minLength: 0)
            HGSSPromptBar(text: "포켓몬을 선택해 주세요.", onBack: {})
        }.background(HGSS.aqua).environment(\.hgssAssetBundle, bundle)
        let shell = HGSSGameShell(onClose: {}) { party }
        let image = try render(shell, name: "game-panel-party", size: HGSSGameShell<EmptyView>.size)
        let bitmap = NSBitmapImageRep(cgImage: image)
        let title = try #require(bitmap.colorAt(x: 169, y: 12)?.usingColorSpace(.deviceRGB))
        #expect(title.greenComponent < 0.4)
        let canvas = try #require(bitmap.colorAt(x: 165, y: 219)?.usingColorSpace(.deviceRGB))
        #expect(canvas.greenComponent > 0.7)
        let items: [InventoryItem] = [.potion, .superPotion, .hyperPotion, .maxPotion, .antidote, .iceHeal]
        let shop = HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
            entries: items.map { .init(item: $0, detail: HGSSCurrency.yen.amount(1200), explanation: "포켓몬이나 기술을 골라 사용하세요.",
                                      actionTitle: "구입", canAct: true) },
            money: 3000, notice: nil, emptyMessage: "도구가 없습니다.", emptyAction: nil, onCancel: {}, action: { _ in })
            .environment(\.hgssAssetBundle, bundle)
        let shopImage = try render(HGSSGameShell(onClose: {}) { shop }, name: "game-panel-shop", size: HGSSGameShell<EmptyView>.size)
        let shopBitmap = NSBitmapImageRep(cgImage: shopImage)
        let shopTitle = try #require(shopBitmap.colorAt(x: 270, y: 20)?.usingColorSpace(.deviceRGB))
        #expect(shopTitle.greenComponent < 0.4)
    }

    /// Korean/English captures for manual layout review (`docs/generated/hgss-audit/{ko,en}-*.png`).
    @Test(arguments: AppLanguage.allCases) func localizedScreensRenderOffscreen(_ language: AppLanguage) throws {
        let bundle = try resources()
        let prefix = language.rawValue
        try L10n.with(language) {
            try renderLanguageSettings(prefix: prefix)
            var pokemon = GamePokemon(species: "Charmeleon", level: 32)
            pokemon.status = .paralysis
            let sprite = try #require(HGSSBattleSpriteStore.image(name: pokemon.name, back: false, bundle: bundle))
            for page in PartyPokemonSummaryView.SummaryPage.allCases {
                try render(PartyPokemonSummaryView(pokemon: pokemon, sprite: sprite, isActive: true, onBack: {}, onHeal: {},
                    onChooseActive: {}, canChooseActive: true, page: page)
                    .environment(\.hgssAssetBundle, bundle), name: "\(prefix)-summary-\(page.rawValue)")
            }
            let items: [InventoryItem] = [.paralyzeHeal, .superPotion, .hyperPotion, .revivalHerb, .maxEther, .ppUp]
            try render(HGSSItemBrowser(categories: InventoryCategory.allCases, category: .constant(.medicine),
                entries: items.map { .init(item: $0, detail: "×3", explanation: $0.effectDescription,
                    actionTitle: L10n.t("사용한다"), canAct: true) },
                money: 3000, notice: nil, emptyMessage: L10n.t("도구가 없습니다."), emptyAction: nil, onCancel: {}, action: { _ in })
                .environment(\.hgssAssetBundle, bundle), name: "\(prefix)-bag")
            let player = try HGSSBattleFixture.pokemon("Charmeleon", level: 32, moves: ["Smokescreen", "Dragon Rage", "Scary Face", "Fire Fang"])
            let opponent = try HGSSBattleFixture.pokemon("Butterfree", level: 30, moves: ["Confusion"])
            let catalog = try #require(BattleAnimationCatalog.load(bundle: bundle))
            let battle = BattlePresentation(id: UUID(), player: player, opponent: opponent, events: [
                .init(kind: "move", side: "player", hpBefore: 60, hpAfter: 40, maxHP: 60, move: "Fire Fang"),
            ])
            let frame = BattleTimeline(battle, catalog: catalog, reducedMotion: false).frame(at: 30)
            for (name, mode) in [("main", HGSSBattleCommandScreen.Mode.main), ("moves", .moves)] {
                try render(VStack(spacing: 0) {
                    HGSSBattleScene(frame: frame, sprite: { _ in sprite }, bundle: bundle)
                    HGSSBattleCommandScreen(mode: mode, moves: player.moves, partyCount: 3)
                }.background(HGSS.paper).environment(\.hgssAssetBundle, bundle), name: "\(prefix)-battle-\(name)", size: CGSize(width: 512, height: 768))
            }
            try render(HGSSKeyboardHelp(onClose: {}), name: "\(prefix)-keyboard-help")
            let notes = try #require(AppVersionNotice.notes(for: "0.1.1"))
            try render(HGSSVersionNoticeView(version: "0.1.1", lines: notes, onDismiss: {}), name: "\(prefix)-version-notice")
            let longNotes = try #require(AppVersionNotice.notes(for: "0.1.15"))
            try render(HGSSVersionNoticeView(version: "0.1.15", lines: longNotes, onDismiss: {}), name: "\(prefix)-version-notice-long")
            let latestNotes = try #require(AppVersionNotice.notes(for: "0.4.6"))
            try render(HGSSVersionNoticeView(version: "0.4.6", lines: latestNotes, onDismiss: {}), name: "\(prefix)-version-notice-0.4.6")
        }
    }

    /// The local-only settings screen (as in `PetView.accountContent`) with each language choice selected.
    /// Trainer Card (spec 2026-11-21): original layers at DS size, both card sides, and the intro questions.
    @Test func trainerCardRendersBothSidesAndTheSetupQuestions() throws {
        let bundle = try resources()
        for name in ["card-front-0", "card-back-0", "lower-background", "badge-case-johto-kanto", "card-trainer-male", "card-trainer-female"] {
            #expect(HGSSTrainerCardArt.image(name, bundle: bundle)?.size == CGSize(width: 256, height: 192))
        }
        #expect(HGSSTrainerCardArt.image("intro-female", bundle: bundle)?.size == CGSize(width: 64, height: 128))
        var game = TrainerGame()
        game.setTrainer(name: "금빛은빛하트골", appearance: .female, id: UUID(uuidString: "9E3A6C51-0000-0000-0000-000000000000")!)
        game.chooseLocalStarter("Squirtle", seed: 1, now: Date(timeIntervalSince1970: 1_795_000_000))
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as? [String: Any])
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            [GymBadge.boulder, .cascade, .soul].map { EarnedGymBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 1_795_100_000)) }))
        game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        let trainer = try #require(game.trainer)
        let front = try render(HGSSTrainerCardScreen(game: game, trainer: trainer, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-front")
        let back = try render(HGSSTrainerCardScreen(game: game, trainer: trainer, startsOnBack: true, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-back")
        let badges = try render(HGSSTrainerCardScreen(game: game, trainer: trainer, startsOnBadges: true, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-badges")
        #expect(front.dataProvider?.data != back.dataProvider?.data)
        #expect(front.dataProvider?.data != badges.dataProvider?.data)
        // A release save with four badges: the first row of the case is filled, nothing else.
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            [GymBadge.boulder, .cascade, .thunder, .rainbow].map { EarnedGymBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 1_795_100_000)) }))
        let fourBadges = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        try render(HGSSTrainerCardScreen(game: fourBadges, trainer: trainer, startsOnBadges: true, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-four-badges")
        try render(HGSSTrainerCardScreen(game: fourBadges, trainer: trainer, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-four-badges-front")
        // Eight Kanto badges and three Johto ones: the Johto strip above the Kanto strip, both clear of the buttons.
        json["earnedGymBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            GymBadge.allCases.map { EarnedGymBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 1_795_100_000)) }))
        json["earnedJohtoBadges"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
            JohtoGymBadge.allCases.prefix(3).map { EarnedJohtoBadge(badge: $0, earnedAt: Date(timeIntervalSince1970: 1_795_200_000)) }))
        let johtoBadges = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
        try render(HGSSTrainerCardScreen(game: johtoBadges, trainer: trainer, startsOnBadges: true, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-johto-badges")
        try expectEdgeToEdgeWindow(try render(HGSSTrainerSetupFlow(current: nil, onCommit: { _, _ in true }, onCancel: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-setup-appearance"), top: false, "trainer-setup-appearance")
        L10n.with(.korean) {
            #expect(HGSSTrainerSetupFlow.line(.confirmName, appearance: .male, name: "금빛") == "너의 이름은 금빛이구나?")
            #expect(HGSSTrainerSetupFlow.line(.confirmName, appearance: .male, name: "하나") == "너의 이름은 하나구나?")
        }
    }

    /// Nearby battle (spec 2026-11-28): the card back's LINK BATTLES band (DS y 64…80) prints the total W and L.
    @Test func theBackShowsLinkBattleWinsAndLosses() throws {
        let bundle = try resources()
        var game = TrainerGame()
        game.setTrainer(name: "금빛", appearance: .male, id: UUID(uuidString: "9E3A6C51-0000-0000-0000-000000000000")!)
        let trainer = try #require(game.trainer)
        let fresh = try render(HGSSTrainerCardScreen(game: game, trainer: trainer, startsOnBack: true, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-back-no-link-battles")
        let peer = try JSONDecoder().decode(TradeTrainer.self, from: Data(#"{"id":"0B7F2E10-0000-0000-0000-000000000000","name":"하나","appearance":"female"}"#.utf8))
        for index in 0..<15 {
            game.recordLinkBattle(id: UUID(), peer: peer, outcome: index < 12 ? .win : .loss, at: Date(timeIntervalSince1970: 1_795_000_000))
        }
        #expect(game.linkBattleTotals.wins == 12 && game.linkBattleTotals.losses == 3)
        let played = try render(HGSSTrainerCardScreen(game: game, trainer: trainer, startsOnBack: true, onEdit: {}, onClose: {})
            .environment(\.hgssAssetBundle, bundle), name: "trainer-card-back-link-battles")
        func band(_ image: CGImage) throws -> Data? {
            let crop = try #require(image.cropping(to: CGRect(x: HGSS.ds(120), y: HGSS.ds(64), width: HGSS.ds(122), height: HGSS.ds(16))))
            return NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:])
        }
        #expect(try band(fresh) != band(played))
    }

    /// 통신 chooser (spec 2026-11-28): the heading, the two rows and the prompt bar fit in both languages.
    @Test(arguments: AppLanguage.allCases) func communicationMenuRenders(_ language: AppLanguage) throws {
        let bundle = try resources()
        try L10n.with(language) {
            // The menu registers keyboard input through an NSView, which ImageRenderer draws as a placeholder.
            for pending in [false, true] {
                let host = NSHostingView(rootView: HGSSCommunicationMenu(pending: pending ? .battle : nil, sender: pending ? "은빛하트골드친" : nil, onTrade: {}, onBattle: {}, onBack: {})
                    .background(HGSS.aqua).environment(\.hgssAssetBundle, bundle))
                host.frame = NSRect(x: 0, y: 0, width: 512, height: 384)
                host.layoutSubtreeIfNeeded()
                let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                let image = try #require(rep.cgImage)
                try #require(rep.representation(using: .png, properties: [:]))
                    .write(to: artifactDirectory().appendingPathComponent("communication-\(pending ? "request" : "menu")-\(language.rawValue).png"))
                #expect(image.width >= 512)
            }
        }
    }

    /// Nearby battle (spec 2026-11-28, screens 2–4): the list with scores, the rule windows, the explanation,
    /// the wait for an answer and the incoming request, with the longest name and score.
    @Test(arguments: AppLanguage.allCases) func linkBattleScreenRenders(_ language: AppLanguage) throws {
        let bundle = try resources()
        try L10n.with(language) {
            let suffix = "-\(language.rawValue)"
            @MainActor func screen(_ player: LinkBattleCenterTests.Player, picking: HGSSLinkBattleScreen.Picking? = nil, pages: [String] = []) -> some View {
                HGSSLinkBattleScreen(center: player.center, game: player.game, onClose: {}, picking: picking, pages: pages)
                    .environment(\.hgssAssetBundle, bundle)
            }
            let alone = LinkBattleCenterTests.Player("금빛", party: [("Charizard", 90)])
            alone.center.open()
            try render(screen(alone), name: "link-battle-empty" + suffix)

            let (gold, lyra) = LinkBattleCenterTests.pair(gold: [("Charizard", 90), ("Pikachu", 30), ("Geodude", 30)])
            let longest = LinkBattleCenterTests.Player("은빛하트골드친", party: [("Caterpie", 2)]).card
            let newcomer = LinkBattleCenterTests.Player("Silver", party: [("Caterpie", 2)]).card
            let other = LinkBattleCenterTests.Player("Kris", party: [("Caterpie", 2)]).card
            for _ in 0..<999 {
                for outcome in [LinkBattleOutcome.win, .loss, .draw] {
                    gold.game.recordLinkBattle(id: UUID(), peer: longest, outcome: outcome, at: Date())
                }
            }
            gold.game.recordLinkBattle(id: UUID(), peer: lyra.card, outcome: .win, at: Date())
            gold.link.peerVersions = [longest.id: gold.link.version, newcomer.id: gold.link.version, other.id: "0.1.0 (1)", lyra.card.id: gold.link.version]
            gold.link.onPeers?([gold.card, longest, newcomer, other, lyra.card])
            try render(screen(gold), name: "link-battle-list" + suffix)
            try expectEdgeToEdgeWindow(try render(screen(gold, picking: .level(newcomer)), name: "link-battle-level" + suffix),
                                       top: false, "link-battle-level")
            // One Pokémon: 3vs3 and 6vs6 are dimmed and the cursor starts on Free, over a list with trainers.
            alone.link.peerVersions = gold.link.peerVersions
            alone.link.onPeers?([alone.card, longest, newcomer, other])
            try render(screen(alone, picking: .size(newcomer, .flat)), name: "link-battle-size" + suffix)
            try render(screen(gold, pages: [HGSSLinkBattleScreen.explanation.last!]), name: "link-battle-explanation" + suffix)
            try render(screen(gold, pages: [LinkBattleCenter.partyNeeded(.three)]), name: "link-battle-party-needed" + suffix)
            gold.link.onPeers?([lyra.card])
            gold.center.request(lyra.card, rule: .flat, size: .three)
            PairedBattleLink.flush()
            try expectEdgeToEdgeWindow(try render(screen(gold), name: "link-battle-requesting" + suffix), top: false,
                                       beside: true, "link-battle-requesting")
            try render(screen(lyra), name: "link-battle-incoming" + suffix)
            lyra.center.answer(false)
            PairedBattleLink.flush()
            #expect(gold.center.session?.phase == .ended(.declined))
            try render(screen(gold), name: "link-battle-declined" + suffix)
            gold.center.close(); lyra.center.close()
            let battling = LinkBattleCenterTests.Player("Gold", party: [("Squirtle", 5)])
            battling.game.performLocalCommand(.startGym(.boulder), seed: 1)
            #expect(battling.game.linkBattleBlocker == .battleInProgress)
            try render(screen(battling), name: "link-battle-blocked" + suffix)
        }
    }

    /// A nearby battle on the battle screen (spec 2026-11-28, screen 5): the opening, the wait, the Bag's refusal, the
    /// forfeit question, the accepter's side, each result and a lost connection.
    @Test(arguments: AppLanguage.allCases) func linkBattleBattleScreenRenders(_ language: AppLanguage) throws {
        let bundle = try resources()
        try L10n.with(language) {
            let suffix = "-\(language.rawValue)"
            /// The lower screen as `PetView.battleControls` shows it: commands to choose, disabled while waiting or while
            /// lines are read (with the playback hints), or the forfeit question's YES/NO window.
            enum Lower { case choose, waiting, reading, forfeit(cursor: Int) }
            func screen(_ game: TrainerGame, _ message: String?, _ lower: Lower = .choose) throws -> some View {
                let player = try #require(game.active), opponent = try #require(game.battle?.wild)
                return VStack(spacing: 0) {
                    HGSSBattleScene(frame: LocalBattleIdlePresentation.frame(player: player, opponent: opponent), sprite: { _ in nil },
                                    message: message ?? LocalBattleIdlePresentation.message(for: player), mode: .trainer,
                                    partyCount: game.pokemon.count, battlefieldResource: "battlefield-building-0", bundle: bundle)
                    let choosing = if case .choose = lower { true } else { false }
                    let reading = if case .reading = lower { true } else { false }
                    let waitingHint = if case .waiting = lower { true } else { false }
                    let commands = HGSSBattleCommandScreen(mode: choosing ? .main : .waiting, moves: player.moves, trainerBattle: true,
                                                           partyCount: game.pokemon.count, opponentPartyCount: LinkBattlePresentation.opponentCount(game),
                                                           canAct: choosing, runTitle: L10n.t("도망"),
                                                           message: choosing ? nil : reading ? L10n.t("화면 클릭 · Enter 다음")
                                                               : waitingHint ? L10n.t("잠시 기다려 주세요") : L10n.t("방향키 · Enter 선택"))
                    if case .forfeit(let cursor) = lower {
                        HGSSLinkForfeitConfirmation(backdrop: commands, onYes: {}, onNo: {}, cursor: cursor)
                    } else {
                        commands
                    }
                }.background(HGSS.paper).environment(\.hgssAssetBundle, bundle)
            }
            let size = CGSize(width: 512, height: 768)
            let (gold, lyra) = try LinkBattleScreenTests.battling()
            let goldGame = try #require(gold.center.engine?.viewerGame), lyraGame = try #require(lyra.center.engine?.viewerGame)
            let challenge = { (name: String) in BattleEntranceTimeline.challengeMessage(gymId: LinkBattlePresentation.trainerArt(lyra.card), name: name) }
            try render(screen(goldGame, challenge("Lyra"), .reading), name: "link-battle-opening" + suffix, size: size)
            try render(screen(lyraGame, nil), name: "link-battle-accepter" + suffix, size: size)
            try render(screen(goldGame, LinkBattlePresentation.communicating, .waiting), name: "link-battle-waiting" + suffix, size: size)
            try render(screen(goldGame, LinkBattlePresentation.itemsCannotBeUsed), name: "link-battle-items" + suffix, size: size)
            try render(screen(goldGame, LinkBattlePresentation.forfeitQuestion, .forfeit(cursor: 1)), name: "link-battle-forfeit" + suffix, size: size)
            try render(screen(goldGame, LinkBattlePresentation.forfeitQuestion, .forfeit(cursor: 0)), name: "link-battle-forfeit-yes" + suffix, size: size)
            let forfeited = LinkBattlePresentation.resultPages(.win, peer: gold.card, me: "Lyra", peerForfeited: true)
            try render(screen(lyraGame, forfeited[0], .reading), name: "link-battle-forfeited" + suffix, size: size)
            for outcome in [LinkBattleOutcome.win, .loss, .draw] {
                let line = LinkBattlePresentation.resultPages(outcome, peer: lyra.card, me: "Gold", peerForfeited: false)[0]
                try render(screen(goldGame, line, .reading), name: "link-battle-result-\(outcome.rawValue)" + suffix, size: size)
            }
            // The first recorded battle, read through the message box as the battle screen does (result, then the
            // Trainer Card line).
            let (first, firstPeer) = LinkBattleCenterTests.pair()
            let finished = try LinkBattleScreenTests.finishedBattle(first, firstPeer)
            let firstGame = try #require(first.center.engine?.viewerGame)
            let pageCount = LinkBattlePresentation.endingPages(finished, me: "Gold", firstRecord: first.center.savedFirstRecord).count
            var reading = LinkBattlePlayback()
            for index in 0..<pageCount {
                let line = LinkBattlePresentation.message(finished, playback: reading, me: "Gold", firstRecord: first.center.savedFirstRecord)
                try render(screen(firstGame, line, .reading), name: "link-battle-record-notice-\(index)" + suffix, size: size)
                _ = reading.advance(endingPages: pageCount)
            }
            // Seven-character names, the longest a trainer name takes.
            let long = language == .korean ? ("은빛하트골드친", "금빛하트골드친") : ("WWWWWWW", "MMMMMMM")
            let longPeer = LinkBattleCenterTests.Player(long.0, party: [("Caterpie", 2)]).card
            try render(screen(goldGame, challenge(long.0), .reading), name: "link-battle-opening-long" + suffix, size: size)
            try render(screen(goldGame, LinkBattlePresentation.resultPages(.draw, peer: longPeer, me: long.1, peerForfeited: false)[0], .reading),
                       name: "link-battle-result-long" + suffix, size: size)
            gold.link.disconnect()
            let session = try #require(lyra.center.session)
            try render(screen(lyraGame, LinkBattlePresentation.message(session, playback: LinkBattlePlayback(), me: "Lyra"), .reading),
                       name: "link-battle-disconnected" + suffix, size: size)
        }
    }

    /// Nearby battle entries (spec 2026-11-28, screen 4-1): the HGSS party screen in its ENTER context for each size,
    /// with none, some and all entered, the ENTER and NO ENTRY menus, the limit message and the wait for the other side.
    @Test(arguments: AppLanguage.allCases) func linkBattleEntryScreenRenders(_ language: AppLanguage) throws {
        let bundle = try resources()
        try L10n.with(language) {
            let suffix = "-\(language.rawValue)"
            // Fixed IDs: gender follows the ID, so Korean and English renders match.
            let team = [("Ivysaur", 88, 2), ("Pikachu", 30, 25), ("Magikarp", 12, 129), ("Mankey", 25, 56), ("Geodude", 60, 74), ("Zubat", 40, 41)]
            let party = team.enumerated().map { index, member in
                GamePokemon(species: member.0, level: member.1, id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(index)")!)
            }
            let icons = try Dictionary(uniqueKeysWithValues: team.map { member in
                (member.0, try #require(bundle.url(forResource: "menu-\(member.2)", withExtension: "png").flatMap(NSImage.init(contentsOf:))))
            })
            func screen(_ party: [GamePokemon], _ size: LinkBattleSize, rule: LinkBattleRule = .single, waiting: Bool = false,
                        entries: [Int]? = nil, message: String? = nil, cursor: Int = 0, menuOpen: Bool = false, summaryOpen: Bool = false) -> some View {
                HGSSLinkBattleEntryScreen(party: party, size: size, rule: rule, waiting: waiting,
                                          menuIcon: { icons[$0] },
                                          onConfirm: { _ in }, onCancel: {}, entries: entries, message: message, cursor: cursor,
                                          menuOpen: menuOpen, summaryOpen: summaryOpen)
                    .environment(\.hgssAssetBundle, bundle)
            }
            let four = Array(party.prefix(4))
            try render(screen(four, .three, cursor: 0, menuOpen: true), name: "link-battle-entry-three-none" + suffix)
            try render(screen(four, .three, entries: [2, 0], cursor: 2, menuOpen: true), name: "link-battle-entry-three-some" + suffix)
            try render(screen(four, .three, entries: [0, 1, 2], cursor: 4), name: "link-battle-entry-three-all" + suffix)
            try render(screen(four, .three, entries: [0, 1, 2], message: HGSSLinkBattleEntryScreen.tooMany, cursor: 3),
                       name: "link-battle-entry-three-too-many" + suffix)
            try render(screen(party, .six, rule: .flat), name: "link-battle-entry-six-flat" + suffix)
            try render(screen(party, .free, entries: [4], cursor: 5, menuOpen: true), name: "link-battle-entry-free-some" + suffix)
            try render(screen(party, .free, entries: [5, 4, 3, 2, 1, 0], cursor: 6), name: "link-battle-entry-free-all" + suffix)
            try render(screen(party, .free, waiting: true, entries: [1, 0]), name: "link-battle-entry-waiting" + suffix)
            try render(screen(four, .three, entries: [1, 3], cursor: 4), name: "link-battle-entry-three-confirm-dimmed" + suffix)
            try render(screen(party, .six, rule: .flat, summaryOpen: true), name: "link-battle-entry-summary" + suffix)
        }
    }

    /// Nearby trade (spec 2026-11-22): the list of trainer cards, an incoming request, and the pair being confirmed.
    @Test func tradeScreenRendersTheListTheRequestAndTheOffers() throws {
        let bundle = try resources()
        func player(_ name: String, _ look: TrainerProfile.Appearance, _ id: String, party: [String]) throws -> TradeCenterTests.Player {
            let player = TradeCenterTests.Player(name, starter: party[0], seed: 3)
            var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(player.game)) as? [String: Any])
            json["trainer"] = ["name": name, "appearance": look.rawValue, "id": id]
            json["pokemon"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(
                [try #require(player.game.active)] + party.dropFirst().map { GamePokemon(species: $0, level: 24) }))
            player.game = try JSONDecoder().decode(TrainerGame.self, from: JSONSerialization.data(withJSONObject: json))
            return player
        }
        let gold = try player("금빛", .male, "9E3A6C51-0000-0000-0000-000000000000", party: ["Squirtle", "Pidgeotto", "Kadabra", "Gyarados"])
        let lyra = try player("은빛하트골드", .female, "4B1D77E2-0000-0000-0000-000000000000", party: ["Charmander", "Haunter", "Victreebel"])
        gold.link.other = lyra.link; lyra.link.other = gold.link
        gold.center.open(); lyra.center.open()
        func screen(_ player: TradeCenterTests.Player) -> some View {
            HGSSTradeScreen(center: player.center, game: player.game, icon: { _, size in AnyView(Circle().fill(HGSS.ink.opacity(0.25)).frame(width: size, height: size)) }, sprite: { _ in nil }, onClose: {})
                .environment(\.hgssAssetBundle, bundle)
        }
        let card = try #require(lyra.game.tradeTrainer)
        let offline = try (1...8).map { index in
            try #require(UUID(uuidString: String(format: "%08X-0000-0000-0000-000000000000", index * 0x12345678)))
        }
        for incoming in [nil, Optional(card)] {
            let panel = NearbyBlockPanel(nearby: [card], blocked: incoming == nil ? offline : [],
                                         incoming: incoming, save: { _, _ in false }, onBack: {})
            try render(ZStack {
                HGSSTrainerCardArt(name: "lower-background")
                panel
            }.environment(\.hgssAssetBundle, bundle), name: incoming == nil ? "nearby-block-list" : "nearby-block-confirm")
        }
        let battling = TradeCenterTests.Player("Gold", starter: "Squirtle", seed: 1)
        battling.game.performLocalCommand(.startGym(.boulder), seed: 1)
        #expect(battling.game.tradeBlock == .battleInProgress)
        try render(screen(battling), name: "trade-battle-in-progress")
        // Sample the pink space between the name and ID to count rows without reading through glyphs.
        func trainerCardRows(_ image: CGImage, in region: Range<Int>) -> Int {
            PixelMeasure(image).rows(inColumns: 290..<291) {
                $0.redComponent > 0.9 && $0.greenComponent < 0.85 && $0.blueComponent < 0.8
            }.filter(region.contains).count
        }
        let alone = TradeCenterTests.Player("Gold", starter: "Squirtle", seed: 1)
        alone.center.open()
        alone.link.onPeers?([try #require(alone.game.tradeTrainer)])
        let emptyList = try render(screen(alone), name: "trade-alone")
        #expect((50...60).contains(trainerCardRows(emptyList, in: 36..<96)))
        #expect(trainerCardRows(emptyList, in: 126..<330) == 0)
        gold.link.onPeers?([try #require(gold.game.tradeTrainer), try #require(lyra.game.tradeTrainer)])
        let list = try render(screen(gold), name: "trade-list")
        #expect((50...60).contains(trainerCardRows(list, in: 36..<96)))
        #expect((50...60).contains(trainerCardRows(list, in: 126..<330)))
        let peers = try (1...3).map { index in
            let peer = TradeCenterTests.Player("P\(index)", starter: "Squirtle", seed: UInt64(index))
            return try #require(peer.game.tradeTrainer)
        }
        gold.link.onPeers?([card] + peers)
        let paged = try render(screen(gold), name: "trade-paged")
        #expect((150...180).contains(trainerCardRows(paged, in: 126..<330)))
        gold.center.request(try #require(lyra.game.tradeTrainer))
        let incoming = try render(screen(lyra), name: "trade-incoming")
        try render(screen(gold), name: "trade-requesting")
        lyra.center.accept()
        lyra.center.previewFocus(on: lyra.game.pokemon[2].id)
        try render(screen(gold), name: "trade-focus-before-offer")
        #expect(gold.center.offer(gold.game.pokemon[3].id) == nil)
        #expect(lyra.center.offer(lyra.game.pokemon[1].id) == nil)
        try render(screen(gold), name: "trade-focus-with-offer")
        lyra.center.confirm()
        let offers = try render(screen(gold), name: "trade-offers")
        gold.center.confirm()
        #expect(list.dataProvider?.data != incoming.dataProvider?.data && list.dataProvider?.data != offers.dataProvider?.data)
        #expect(gold.game.pokemon[3].name == "Haunter" && lyra.game.pokemon[1].name == "Gyarados")
        gold.center.finishTrade(); gold.center.close(); lyra.center.close()
        try expectEdgeToEdgeWindow(try render(screen(gold), name: "trade-empty"), top: false, beside: true, "trade-empty")
        // What the screen says when the network or the other side lets the trade down.
        gold.game.acceptEvolution(of: gold.game.pokemon[3].id)
        gold.center.open()
        gold.link.onStatus?(.permissionDenied)
        try render(screen(gold), name: "trade-permission")
        // macOS 14 has no local network permission: an empty lobby points to the firewall and opens Network settings.
        let guidesFirewall = HGSSTradeScreen.guidesFirewall
        HGSSTradeScreen.guidesFirewall = true
        gold.link.onStatus?(.searching)
        try render(screen(gold), name: "trade-firewall")
        #expect(HGSSTradeScreen.settingsAction(for: .searching) != nil)
        HGSSTradeScreen.guidesFirewall = false
        #expect(HGSSTradeScreen.settingsAction(for: .searching) == nil && HGSSTradeScreen.settingsAction(for: .permissionDenied) != nil)
        HGSSTradeScreen.guidesFirewall = guidesFirewall
        gold.link.onStatus?(.unavailable)
        try render(screen(gold), name: "trade-offline")
        gold.link.onStatus?(.searching)
        lyra.center.open(); lyra.savesFail = true
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        #expect(gold.center.offer(gold.game.pokemon[0].id) == nil)
        #expect(lyra.center.offer(lyra.game.pokemon[0].id) == nil)
        gold.center.confirm(); lyra.center.confirm()
        #expect(gold.center.session?.phase == .ended(.failed(.peerFailed)) && gold.game.pokemon[0].name == "Squirtle")
        try render(screen(gold), name: "trade-undone")
        gold.center.dismissEnding()
        // A rule-breaking offer: the trade ends, the trainer is blocked and stays on the list so the block can be lifted.
        lyra.center.dismissEnding(); lyra.savesFail = false
        gold.center.request(try #require(lyra.game.tradeTrainer))
        lyra.center.accept()
        var forged = GamePokemon(species: "Mewtwo", level: 5)
        forged.hp = forged.maxHP + 500
        lyra.link.send(.offer(forged, revision: UUID()))
        try render(screen(gold), name: "trade-blocked-notice")
        // The sender's side of the same refusal (spec 2026-11-27-tampered-trade-notice).
        #expect(lyra.center.session?.phase == .ended(.failed(.offerRefused)))
        try render(screen(lyra), name: "trade-offer-refused")
        gold.center.dismissEnding(); lyra.center.dismissEnding()
        try render(screen(gold), name: "trade-blocked-list")
        gold.center.unblock(try #require(lyra.game.tradeTrainer))
        #expect(gold.game.blockedTraders.isEmpty)
        let pending = gold.game.trade(giving: gold.game.pokemon[0].id,
                                      receiving: GamePokemon(species: "Pidgey", level: 5),
                                      record: (UUID(), UUID()))
        #expect(pending == nil)
        try render(screen(gold), name: "trade-pending-recovery")
        gold.center.close(); lyra.center.close()
    }

    /// A shiny Pokémon leaves in its shiny colours, as in battle.
    @Test func tradeSequenceDrawsAShinyPokemonInShinyColours() throws {
        let bundle = try resources()
        let regular = GamePokemon(species: "Gyarados", level: 24), receiving = GamePokemon(species: "Eevee", level: 24)
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(regular)) as? [String: Any])
        fields["shiny"] = true
        let shiny = try JSONDecoder().decode(GamePokemon.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(shiny.isShiny)
        func frame(_ sending: GamePokemon) throws -> Data? {
            var view = HGSSTradeSequenceView(sending: sending, receiving: receiving, peerName: "은빛",
                                             sprite: { HGSSBattleSpriteStore.image(name: $0, back: false, bundle: bundle) }, onFinish: {})
            view.frozenFrame = 60 // send: the outgoing Pokémon stands on the lower screen.
            return try #require(ImageRenderer(content: view.environment(\.hgssAssetBundle, bundle)).cgImage).dataProvider?.data as Data?
        }
        #expect(try frame(shiny) != frame(regular))
    }

    /// The HGSS trade sequence: one frame from each phase, on both screens, with the exported artwork.
    @Test func tradeSequenceRendersEveryPhase() throws {
        let bundle = try resources()
        let sending = GamePokemon(species: "Gyarados", level: 24), receiving = GamePokemon(species: "Eevee", level: 24)
        func front(_ name: String) -> NSImage? {
            guard let dex = KantoSpecies.species(named: name)?.dexNumber else { return nil }
            return bundle.url(forResource: String(format: "hgss-front-%03d", dex), withExtension: "png").flatMap(NSImage.init(contentsOf:))
        }
        #expect(front("Gyarados") != nil)
        // The 3D ball is the original model: 24 triangles and 120 quads, drawn at DS size and turning with its spin.
        let renderer = try #require(HGSSTradeBallRenderer(bundle: bundle))
        #expect(renderer.vertexCount == 792)
        if let still = renderer.image(diameter: 30, rotation: [0, 337.5, 0], pitch: 0) {
            #expect(still.size == CGSize(width: 30, height: 30))
            let turned = try #require(renderer.image(diameter: 30, rotation: [0, 67.5, 0], pitch: 0))
            #expect(still.tiffRepresentation != turned.tiffRepresentation)
            for (index, angles) in [SIMD3<Double>(0, 337.5, 0), [0, 67.5, 0], [0, 157.5, 0], [90, 315, 0], [45, 315, 0]].enumerated() {
                let picture = try #require(renderer.image(diameter: 30, rotation: angles, pitch: index == 4 ? -35 : 0))
                try render(Image(nsImage: picture).interpolation(.none).resizable().frame(width: 240, height: 240).background(Color.black),
                           name: "trade-ball-\(index)", size: CGSize(width: 240, height: 240))
            }
        }
        var start = 0
        var shots: [(String, Int)] = []
        for phase in HGSSTradeSequence.Phase.allCases {
            let locals: [Int] = switch phase {
            case .send: [60, 190, 225]
            case .tube: [10, 80, 150, 300]
            case .flyby: [17, 40]
            case .wormhole: [50]
            case .receiveBall: [60, 100]
            case .reveal: [40, 100, 170]
            case .receive: [50, 82, 150, 220]
            }
            shots += locals.map { ("\(phase)-\($0)", start + $0) }
            start += phase.frames
        }
        #expect(start == HGSSTradeSequence.totalFrames)
        var previous: Data?
        for (name, frame) in shots {
            var view = HGSSTradeSequenceView(sending: sending, receiving: receiving, peerName: "은빛", sprite: front, onFinish: {})
            view.frozenFrame = frame
            let image = try render(view.environment(\.hgssAssetBundle, bundle), name: "trade-sequence-\(name)", size: CGSize(width: 512, height: 768))
            if name == "send-60" || name == "receive-150" {
                let screenTop = name == "send-60" ? 384 : 0
                var empty = HGSSTradeSequenceView(sending: sending, receiving: receiving, peerName: "은빛", sprite: { _ in nil }, onFinish: {})
                empty.frozenFrame = frame
                let shadow = try #require(ImageRenderer(content: empty.environment(\.hgssAssetBundle, bundle)).cgImage)
                let pixels = PixelMeasure(image), background = PixelMeasure(shadow)
                // The visible sprite ends at the centre of the 32-row platform, DS row 116.
                let foot = (screenTop + 40..<screenTop + 264).last { y in
                    (176..<336).contains { x in pixels.color(x: x, y: y) != background.color(x: x, y: y) }
                }
                #expect(foot == screenTop + 231)
            }
            if name == "receive-150" || name == "receive-220" {
                let pixels = PixelMeasure(image)
                // Main BG1 tile (2, 19), printer (0, 0), on both receive messages.
                let inkRows = (300..<366).filter { y in
                    (32..<448).contains { x in pixels.color(x: x, y: y).map { $0.redComponent < 0.5 } == true }
                }
                let first = try #require(inkRows.first)
                #expect((304...308).contains(first))
                if name == "receive-150" {
                    #expect(inkRows.contains(first + 32))
                }
            }
            let data = image.dataProvider?.data as Data?
            #expect(data != previous)
            previous = data
        }
    }

    private func renderLanguageSettings(prefix: String) throws {
        for option in LanguagePreference.all {
            let defaults = try #require(UserDefaults(suiteName: "hgss-audit-language-\(UUID().uuidString)"))
            defaults.set(option.storedValue, forKey: LanguagePreference.storageKey)
            // The live panel scrolls. Capture the full list at the actual canvas width.
            let list = VStack(alignment: .leading, spacing: 16) {
                Text(L10n.t("이 Mac의 모험")).font(HGSS.font(18, bold: true))
                Text(L10n.t("모험은 이 Mac에 자동으로 저장됩니다.")).font(HGSS.font(14))
                Button(L10n.t("로그인 및 클라우드 저장")) {}.buttonStyle(HGSSButtonStyle(selected: true))
                Button(L10n.t("알림 설정")) {}
                LanguageSettingRow()
                LoungeSettingRow(onSelect: { _ in })
                AppUpdateSettingsRow(version: "0.1.18", onCheck: {})
            }
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(HGSS.paper).defaultAppStorage(defaults)
            let width = HGSS.Metrics.canvas.width
            let preview = ImageRenderer(content: list.buttonStyle(HGSSButtonStyle()).frame(width: width))
            let height = try #require(preview.cgImage).height
            try render(list, name: "\(prefix)-settings-language-\(option.storedValue)",
                       size: CGSize(width: width, height: CGFloat(height)))
        }
    }

    private func pokemonSprite(_ bundle: Bundle) throws -> NSImage {
        let png = try #require(bundle.url(forResource: "1", withExtension: "png"))
        let json = try #require(bundle.url(forResource: "1", withExtension: "json"))
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any])
        let textures = try #require(object["textures"] as? [[String: Any]])
        let frames = try #require(textures.first?["frames"] as? [[String: Any]])
        let rect = try #require(frames.first?["frame"] as? [String: Int])
        let source = try #require(NSImage(contentsOf: png)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let x = try #require(rect["x"])
        let y = try #require(rect["y"])
        let width = try #require(rect["w"])
        let height = try #require(rect["h"])
        let crop = try #require(source.cropping(to: CGRect(x: x, y: y, width: width, height: height)))
        return NSImage(cgImage: crop, size: NSSize(width: crop.width, height: crop.height))
    }

    private func resources() throws -> Bundle {
        let bundle = Bundle(for: HGSSAuditResources.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        for name in ["Galmuri11-Regular", "Galmuri9-Regular"] {
            let font = CTFontCreateWithName(name as CFString, 22, nil)
            #expect(CTFontCopyPostScriptName(font) as String == name)
        }
        for item in InventoryItem.allCases where item.category != .technicalMachines {
            // Mapping is checked through the same sprite name production views use.
            let url = try #require(bundle.url(forResource: item.hgssSpriteName, withExtension: "png"))
            let image = try #require(NSImage(contentsOf: url))
            // Every item uses its original 32×32 item_icon OBJ (2026-11-29).
            #expect(image.size.width == 32 && image.size.height == 32)
        }
        return bundle
    }

    @discardableResult
    /// A message window at the top or bottom of the screen reaches both screen edges, like `HGSSDialogueWindow`: its
    /// white inside starts within 16 pt of each edge (the frame itself is 14 pt). `beside` windows share their row with
    /// buttons on the right, so only the left edge is checked.
    private func expectEdgeToEdgeWindow(_ image: CGImage, top: Bool, beside: Bool = false, _ name: String) throws {
        let measure = PixelMeasure(image), width = image.width
        let rows = top ? stride(from: 0, to: image.height * 3 / 10, by: 2) : stride(from: image.height * 7 / 10, to: image.height, by: 2)
        var widest: Range<Int>?
        for y in rows {
            var start: Int?
            for x in 0...width {
                let white = x < width && measure.color(x: x, y: y).map { min($0.redComponent, $0.greenComponent, $0.blueComponent) > 0.94 } == true
                if white, start == nil { start = x }
                if !white, let first = start {
                    if x - first > (widest?.count ?? width * 2 / 5) { widest = first..<x }
                    start = nil
                }
            }
        }
        let window = try #require(widest, "\(name): no message window")
        let scale = CGFloat(width) / HGSS.Metrics.canvas.width
        #expect(CGFloat(window.lowerBound) / scale <= 16, "\(name): left gap \(window.lowerBound)")
        if !beside { #expect(CGFloat(width - window.upperBound) / scale <= 16, "\(name): right gap \(width - window.upperBound)") }
    }

    private func render<V: View>(_ view: V, name: String, size: CGSize = HGSS.Metrics.canvas) throws -> CGImage {
        let content = view.environment(\.colorScheme, .light).buttonStyle(HGSSButtonStyle())
            .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(ceil(size.width)) && image.height == Int(ceil(size.height)))
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        let directory = try artifactDirectory()
        try data.write(to: directory.appendingPathComponent("\(name).png"))
        return image
    }

    private func artifactDirectory() throws -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
