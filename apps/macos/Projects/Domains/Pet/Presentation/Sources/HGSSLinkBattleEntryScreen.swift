import AppKit
import PetDomain
import SwiftUI

/// Choosing nearby battle entries on the HGSS party screen in its ENTER context
/// (party_menu.c `sub_0207B23C`, party_menu_list_items.c `PartyMonContextMenuAction_Enter`/`_NoEntry`).
/// Each card is drawn without its HP bar and says FIRST–SIXTH or NOT ENTERED in the compatibility window
/// (`sub_0207D8EC`/`sub_0207DD7C`), as the TM screen says ABLE!. Cards show the battle copies (healed, flat level);
/// `onConfirm` gets the party's own entries, in order. The other side's party is never shown here.
struct HGSSLinkBattleEntryScreen: View {
    let party: [GamePokemon]
    let size: LinkBattleSize
    let waiting: Bool
    let menuIcon: (String) -> NSImage?
    let onConfirm: ([GamePokemon]) -> Void
    let onCancel: () -> Void
    /// What the cards show: each Pokémon's battle copy, or itself if it has none.
    private let shown: [GamePokemon]

    /// Party indices in entry order.
    @State private var entries: [Int]
    /// Cards, then CONFIRM (`party.count`) and CANCEL.
    @State private var cursor = 0
    @State private var menuOpen = false
    @State private var menuCursor = 0
    @State private var message: String?
    /// SUMMARY from the menu: the battle copy of the card under the cursor.
    @State private var summaryOpen = false

    init(party: [GamePokemon], size: LinkBattleSize, rule: LinkBattleRule = .single, waiting: Bool,
         menuIcon: @escaping (String) -> NSImage? = { _ in nil },
         onConfirm: @escaping ([GamePokemon]) -> Void, onCancel: @escaping () -> Void,
         entries: [Int]? = nil, message: String? = nil, cursor: Int = 0, menuOpen: Bool = false, summaryOpen: Bool = false) {
        self.party = party; self.size = size; self.waiting = waiting; self.menuIcon = menuIcon
        self.onConfirm = onConfirm; self.onCancel = onCancel
        shown = party.map { LinkBattleParty.prepared([$0], rule: rule)?.first ?? $0 }
        // 6vs6 with exactly six: all are in, in party order; only the order can change.
        _entries = State(initialValue: entries ?? (size == .six && party.count == 6 ? Array(party.indices) : []))
        _message = State(initialValue: message)
        _cursor = State(initialValue: cursor); _menuOpen = State(initialValue: menuOpen)
        _summaryOpen = State(initialValue: summaryOpen)
    }

    /// msg_0300 113.
    static var tooMany: String { L10n.t("포켓몬은 3마리까지만\n참가할 수 있습니다.") }

    /// msg_0300 152–157 and 150.
    static func orderText(_ position: Int?) -> String {
        guard let position else { return L10n.t("참가 안 함") }
        return [L10n.t("첫 번째"), L10n.t("두 번째"), L10n.t("세 번째"), L10n.t("네 번째"), L10n.t("다섯 번째"), L10n.t("여섯 번째")][position]
    }

    private var maximum: Int { size == .three ? 3 : 6 }
    private var canConfirm: Bool { size.allowsEntry(count: chosen.count) }
    /// The entries still in the party: it can shrink while this screen is open.
    private var chosen: [Int] { entries.filter(party.indices.contains) }
    private var confirmIndex: Int { party.count }
    private var cancelIndex: Int { party.count + 1 }
    private var menuOptions: [HGSSPartyContextMenu.Option] {
        HGSSPartyContextMenu.entryOptions(entered: entries.contains(cursor))
    }

    /// Rows end at 304; the background runs on to the bar, which keeps room for the two-line msg_0018 24.
    private static let gridHeight = HGSS.ds(156)
    /// Both buttons keep one width in every state and language, so the notice never reflows.
    private static let buttonWidth = HGSS.ds(36)

    var body: some View {
        if summaryOpen, party.indices.contains(cursor) {
            // Its own keys (priority 20) close it; the battle screen leaves this phase's keys to this screen.
            // As the party screen's summary: the party on the right, and picking one moves the summary to it.
            PartyPokemonSummaryView(pokemon: shown[cursor], sprite: HGSSBattleSpriteStore.image(name: shown[cursor].name, back: false, shiny: shown[cursor].isShiny),
                isActive: false, onBack: { summaryOpen = false }, onHeal: {}, onChooseActive: {}, canChooseActive: false,
                showsHeal: false, party: shown, menuIcon: menuIcon,
                onSelectPokemon: { id in if let index = shown.firstIndex(where: { $0.id == id }) { cursor = index } })
        } else {
            partyScreen
        }
    }

