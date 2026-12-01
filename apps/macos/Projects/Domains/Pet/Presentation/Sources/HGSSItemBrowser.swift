import AppKit
import PetDomain
import SwiftUI

/// HGSS touch-screen inventory: pocket strip, six slots, paging, selected-item action.
struct HGSSItemBrowser: View {
    struct Entry: Identifiable {
        let item: InventoryItem
        let detail: String
        let explanation: String
        let actionTitle: String
        let canAct: Bool
        var canGive = false
        /// Shop entries with a ceiling open the HGSS quantity box before the purchase confirmation.
        var maximumQuantity: Int? = nil
        var unitPrice = 0
        var heldQuantity = 0
        /// Why a shop entry cannot be bought, and the unlock condition shown under its held count.
        var refusal: String? = nil
        var requirement: String? = nil
        /// Bag pages shown after the action and before it runs; the last one asks YES/NO (HGSS TM/HM boot-up).
        var confirmation: [String] = []
        var id: InventoryItem { item }
    }

    let categories: [InventoryCategory]
    @Binding var category: InventoryCategory
    let entries: [Entry]
    let money: Int?
    let notice: String?
    let emptyMessage: String
    let emptyAction: (() -> Void)?
    let onCancel: () -> Void
    let action: (InventoryItem) -> Void
    var onPurchase: ((InventoryItem, Int) -> Void)? = nil
    var showsBagInspector = false
    var currency = HGSSCurrency.yen
    /// Field bag: the item menu becomes one column (USE, GIVE, cancel), leaving out what the item cannot do.
    var onGive: ((InventoryItem) -> Void)? = nil
    @State private var page = 0
    @State var quantity = 1
    @State var confirmingQuantity = false
    @State private var confirmYes = true
    @State private var selectedID: InventoryItem?
    @State private var returnSelected = false
    /// Bag only: the arrows leave the grid upward to the pocket icons and downward to the page arrows.
    @State private var bagFocus = BagFocus.grid
    @State var showsAction = false
    @State private var dismissNotice: String?
    @State private var purchaseCompleted = false
    @State private var actionNavigation = ItemActionNavigation()
    @State private var menuIndex = 0
    @State private var confirmationPage: Int?
    @Environment(\.hgssAssetBundle) private var assetBundle

    private var pageCount: Int { max(1, (entries.count + 5) / 6) }
    private var currentPage: Int { min(page, pageCount - 1) }
    private var visible: [Entry] { Array(entries.dropFirst(currentPage * 6).prefix(6)) }
    private var selected: Entry? { visible.first { $0.id == selectedID } ?? visible.first }
    private var pocketColor: Color {
        switch category {
        case .balls: HGSS.ballGold
        case .technicalMachines, .items, .heldItems, .berries: Color(red: 0.60, green: 0.81, blue: 0.76)
        case .medicine, .pp, .vitamins: HGSS.medicineOrange
        }
    }

    var body: some View {
        Group {
            if usesShopArtwork, let money {
                HGSSShopScreen(mode: shopMode, money: money, visible: visible, selected: openingNotice == nil ? selected : nil,
                    returnSelected: returnSelected, page: currentPage, pageCount: pageCount, quantity: quantity,
                    prompt: selected.map(shopPrompt) ?? "", productDescription: shopProductDescription,
                    confirmYes: quantityMaximum != nil ? confirmYes : actionNavigation.index == 1,
                    onSlot: open, onPage: changePage,
                    onBack: { if actionVisible { dismissAction() } else { onCancel() } },
                    onStep: { quantity = Self.tap(quantity, by: $0, maximum: quantityMaximum ?? 1) },
                    onBuy: { confirmYes = true; confirmingQuantity = true },
                    onYes: { if quantityMaximum != nil { buy() } else if let selected { action(selected.item) } },
                    onNo: { if quantityMaximum != nil { confirmingQuantity = false } else { dismissAction() } },
                    currency: currency)
            } else {
                classic
            }
        }
        .gameKeyboard(priority: 20, handle: handleKey)
        .onAppear { actionNavigation.reset(hasAction: selected != nil || emptyAction != nil) }
        .onChange(of: actionVisible) { _, visible in
            quantity = 1; confirmingQuantity = false; confirmYes = true; confirmationPage = nil; menuIndex = 0
            if visible { actionNavigation.reset(hasAction: selected != nil || emptyAction != nil) }
        }
        .onChange(of: money) { old, new in
            if showsAction, let old, let new, new < old { purchaseCompleted = true }
        }
        .onChange(of: notice) { _, value in
            if money != nil, showsAction, value != nil { purchaseCompleted = true }
        }
        .onChange(of: category) { _, _ in page = 0; selectedID = nil; showsAction = false; dismissNotice = notice }
        .onChange(of: entries.map(\.id)) { _, _ in
            page = min(page, pageCount - 1)
            if !visible.contains(where: { $0.id == selectedID }) { selectedID = nil; showsAction = false }
        }
    }

