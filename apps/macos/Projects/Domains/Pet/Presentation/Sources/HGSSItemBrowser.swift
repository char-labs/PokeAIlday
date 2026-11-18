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
        /// Shop entries with a ceiling open the HGSS quantity box before the purchase confirmation.
        var maximumQuantity: Int? = nil
        var unitPrice = 0
        var heldQuantity = 0
        /// Why a shop entry cannot be bought, and the unlock condition shown under its held count.
        var refusal: String? = nil
        var requirement: String? = nil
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
    @State private var page = 0
    @State var quantity = 1
    @State var confirmingQuantity = false
    @State private var confirmYes = true
    @State private var selectedID: InventoryItem?
    @State private var returnSelected = false
    @State var showsAction = false
    @State private var dismissNotice: String?
    @State private var purchaseCompleted = false
    @State private var actionNavigation = ItemActionNavigation()
    @Environment(\.hgssAssetBundle) private var assetBundle

    private var pageCount: Int { max(1, (entries.count + 5) / 6) }
    private var currentPage: Int { min(page, pageCount - 1) }
    private var visible: [Entry] { Array(entries.dropFirst(currentPage * 6).prefix(6)) }
    private var selected: Entry? { visible.first { $0.id == selectedID } ?? visible.first }
    private var pocketColor: Color {
        category == .balls ? HGSS.ballGold : HGSS.medicineOrange
    }

    var body: some View {
        Group {
            if usesShopArtwork, let money {
                HGSSShopScreen(mode: shopMode, money: money, visible: visible, selected: selected,
                    returnSelected: returnSelected, page: currentPage, pageCount: pageCount, quantity: quantity,
                    prompt: selected.map(shopPrompt) ?? "",
                    confirmYes: quantityMaximum != nil ? confirmYes : actionNavigation.index == 1,
                    onSlot: open, onPage: changePage,
                    onBack: { if actionVisible { dismissAction() } else { onCancel() } },
                    onStep: { quantity = Self.tap(quantity, by: $0, maximum: quantityMaximum ?? 1) },
                    onBuy: { confirmYes = true; confirmingQuantity = true },
                    onYes: { if quantityMaximum != nil { buy() } else if let selected { action(selected.item) } },
                    onNo: { if quantityMaximum != nil { confirmingQuantity = false } else { dismissAction() } })
            } else {
                classic
            }
        }
        .gameKeyboard(priority: 20, handle: handleKey)
        .onAppear { actionNavigation.reset(hasAction: selected != nil || emptyAction != nil) }
        .onChange(of: actionVisible) { _, visible in
            quantity = 1; confirmingQuantity = false; confirmYes = true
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
    private var classic: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if let money {
                    Text(L10n.t("소지금\n¥{money}", ["money": "\(money)"])).hgssDialogue(ink: .white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                ForEach(categories) { pocket in
                    Button {
                        category = pocket
                    } label: {
                        VStack(spacing: 0) {
                            HGSSPocketIcon(isBall: pocket == .balls)
                            Text(pocket.displayName).font(HGSS.text(.secondary))
                        }
                        .frame(width: 52, height: 56)
                        .background(HGSSFrame().fill(category == pocket ? pocketColor : .white))
                        .overlay { HGSSFrame().stroke(category == pocket ? HGSS.ink : HGSS.slate, lineWidth: 2) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("{pocket} 포켓", ["pocket": pocket.displayName]))
                    .accessibilityAddTraits(category == pocket ? .isSelected : [])
                }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, HGSS.Metrics.inset)
            .frame(height: HGSS.Metrics.itemHeader)
            .background(money == nil ? HGSS.paper : HGSS.slate, in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { if money != nil { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) } }

            Spacer().frame(height: HGSS.Metrics.gap)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: HGSS.Metrics.gap), GridItem(.flexible(), spacing: HGSS.Metrics.gap)], spacing: HGSS.Metrics.gap) {
                ForEach(0..<6, id: \.self) { index in
                    if index < visible.count {
                        slot(visible[index])
                    } else {
                        HGSSFrame().stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                            .frame(height: HGSS.Metrics.itemSlot).accessibilityHidden(true)
                    }
                }
            }
            .frame(height: HGSS.Metrics.itemGrid)

            Spacer().frame(height: HGSS.ds(8))

            HStack(spacing: 16) {
                Button { changePage(-1) } label: { HGSSPageArrow(pointsRight: false) }
                    .disabled(currentPage == 0).accessibilityLabel(L10n.t("이전 페이지"))
                Text("\(currentPage + 1) / \(pageCount)").hgssDialogue(ink: .white, compact: true)
                Button { changePage(1) } label: { HGSSPageArrow(pointsRight: true) }
                    .disabled(currentPage + 1 == pageCount).accessibilityLabel(L10n.t("다음 페이지"))
                Spacer()
                Button(L10n.t("돌아가기"), action: onCancel)
                    .buttonStyle(HGSSButtonStyle(selected: returnSelected))
                    .frame(width: HGSS.ds(62), height: HGSS.ds(22))
                    .accessibilityAddTraits(returnSelected ? .isSelected : [])
            }
            .buttonStyle(.plain)
            .frame(height: HGSS.Metrics.itemFooter)
        }
        .padding(HGSS.Metrics.inset)
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
        .foregroundStyle(HGSS.ink)
        .background(money == nil ? pocketColor : HGSS.shopBlue)
        .disabled(actionVisible && !entries.isEmpty)
        .accessibilityHidden(actionVisible && !entries.isEmpty)
        .overlay(alignment: .bottom) {
            if actionVisible {
              VStack(alignment: .leading, spacing: HGSS.Metrics.gap) {
                if let selected {
                    HStack {
                        HGSSResourceSprite(name: selected.item.hgssSpriteName, size: 60)
                        Text(selected.item.displayName).font(HGSS.text())
                    }
                    Text(activeNotice ?? quantityPrompt(selected) ?? selected.explanation).hgssDialogue()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let maximum = quantityMaximum {
                        quantityControls(selected, maximum: maximum)
                    } else {
                    HStack {
                        Button(L10n.t("취소"), action: dismissAction)
                            .buttonStyle(HGSSButtonStyle(selected: actionNavigation.index == 0))
                            .accessibilityValue(actionNavigation.index == 0 ? L10n.t("선택됨") : "")
                        Spacer()
                        Button(purchaseCompleted ? L10n.t("확인") : selected.actionTitle) {
                            if purchaseCompleted { dismissAction() } else { action(selected.item) }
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
                Text(quantityMaximum != nil && !confirmingQuantity ? L10n.t("↑↓ 1개 · ←→ 10개 · Enter 결정 · Esc 취소") : L10n.t("← → 선택 · Enter 확인 · Esc 돌아가기")).font(HGSS.font(12))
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
        quantityPrompt(entry) ?? L10n.t("{item} {quantity}개, 모두 ¥{total}이에요. 괜찮을까요?",
            ["item": entry.item.displayName, "quantity": "1", "total": "\(entry.unitPrice)"])
    }

    private func open(_ entry: Entry) {
        returnSelected = false
        selectedID = entry.id; dismissNotice = notice; purchaseCompleted = false; showsAction = true
        actionNavigation.reset(hasAction: true)
    }

    private var activeNotice: String? { notice == dismissNotice ? nil : notice }

    private var actionVisible: Bool { showsAction || (money != nil && entries.isEmpty) || activeNotice != nil }

    private func dismissAction() {
        purchaseCompleted = false
        if entries.isEmpty { onCancel() }
        else { showsAction = false; dismissNotice = notice }
    }

    private func changePocket(backwards: Bool) -> Bool {
        guard money == nil, let index = categories.firstIndex(of: category), !categories.isEmpty else { return false }
        category = categories[(index + (backwards ? categories.count - 1 : 1)) % categories.count]
        return true
    }

    private func handleKey(_ key: GameKey) -> Bool {
        if usesShopArtwork, case .message = shopMode {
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
        if actionVisible {
            // Empty pockets remain explorable; a real item confirmation owns all other input.
            if entries.isEmpty, case .pocket(let backwards) = key { return changePocket(backwards: backwards) }
            let hasAction = selected != nil || emptyAction != nil
            switch actionNavigation.handle(key, hasAction: hasAction, canAct: purchaseCompleted || (selected?.canAct ?? (emptyAction != nil))) {
            case .dismiss: dismissAction()
            case .activate:
                if purchaseCompleted { dismissAction(); return true }
                if let selected { action(selected.item) } else { emptyAction?() }
            case .help: return false
            case .consumed: break
            }
            return true
        }
        if key == .cancel || key == .back { onCancel(); return true }
        switch key {
        case .confirm:
            if returnSelected { onCancel() }
            else if selected != nil { showsAction = true; actionNavigation.reset(hasAction: true) }
        case .up, .down, .left, .right, .number:
            if money != nil { moveShopSelection(key) }
            else if key == .left || key == .right { return changePocket(backwards: key == .left) }
            else if let index = visible.firstIndex(where: { $0.id == selected?.id }) {
                selectedID = visible[GameListNavigation.move(key, index: index, selectable: Array(visible.indices))].id
            }
        case .previousPage: changePage(-1)
        case .nextPage: changePage(1)
        case .pocket(let backwards):
            return changePocket(backwards: backwards)
        default: return false
        }
        return true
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
        let isSelected = !returnSelected && selected?.id == entry.id
        return Button { open(entry) } label: {
            HStack(spacing: 4) {
                HGSSResourceSprite(name: entry.item.hgssSpriteName, size: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.item.displayName).font(HGSS.text()).lineLimit(1)
                    Text(entry.detail).font(HGSS.text(.secondary)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .frame(height: HGSS.Metrics.itemSlot)
            .background {
                HGSSFrame().fill(money == nil ? Color(white: 0.73) : HGSS.shopSlot)
                    .overlay(alignment: .top) { Color.white.frame(height: HGSS.ds(18)) }
                    .clipShape(HGSSFrame())
            }
            .overlay { HGSSFrame().stroke(isSelected ? HGSS.selection : HGSS.ink, lineWidth: isSelected ? 4 : 2) }
            .overlay { if isSelected { HGSSFrame().stroke(.white, lineWidth: 1).padding(3) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.item.displayName), \(entry.detail)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
            return L10n.t("{item} {quantity}개, 모두 ¥{total}이에요. 괜찮을까요?",
                ["item": entry.item.displayName, "quantity": "\(quantity)", "total": "\(entry.unitPrice * quantity)"])
        }
        return L10n.t("{item|을/를} 몇 개 살까요?", ["item": entry.item.displayName])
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
                Text("¥\(total)").hgssDialogue()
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

extension InventoryItem {
    var hgssSpriteName: String {
        let names: [InventoryItem: String] = [
            .pokeBall: "poke-ball", .greatBall: "great-ball", .ultraBall: "ultra-ball",
            .potion: "potion", .superPotion: "super-potion", .hyperPotion: "hyper-potion", .maxPotion: "max-potion",
            .antidote: "antidote", .burnHeal: "burn-heal", .iceHeal: "ice-heal", .awakening: "awakening",
            .paralyzeHeal: "paralyze-heal", .fullHeal: "full-heal", .ether: "ether", .maxEther: "max-ether", .ppUp: "pp-up", .revive: "revive", .revivalHerb: "revival-herb",
        ]
        return "item-\(names[self] ?? rawValue)"
    }
}