    private var partyScreen: some View {
        VStack(spacing: HGSS.Metrics.gap) {
            HGSSPartyGrid(maximum: 6, height: Self.gridHeight) { slot in
                if party.indices.contains(slot) {
                    Button { select(slot) } label: {
                        HGSSPartyCard(pokemon: shown[slot], isSelected: !waiting && cursor == slot, isActive: false, isLead: slot == 0,
                                      compatibility: Self.orderText(entries.firstIndex(of: slot))) {
                            if let image = menuIcon(party[slot].appearanceName) {
                                Image(nsImage: image).resizable().interpolation(.none).scaledToFit().frame(width: 64, height: 64)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    // Not `.disabled`: that greys the entered cards while the other side chooses.
                    .allowsHitTesting(!waiting)
                } else {
                    HGSSPartyArtwork(name: "party-empty").frame(width: HGSS.ds(128), height: HGSS.ds(48))
                }
            }
            // The menu opens over the other column so it never hides the Pokémon it is about.
            .overlay(alignment: cursor % 2 == 1 ? .bottomLeading : .bottomTrailing) {
                if menuOpen {
                    HGSSPartyContextMenu(options: menuOptions, selectedIndex: menuCursor, onSelect: choose)
                        .padding(HGSS.Metrics.gap)
                }
            }
            bar
        }
        .frame(width: 512, height: 384, alignment: .top)
        .foregroundStyle(HGSS.ink)
        // HGSS party window 34: messages take a full-width two-line window over the prompt and its buttons.
        .overlay(alignment: .topLeading) {
            if let message {
                HGSSDialogueWindow(text: message, showsContinue: true).offset(y: 288).onTapGesture { self.message = nil }
            }
        }
        .gameKeyboard(priority: 30, handle: handle)
    }

    /// msg_0300 35 with CONFIRM and CANCEL (windows 30/31); once entered, msg_0018 24 and CANCEL only.
    private var bar: some View {
        HStack(spacing: HGSS.Metrics.gap) {
            Text(waiting ? L10n.t("상대의 선택을 기다리고 있습니다.\n잠시 기다려 주십시오.") : L10n.t("포켓몬을 고르고 결정해 주세요."))
                .hgssDialogue(compact: true).minimumScaleFactor(HGSS.Fit.standard)
                .padding(.vertical, HGSS.Metrics.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, HGSS.Metrics.gap)
                .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
                .overlay { HGSSFrame().stroke(Color(red: 0.91, green: 0.64, blue: 0.03), lineWidth: 4) }
            if !waiting {
                Button(action: confirm) { Text(L10n.t("결정", context: "참가 포켓몬")).frame(minWidth: Self.buttonWidth) }
                    .buttonStyle(HGSSButtonStyle(selected: cursor == confirmIndex, minimumHeight: HGSS.Metrics.buttonHeight, dimmed: !canConfirm))
            }
            Button(action: onCancel) { Text(L10n.t("취소")).frame(minWidth: Self.buttonWidth) }
                .buttonStyle(HGSSButtonStyle(selected: waiting || cursor == cancelIndex, minimumHeight: HGSS.Metrics.buttonHeight))
        }
    }

    private func select(_ slot: Int) {
        cursor = slot; menuCursor = 0; menuOpen = true
    }

    private func choose(_ option: HGSSPartyContextMenu.Option) {
        menuOpen = false; menuCursor = 0
        switch option {
        case .enter:
            guard entries.count < maximum else { message = Self.tooMany; return }
            entries.append(cursor)
            // HGSS moves the cursor to CONFIRM once the last place is filled.
            if entries.count == maximum { cursor = confirmIndex }
        case .noEntry: entries.removeAll { $0 == cursor }
        case .summary: summaryOpen = true
        default: break
        }
    }

    /// The original says why it cannot confirm yet (msg_0300 108/111, 30).
    private func confirm() {
        guard canConfirm else {
            message = size == .free ? L10n.t("포켓몬을 선택해 주십시오") : LinkBattleCenter.partyNeeded(size)
            return
        }
        onConfirm(chosen.map { party[$0] })
    }

    private func handle(_ key: GameKey) -> Bool {
        if key == .help { return false }
        if message != nil {
            if key == .confirm || key == .cancel || key == .back { message = nil }
            return true
        }
        if waiting {
            // Enter does nothing here: only Esc (or a click on CANCEL) leaves after confirming.
            if key == .cancel || key == .back { onCancel() }
            return true
        }
        if menuOpen {
            let options = menuOptions
            switch key {
            case .up: menuCursor = (menuCursor + options.count - 1) % options.count
            case .down: menuCursor = (menuCursor + 1) % options.count
            case .confirm: choose(options[min(menuCursor, options.count - 1)])
            case .cancel, .back: menuOpen = false
            default: break
            }
            return true
        }
        switch key {
        case .confirm:
            if cursor == confirmIndex { confirm() } else if cursor == cancelIndex { onCancel() } else { select(cursor) }
        case .cancel, .back: onCancel()
        default: cursor = HGSSGymPartyPicker.cursor(after: key, from: cursor, count: party.count, forced: false)
        }
        return true
    }
}