    /// Hand-drawn screen: the bag, and the shop when the original artwork is not bundled.
    /// Gap between the header, grid and footer. The bag inspector spreads its spare canvas height evenly over both gaps.
    private var rowGap: CGFloat {
        guard showsBagInspector else { return 6 }
        let used = HGSS.Metrics.itemHeader + 3 * slotHeight + 12 + 48 + 2 * HGSS.Metrics.inset
        return (HGSS.Metrics.canvas.height - used) / 2
    }

    private var classic: some View {
        VStack(spacing: 0) {
            // HGSS pocket icons sit on a 32 DS px grid with no extra gap.
            HStack(spacing: money == nil ? 0 : 6) {
                if let money {
                    Text(currency == .yen ? L10n.t("소지금\n¥{money}", ["money": "\(money)"]) : "BP\n\(money) BP").hgssDialogue(ink: .white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                ForEach(categories) { pocket in
                    Button {
                        category = pocket
                    } label: {
                        pocketTab(pocket)
                    }
                    .buttonStyle(.plain)
                    .overlay { if bagFocus == .pockets && category == pocket { focusFrame } }
                    .accessibilityLabel(L10n.t("{pocket} 포켓", ["pocket": pocket.displayName]))
                    .accessibilityAddTraits(category == pocket ? .isSelected : [])
                }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, HGSS.Metrics.inset)
            .frame(height: money == nil || !showsBagInspector ? HGSS.Metrics.itemHeader : 58)
            .background { if money != nil { HGSS.slate.clipShape(HGSSFrame(radius: HGSS.Radius.panel)) } }
            .overlay { if money != nil { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) } }

            Spacer().frame(height: rowGap)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: HGSS.Metrics.gap), GridItem(.flexible(), spacing: HGSS.Metrics.gap)],
                      spacing: showsBagInspector ? 6 : HGSS.Metrics.gap) {
                ForEach(0..<6, id: \.self) { index in
                    if index < visible.count {
                        slot(visible[index])
                    } else {
                        HGSSFrame().stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                            .frame(height: slotHeight).accessibilityHidden(true)
                    }
                }
            }
            .frame(height: showsBagInspector ? 3 * slotHeight + 12 : HGSS.Metrics.itemGrid)

            Spacer().frame(height: showsBagInspector ? rowGap : HGSS.ds(8))

            HStack(spacing: 16) {
                HStack(spacing: 16) {
                    Button { changePage(-1) } label: { HGSSPageArrow(pointsRight: false) }
                        .disabled(currentPage == 0).accessibilityLabel(L10n.t("이전 페이지"))
                    Text("\(currentPage + 1) / \(pageCount)").hgssDialogue(ink: .white, compact: true)
                    Button { changePage(1) } label: { HGSSPageArrow(pointsRight: true) }
                        .disabled(currentPage + 1 == pageCount).accessibilityLabel(L10n.t("다음 페이지"))
                }
                .overlay { if bagFocus == .pages && !returnSelected { focusFrame.padding(-4) } }
                Spacer()
                Button(L10n.t("돌아가기"), action: onCancel)
                    .buttonStyle(HGSSButtonStyle(selected: returnSelected))
                    .frame(width: HGSS.ds(62), height: HGSS.ds(22))
                    .accessibilityAddTraits(returnSelected ? .isSelected : [])
            }
            .buttonStyle(.plain)
            .frame(height: showsBagInspector ? 48 : HGSS.Metrics.itemFooter)
        }
        .padding(HGSS.Metrics.inset)
        // Top-anchored so the header row stays at the top of the canvas.
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .top)
        .foregroundStyle(HGSS.ink)
        .background(money == nil ? pocketColor : HGSS.shopBlue)
        .disabled(actionVisible && !entries.isEmpty)
        .accessibilityHidden(actionVisible && !entries.isEmpty)
        .overlay(alignment: .bottom) {
            if let selected, let page = confirmationPage, Self.dialoguePages(selected.confirmation).indices.contains(page) {
                confirmationDialogue(selected, page: page)
            } else if actionVisible {
              VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
                if let openingNotice {
                    HGSSDialogueText(text: openingNotice, lines: nil)
                    Button(L10n.t("확인"), action: dismissAction).buttonStyle(HGSSButtonStyle(selected: true))
                } else if let selected {
                    HStack {
                        itemIcon(selected.item)
                        Text(selected.item.displayName).hgssDialogue()
                    }
                    HStack(alignment: .top) {
                        HGSSDialogueText(text: activeNotice ?? quantityPrompt(selected) ?? selected.explanation, lines: nil)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        if usesItemMenu {
                            let menu = itemMenu(selected)
                            HGSSContextMenuWindow(titles: menu.map(\.title), selectedIndex: menuIndex,
                                                  accessibilityLabel: selected.item.displayName) { menu[$0].run() }
                        }
                    }
                    if let shopProductDescription {
                        Text(shopProductDescription).hgssDialogue(compact: true)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let maximum = quantityMaximum {
                        quantityControls(selected, maximum: maximum)
                    } else if !usesItemMenu {
                    HStack {
                        Button(L10n.t("취소"), action: dismissAction)
                            .buttonStyle(HGSSButtonStyle(selected: actionNavigation.index == 0))
                            .accessibilityValue(actionNavigation.index == 0 ? L10n.t("선택됨") : "")
                        Spacer()
                        Button(purchaseCompleted ? L10n.t("확인") : selected.actionTitle) {
                            if purchaseCompleted { dismissAction() } else { activate(selected) }
                        }
                            .buttonStyle(HGSSButtonStyle(selected: actionNavigation.index == 1))
                            .accessibilityValue(actionNavigation.index == 1 ? L10n.t("선택됨") : "")
                            .disabled(!selected.canAct && !purchaseCompleted)
                    }
                    }
                } else {
                    Text(emptyMessage).hgssDialogue(compact: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Button(L10n.t("돌아가기"), action: onCancel)
                            .buttonStyle(HGSSButtonStyle(selected: actionNavigation.index == 0))
                            .accessibilityValue(actionNavigation.index == 0 ? L10n.t("선택됨") : "")
                        Spacer()
                        if let emptyAction {
                            Button(L10n.t("상점으로"), action: emptyAction)
                                .buttonStyle(HGSSButtonStyle(selected: actionNavigation.index == 1))
                                .accessibilityValue(actionNavigation.index == 1 ? L10n.t("선택됨") : "")
                        }
                    }
                }
                Text(quantityMaximum != nil && !confirmingQuantity ? L10n.t("↑↓ 1개 · ←→ 10개 · Enter 결정 · Esc 취소")
                     : usesItemMenu ? L10n.t("↑ ↓ 선택 · Enter 확인 · Esc 돌아가기") : L10n.t("← → 선택 · Enter 확인 · Esc 돌아가기")).font(HGSS.font(12))
              }
              .padding(12).frame(width: HGSS.Metrics.canvas.width - 16)
              .background(HGSSFrame().fill(.white))
              .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
              .buttonStyle(HGSSButtonStyle())
              .accessibilityElement(children: .contain)
              .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }

    private var usesShopArtwork: Bool { money != nil && !entries.isEmpty && HGSSShopScreen.isAvailable(in: assetBundle) }

    private var shopMode: HGSSShopScreen.Mode {
        guard actionVisible, let selected else { return .list }
        if quantityMaximum != nil { return confirmingQuantity ? .confirm : .quantity(maximum: quantityMaximum ?? 1) }
        if let activeNotice { return .message(activeNotice) }
        return purchaseCompleted || !selected.canAct ? .message(selected.refusal ?? selected.explanation) : .confirm
    }

    private func shopPrompt(_ entry: Entry) -> String {
        quantityPrompt(entry) ?? currency.confirmation(item: entry.item.displayName, quantity: 1, total: entry.unitPrice)
    }

    private var shopProductDescription: String? {
        guard money != nil, showsAction, !confirmingQuantity, !purchaseCompleted, activeNotice == nil else { return nil }
        // A BP prize reads its own line (a TM's move); the yen shop its usage line.
        return currency == .yen ? selected?.item.shopUsageDescription : selected?.explanation
    }

    private func open(_ entry: Entry) {
        returnSelected = false; bagFocus = .grid
        selectedID = entry.id
        dismissNotice = notice; purchaseCompleted = false; showsAction = true
        actionNavigation.reset(hasAction: true)
    }

    private var openingNotice: String? { money != nil && !showsAction ? activeNotice : nil }

    private var activeNotice: String? { notice == dismissNotice ? nil : notice }

    private var actionVisible: Bool { showsAction || (money != nil && entries.isEmpty) || activeNotice != nil }

    /// The bag's fixed two-line dialogue box; Enter or a click shows the next page, the last one asks YES/NO.
    private func confirmationDialogue(_ entry: Entry, page: Int) -> some View {
        let pages = Self.dialoguePages(entry.confirmation)
        let asks = page == pages.count - 1
        return VStack(alignment: .trailing, spacing: HGSS.Metrics.gap) {
            if asks {
                HGSSFieldChoices(titles: [L10n.t("예"), L10n.t("아니요")], selected: confirmYes ? 0 : 1) {
                    $0 == 0 ? activate(entry) : dismissAction()
                }
                .padding(.trailing, HGSS.Metrics.gap)
            }
            Button { if !asks { activate(entry) } } label: {
                HGSSDialogueWindow(text: pages[page], showsContinue: !asks)
            }
            .buttonStyle(.plain)
        }
    }

    /// Splits each message into pages of at most two lines, the size of the dialogue box.
    static func dialoguePages(_ messages: [String]) -> [String] {
        messages.flatMap { message -> [String] in
            let lines = message.components(separatedBy: "\n")
            return stride(from: 0, to: lines.count, by: 2).map { lines[$0..<min($0 + 2, lines.count)].joined(separator: "\n") }
        }
    }

    /// Runs the action, or first walks the entry's confirmation pages; YES on the last page runs it.
    private func activate(_ entry: Entry) {
        let next = (confirmationPage ?? -1) + 1
        if next < Self.dialoguePages(entry.confirmation).count {
            confirmationPage = next
            confirmYes = true
        } else {
            confirmationPage = nil
            action(entry.item)
        }
    }

    private var usesItemMenu: Bool { onGive != nil && selected != nil }

    private func itemMenu(_ entry: Entry) -> [(title: String, run: () -> Void)] {
        var menu: [(title: String, run: () -> Void)] = []
        if entry.canAct { menu.append((entry.actionTitle, { activate(entry) })) }
        if entry.canGive, let onGive { menu.append((L10n.t("지니게 하다"), { onGive(entry.item) })) }
        menu.append((L10n.t("취소"), dismissAction))
        return menu
    }

    private func dismissAction() {
        confirmationPage = nil
        purchaseCompleted = false
        if entries.isEmpty { onCancel() }
        else { showsAction = false; dismissNotice = notice }
    }

    private func changePocket(backwards: Bool) -> Bool {
        guard money == nil, let index = categories.firstIndex(of: category), !categories.isEmpty else { return false }
        category = categories[(index + (backwards ? categories.count - 1 : 1)) % categories.count]
        return true
    }

    private var isShopMessage: Bool {
        if case .message = shopMode { return true }
        return false
    }

    private func handleKey(_ key: GameKey) -> Bool {
        if openingNotice != nil || (usesShopArtwork && isShopMessage) {
            // The original dialogue closes on A, B or a touch.
            switch key {
            case .help: return false
            case .confirm, .cancel, .back: dismissAction()
            default: break
            }
            return true
        }
        if actionVisible, let maximum = quantityMaximum {
            if confirmingQuantity {
                switch key {
                case .up, .down, .left, .right: confirmYes.toggle()
                case .confirm: if confirmYes { buy() } else { confirmingQuantity = false }
                case .cancel, .back: confirmingQuantity = false
                case .help: return false
                default: break
                }
            } else {
                switch key {
                case .up, .down, .left, .right: quantity = Self.step(quantity, key: key, maximum: maximum)
                case .confirm: confirmYes = true; confirmingQuantity = true
                case .cancel, .back: dismissAction()
                case .help: return false
                default: break
                }
            }
            return true
        }
        if let page = confirmationPage, let selected {
            let asks = page == Self.dialoguePages(selected.confirmation).count - 1
            switch key {
            case .help: return false
            case .confirm: if !asks || confirmYes { activate(selected) } else { dismissAction() }
            // Esc closes the dialogue (and answers NO); the bag behind it stays.
            case .cancel, .back: dismissAction()
            case .up, .down: if asks { confirmYes.toggle() }
            default: break
            }
            return true
        }
        if actionVisible {
            // Empty pockets remain explorable; a real item confirmation owns all other input.
            if entries.isEmpty, case .pocket(let backwards) = key { return changePocket(backwards: backwards) }
            if usesItemMenu, let selected {
                let menu = itemMenu(selected)
                switch key {
                case .help: return false
                case .up, .down: menuIndex = GameListNavigation.move(key, index: menuIndex, selectable: Array(menu.indices))
                case .confirm: menu[min(menuIndex, menu.count - 1)].run()
                case .cancel, .back: dismissAction()
                default: break
                }
                return true
            }
            let hasAction = selected != nil || emptyAction != nil
            switch actionNavigation.handle(key, hasAction: hasAction, canAct: purchaseCompleted || (selected?.canAct ?? (emptyAction != nil))) {
            case .dismiss: dismissAction()
            case .activate:
                if purchaseCompleted { dismissAction(); return true }
                if let selected { activate(selected) } else { emptyAction?() }
            case .help: return false
            case .consumed: break
            }
            return true
        }
        if key == .cancel || key == .back { onCancel(); return true }
        switch key {
        case .confirm:
            if returnSelected { onCancel() }
            else if money == nil, bagFocus != .grid { break }
            else if selected != nil { showsAction = true; actionNavigation.reset(hasAction: true) }
        case .up, .down, .left, .right, .number:
            if money != nil { moveShopSelection(key) } else { moveBagSelection(key) }
        case .previousPage: changePage(-1)
        case .nextPage: changePage(1)
        case .pocket(let backwards):
            return changePocket(backwards: backwards)
        default: return false
        }
        return true
    }

    /// Bag arrows: ← → walk the two columns and turn the page at the edges; ↑ from the top row reaches the pocket
    /// icons (← → change pocket), ↓ from the bottom row the page arrows (← → change page, then RETURN).
    private func moveBagSelection(_ key: GameKey) {
        if case .number(let number) = key {
            guard visible.indices.contains(number - 1) else { return }
            selectedID = visible[number - 1].id; bagFocus = .grid; returnSelected = false
            return
        }
        if returnSelected {
            switch key {
            case .left: returnSelected = false; bagFocus = .pages
            case .up: returnSelected = false; bagFocus = visible.isEmpty ? .pockets : .grid
            default: break
            }
            return
        }
        switch bagFocus {
        case .pockets:
            switch key {
            case .left, .right: _ = changePocket(backwards: key == .left)
            case .down: bagFocus = visible.isEmpty ? .pages : .grid
            default: break
            }
        case .pages:
            switch key {
            case .left: changePage(-1)
            case .right: if currentPage + 1 < pageCount { changePage(1) } else { returnSelected = true }
            case .down: returnSelected = true
            case .up: bagFocus = visible.isEmpty ? .pockets : .grid
            default: break
            }
        case .grid:
            guard let index = visible.firstIndex(where: { $0.id == selected?.id }) else {
                if key == .up { bagFocus = .pockets } else if key == .down { bagFocus = .pages }
                return
            }
            switch key {
            case .up where index < 2: bagFocus = .pockets
            case .down where !visible.indices.contains(index + 2): bagFocus = .pages
            case .left where index.isMultiple(of: 2): changePage(-1)
            case .right where !index.isMultiple(of: 2): changePage(1)
            default: selectedID = visible[GameGridNavigation.move(key, index: index, count: visible.count)].id
            }
        }
    }

    private var focusFrame: some View {
        ZStack {
            HGSSFrame().stroke(HGSS.selection, lineWidth: 4)
            HGSSFrame().stroke(.white, lineWidth: 1).padding(3)
        }
        .allowsHitTesting(false)
    }

    private func moveShopSelection(_ key: GameKey) {
        guard let index = visible.firstIndex(where: { $0.id == selected?.id }) else { return }
        if case .number(let number) = key {
            guard visible.indices.contains(number - 1) else { return }
            selectedID = visible[number - 1].id
            returnSelected = false
            return
        }
        if returnSelected {
            if key == .up { returnSelected = false }
            return
        }
        switch key {
        case .left where index.isMultiple(of: 2): changePage(-1)
        case .right where !index.isMultiple(of: 2): changePage(1)
        case .down where !visible.indices.contains(index + 2): returnSelected = true
        default:
            selectedID = visible[GameGridNavigation.move(key, index: index, count: visible.count)].id
        }
    }

    private func slot(_ entry: Entry) -> some View {
        let isSelected = !returnSelected && (money != nil || bagFocus == .grid) && selected?.id == entry.id
        let typeLabel = entry.item.technicalMachineType.flatMap { PokemonTypeName.name(for: $0) }
        let accessibilityDescription = [entry.item.displayName, typeLabel, entry.detail].compactMap { $0 }.joined(separator: ", ")
        return Button { open(entry) } label: {
            HStack(spacing: money == nil ? 4 : 11) {
                itemIcon(entry.item)
                // The shop lists a TM like any product (name, then price), as `HGSSShopScreen` does; the bag keeps "No.".
                if entry.item.category == .technicalMachines && money == nil {
                    machineLabel(entry)
                } else if showsBagInspector {
                    itemLabel(entry)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.item.displayName).hgssDialogue().lineLimit(1)
                            .minimumScaleFactor(money == nil ? 1 : HGSS.Fit.standard)
                        Text(entry.detail).hgssDialogue(compact: true).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 6)
            .frame(height: slotHeight)
            .background {
                HGSSFrame().fill(money == nil ? Color(white: 0.73) : HGSS.shopSlot)
                    .overlay(alignment: .top) { Color.white.frame(height: HGSS.ds(18)) }
                    .clipShape(HGSSFrame())
            }
            .overlay { HGSSFrame().stroke(isSelected ? HGSS.selection : HGSS.ink, lineWidth: isSelected ? 4 : 2) }
            .overlay { if isSelected { HGSSFrame().stroke(.white, lineWidth: 1).padding(3) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityHint(money != nil ? entry.item.shopUsageDescription : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Every bag pocket shares the TM/HM plate; the opened item's dialogue carries its description.
    private var slotHeight: CGFloat { showsBagInspector ? 76 : HGSS.Metrics.itemSlot }

    /// HGSS pocket button: the original icon alone, coloured as open or closed.
    @ViewBuilder private func pocketTab(_ pocket: InventoryCategory) -> some View {
        let isOpen = category == pocket
        if let name = pocket.bagArtworkName, let image = HGSSBagArtwork.image("bag-pocket-\(name)\(isOpen ? "-selected" : "")", in: assetBundle) {
            HGSSBagArtwork.view(image)
        } else {
            Group {
                if pocket == .technicalMachines { TechnicalMachineIcon().frame(width: 32, height: 32) }
                else if pocket == .items { HGSSResourceSprite(name: InventoryItem.fireStone.hgssSpriteName, size: HGSS.ds(16)) }
                else { HGSSPocketIcon(isBall: pocket == .balls) }
            }
            .frame(width: 60, height: 60)
            .background(HGSSFrame().fill(isOpen ? pocketColor : .white))
            .overlay { HGSSFrame().stroke(isOpen ? HGSS.ink : HGSS.slate, lineWidth: 2) }
        }
    }

    /// HGSS TM/HM row (`BagApp_PrintItemNameAndMaybeQuantityOnWindow`): the move name, then "No." and
    /// two digits with the quantity at x 48 for a TM, or the "HM" label and its digit without a quantity.
    private func machineLabel(_ entry: Entry) -> some View {
        let item = entry.item
        let moveName = item.technicalMachineMoveID.map { MoveDisplayName.name(for: "", moveId: $0) } ?? item.displayName
        let number = item.technicalMachineNumber ?? 0
        let digits = number < 10 && item.isHiddenMachine ? [number] : [number / 10, number % 10]
        return VStack(alignment: .leading, spacing: 0) {
            Text(moveName).hgssDialogue().hgssFit()
                .frame(height: HGSS.ds(16), alignment: .leading)
            HStack(alignment: .top, spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    if item.isHiddenMachine {
                        bagGlyph("bag-hm-label", fallback: "HM")
                    } else {
                        bagGlyph("bag-number-no", fallback: "No.").padding(.top, HGSS.ds(5))
                    }
                    ForEach(Array(digits.enumerated()), id: \.offset) { _, digit in
                        bagGlyph("bag-digit-\(digit)", fallback: "\(digit)").padding(.top, HGSS.ds(5))
                    }
                }
                .frame(width: HGSS.ds(48), alignment: .topLeading)
                if !item.isHiddenMachine { Text(entry.detail).hgssDialogue(compact: true).lineLimit(1) }
            }
            .frame(height: HGSS.ds(16), alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// HGSS item row: the name on the white band, the quantity right-aligned on the grey band below,
    /// on the same 16 DS px lines as `machineLabel`.
    private func itemLabel(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.item.displayName).hgssDialogue().hgssFit()
                .frame(height: HGSS.ds(16), alignment: .leading)
            Text(entry.detail).hgssDialogue(compact: true).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: HGSS.ds(16), alignment: .topTrailing)
                .padding(.trailing, HGSS.ds(4))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func bagGlyph(_ name: String, fallback: String) -> some View {
        if let image = HGSSBagArtwork.image(name, in: assetBundle) {
            HGSSBagArtwork.view(image)
        } else {
            Text(fallback).hgssDialogue(compact: true)
        }
    }

    @ViewBuilder private func itemIcon(_ item: InventoryItem) -> some View {
        if item.category == .technicalMachines {
            TechnicalMachineIcon(item: item).frame(width: 64, height: 64)
        } else {
            HGSSResourceSprite(name: item.hgssSpriteName, size: HGSS.Metrics.itemIcon)
        }
    }

    /// Quantity box is shown while a purchasable shop entry is open and no result is pending.
    private var quantityMaximum: Int? {
        guard showsAction, !purchaseCompleted, activeNotice == nil, let selected, selected.canAct,
              let maximum = selected.maximumQuantity, maximum > 0 else { return nil }
        return maximum
    }

    /// HGSS shop: ↑/↓ ±1 wrapping between 1 and the maximum, ←/→ ±10 stopping at the ends.
    static func step(_ quantity: Int, key: GameKey, maximum: Int) -> Int {
        switch key {
        case .up: quantity >= maximum ? 1 : quantity + 1
        case .down: quantity <= 1 ? maximum : quantity - 1
        case .right: min(quantity + 10, maximum)
        case .left: max(quantity - 10, 1)
        default: quantity
        }
    }

    /// HGSS touch arrows: every arrow wraps at its end (maximum → 1 going up, 1 → maximum going down).
    static func tap(_ quantity: Int, by delta: Int, maximum: Int) -> Int {
        if delta > 0 { return quantity >= maximum ? 1 : min(quantity + delta, maximum) }
        return quantity <= 1 ? maximum : max(quantity + delta, 1)
    }

    private func quantityPrompt(_ entry: Entry) -> String? {
        guard quantityMaximum != nil else { return nil }
        if confirmingQuantity {
            return currency.confirmation(item: entry.item.displayName, quantity: quantity, total: entry.unitPrice * quantity)
        }
        return currency.quantityQuestion(item: entry.item.displayName)
    }

    private func buy() {
        guard let selected else { return }
        confirmingQuantity = false
        if let onPurchase { onPurchase(selected.item, quantity) } else { action(selected.item) }
    }

    @ViewBuilder private func quantityControls(_ entry: Entry, maximum: Int) -> some View {
        let total = entry.unitPrice * quantity
        if confirmingQuantity {
            HStack {
                Button(L10n.t("아니요")) { confirmingQuantity = false }
                    .buttonStyle(HGSSButtonStyle(selected: !confirmYes))
                Spacer()
                Button(L10n.t("예"), action: buy)
                    .buttonStyle(HGSSButtonStyle(selected: confirmYes))
            }
        } else {
            HStack(spacing: 6) {
                Button("−10") { quantity = Self.step(quantity, key: .left, maximum: maximum) }
                Button("−1") { quantity = Self.step(quantity, key: .down, maximum: maximum) }
                Text(String(format: "×%02d", quantity)).hgssDialogue().frame(minWidth: 56)
                    .accessibilityLabel(L10n.t("{quantity}개", ["quantity": "\(quantity)"]))
                Button("+1") { quantity = Self.step(quantity, key: .up, maximum: maximum) }
                Button("+10") { quantity = Self.step(quantity, key: .right, maximum: maximum) }
                Spacer()
                Text(currency.amount(total)).hgssDialogue()
            }
            HStack {
                Button(L10n.t("취소"), action: dismissAction)
                Spacer()
                Button(L10n.t("결정")) { confirmYes = true; confirmingQuantity = true }.buttonStyle(HGSSButtonStyle(selected: true))
            }
        }
    }

    private func changePage(_ delta: Int) {
        let next = min(max(0, currentPage + delta), pageCount - 1)
        guard next != currentPage else { return }
        page = next
        selectedID = nil
        returnSelected = false
    }
}

private struct HGSSPageArrow: View {
    let pointsRight: Bool
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 2, y: 2))
            path.addLine(to: CGPoint(x: size.width - 2, y: size.height / 2))
            path.addLine(to: CGPoint(x: 2, y: size.height - 2))
            path.closeSubpath()
            context.fill(path, with: .color(.blue.opacity(0.5)))
            context.stroke(path, with: .color(.white), lineWidth: 2)
        }
        .frame(width: HGSS.ds(22), height: HGSS.ds(22))
        .scaleEffect(x: pointsRight ? 1 : -1, y: 1)
        .opacity(isEnabled ? 1 : 0.3)
        .contentShape(Rectangle())
    }
}

/// Blue-and-white pocket glyphs redrawn on an integer pixel grid from the HGSS strip.
private struct HGSSPocketIcon: View {
    let isBall: Bool
    var body: some View {
        Canvas { context, _ in
            let bottle = [
                ".....wwwwww.....", "....wbbbbbbw....", "....wbbbbbbw....", "....wwwwwwww....",
                "...wbbbbbbbbw...", "...wbbbbbbbbw...", "...wbbbbbbbbw...", "...wwwwwwwwww...",
                "...wbbbbbbbbw...", "...wbbbbbbbbw...", "...wbbbbbbbbw...", "...wbbbbbbbbw...",
                "...wwwwwwwwww...", "................", "................", "................",
            ]
            let ball = [
                ".....wwwwww.....", "...wwbbbbbbww...", "..wbbbbbbbbbbw..", ".wbbbbbbbbbbbbw.",
                ".wbbbbbbbbbbbbw.", "wbbbbwwwwwwbbbbw", "wbbbwbbbbbbwbbbw", "wwwwwwbbbbwwwwww",
                "wbbbwbbbbbbwbbbw", "wbbbbwwwwwwbbbbw", ".wbbbbbbbbbbbbw.", ".wbbbbbbbbbbbbw.",
                "..wbbbbbbbbbbw..", "...wwbbbbbbww...", ".....wwwwww.....", "................",
            ]
            for (y, row) in (isBall ? ball : bottle).enumerated() {
                for (x, pixel) in row.enumerated() where pixel != "." {
                    context.fill(Path(CGRect(x: x * 2, y: y * 2, width: 2, height: 2)),
                        with: .color(pixel == "w" ? .white : Color(red: 0, green: 0.39, blue: 1)))
                }
            }
        }
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
}

struct HGSSResourceSprite: View {
    @Environment(\.hgssAssetBundle) private var assetBundle
    let name: String
    let size: CGFloat
    var body: some View {
        Group {
            if let url = assetBundle.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            } else {
                HGSSBallMark()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// App-authored disc using highlight, body and accent swatches from the HGSS type palettes.
struct TechnicalMachineIcon: View {
    var item: InventoryItem? = nil
    @Environment(\.displayScale) private var displayScale
    @Environment(\.hgssAssetBundle) private var assetBundle

    var body: some View {
        if let item, let image = HGSSBagArtwork.image("item-\(item.rawValue)", in: assetBundle) {
            Image(nsImage: image).resizable().interpolation(.none).scaledToFit().accessibilityHidden(true)
        } else {
            drawnDisc
        }
    }

    // Item icon NCLR entries 398–413 and 610, using palette indices 14, 5 and 9.
    private static let swatches: [String: (glint: UInt32, body: UInt32, accent: UInt32)] = [
        "fighting": (0xFFEFE7, 0xEFB57B, 0xE77300),
        "dragon": (0xE7F7FF, 0x9CC6FF, 0xFFB584),
        "water": (0xEFF7F7, 0xA5CEF7, 0x4AA5EF),
        "psychic": (0xFFF7F7, 0xFFD6CE, 0xFFADA5),
        "normal": (0xFFFFFF, 0xE7E7E7, 0xC6C6C6),
        "poison": (0xFFEFE7, 0xFFBD94, 0xB563DE),
        "ice": (0xFFFFFF, 0xC6F7FF, 0x84D6EF),
        "grass": (0xEFF7F7, 0xB5F7CE, 0x6BEFA5),
        "fire": (0xFFEFDE, 0xFFCE84, 0xEFAD21),
        "dark": (0xEFF7F7, 0xA5CECE, 0x529CA5),
        "steel": (0xEFF7F7, 0xC6C6C6, 0x529CA5),
        "electric": (0xFFFFDE, 0xFFE77B, 0xFFC600),
        "ground": (0xFFFFDE, 0xFFFF7B, 0xDEC642),
        "ghost": (0xFFEFFF, 0xE7BDF7, 0xB563DE),
        "rock": (0xFFFFFF, 0xEFDEAD, 0xD6B542),
        "flying": (0xF7F7FF, 0xADEFFF, 0xC6C6C6),
        "bug": (0xEFF7F7, 0xD6F7B5, 0xA5EF6B),
    ]

    private static func color(_ rgb: UInt32, brightness: Double = 1) -> Color {
        Color(.sRGB, red: Double((rgb >> 16) & 255) * brightness / 255,
              green: Double((rgb >> 8) & 255) * brightness / 255,
              blue: Double(rgb & 255) * brightness / 255)
    }

    /// Fallback for sources without the original artwork (public snapshots).
    private var drawnDisc: some View {
        Canvas { context, size in
            let disc = [
                "................",
                ".....####.......",
                "...##wggg##.....",
                "..#wwgggggg#....",
                ".#wgggggttgg#...",
                ".#gggg##tggg#...",
                ".#ggg#..#ggggr#.",
                ".#ggg#..#ggggr#.",
                ".#rggg##ggggtr#.",
                "..#rgggggggttr#.",
                "..#rrggggtttr#..",
                "...##rrtttrr#...",
                ".....#######....",
                "................",
                "................",
                "................",
            ]
            let palette = item?.technicalMachineType.flatMap { Self.swatches[$0] }
                ?? (glint: 0xFFFFFF, body: 0xB0E8E3, accent: 0x47ABA0)
            let colors: [Character: Color] = [
                "#": HGSS.ink, "w": Self.color(palette.glint), "g": Self.color(palette.body),
                "t": Self.color(palette.accent), "r": Self.color(palette.accent, brightness: 0.72),
            ]
            let scale = max(1, displayScale)
            let cell = max(1, floor(min(size.width, size.height) * scale / 16)) / scale
            let origin = CGPoint(x: floor((size.width - 16 * cell) * scale / 2) / scale,
                                 y: floor((size.height - 16 * cell) * scale / 2) / scale)

            func draw(_ rows: [String], xOffset: Int = 0, yOffset: Int = 0) {
                for (y, row) in rows.enumerated() {
                    for (x, pixel) in row.enumerated() {
                        guard let color = colors[pixel] else { continue }
                        let rect = CGRect(x: origin.x + CGFloat(x + xOffset) * cell,
                                          y: origin.y + CGFloat(y + yOffset) * cell,
                                          width: cell, height: cell)
                        context.fill(Path(rect), with: .color(color))
                    }
                }
            }

            draw(disc)
            if item?.isHiddenMachine == true {
                draw([".####", "#wwt#", "#ttt#", "#####"], xOffset: 10, yOffset: 10)
            }
        }
        .accessibilityHidden(true)
    }
}

extension InventoryItem {
    /// The machine number shown in the bag (TM03 → 3, HM01 → 1).
    var technicalMachineNumber: Int? { category == .technicalMachines ? Int(rawValue.dropFirst(2)) : nil }

    static var technicalMachineTypeSamples: [Self] {
        var types = Set<String>()
        return allCases.filter { item in
            guard let type = item.technicalMachineType else { return false }
            return types.insert(type).inserted
        }
    }

    /// `item-<kebab id>` from `scripts/export-hgss-revival-items.py`.
    var hgssSpriteName: String { "item-\(heldID)" }
}

/// Original HGSS bag images exported by `scripts/export-hgss-bag-artwork.py`, drawn at 2× DS pixels.
enum HGSSBagArtwork {
    static func image(_ name: String, in bundle: Bundle) -> NSImage? {
        guard let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSBagArtwork")
            ?? bundle.url(forResource: name, withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }

    /// Sized from the bitmap's pixels: a PNG's density metadata can shrink `NSImage.size`.
    static func view(_ image: NSImage) -> some View {
        let pixels = image.representations.first.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? image.size
        return Image(nsImage: image).resizable().interpolation(.none)
            .frame(width: HGSS.ds(pixels.width), height: HGSS.ds(pixels.height))
            .accessibilityHidden(true)
    }
}

private extension InventoryCategory {
    var bagArtworkName: String? {
        switch self {
        case .medicine: "medicine"
        case .balls: "balls"
        case .technicalMachines: "machines"
        case .items: "items"
        case .berries: "berries"
        case .pp, .vitamins, .heldItems: nil
        }
    }
}

private enum BagFocus { case grid, pockets, pages }
