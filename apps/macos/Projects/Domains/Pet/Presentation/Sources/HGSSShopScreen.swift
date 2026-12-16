import AppKit
import PetDomain
import SwiftUI

/// What a shop is paid in. BP is Platinum's `MART_TYPE_FRONTIER` (the mart screen paid in Battle Points) and the HGSS
/// Pokéathlon shop's way of selling for points on the same screen.
enum HGSSCurrency: Equatable {
    case yen, battlePoints

    func amount(_ value: Int) -> String { self == .yen ? L10n.t("{money}원", ["money": "\(value)"]) : "\(value) BP" }
    var balanceTitle: String { self == .yen ? L10n.t("소지금") : "BP" }
    var buyTitle: String { self == .yen ? L10n.t("산다") : L10n.t("교환") }

    func quantityQuestion(item: String) -> String {
        self == .yen ? L10n.t("{item|을/를} 몇 개 살까요?", ["item": item]) : L10n.t("{item|을/를} 몇 개 교환할까요?", ["item": item])
    }

    func confirmation(item: String, quantity: Int, total: Int) -> String {
        self == .yen
            ? L10n.t("{item} {quantity}개, {total}원이에요. 괜찮을까요?", ["item": item, "quantity": "\(quantity)", "total": "\(total)"])
            : L10n.t("{item} {quantity}개,\n{total} BP예요. 괜찮을까요?", ["item": item, "quantity": "\(quantity)", "total": "\(total)"])
    }
}

/// HGSS mart touch screen drawn from the original artwork (`HGSSShopArtwork`, exported by
/// `scripts/export-hgss-shop-artwork.py`). Every coordinate is a DS pixel taken from overlay 31:
/// window templates (ov31_0225DBD4 / ov31_0225EC58 / ov31_0225EE88), sprite templates
/// (ov03_022594F8), cursor stops (ov03_0225949E) and touch boxes (ov31_0225EE44 / ov31_0225EE60).
struct HGSSShopScreen: View {
    enum Mode: Equatable {
        case list
        case quantity(maximum: Int)
        case confirm
        /// A result or refusal the player dismisses with any button, like the original dialogue.
        case message(String)
    }

    let mode: Mode
    let money: Int
    let visible: [HGSSItemBrowser.Entry]
    let selected: HGSSItemBrowser.Entry?
    let returnSelected: Bool
    let page: Int
    let pageCount: Int
    let quantity: Int
    let prompt: String
    let productDescription: String?
    let confirmYes: Bool
    let onSlot: (HGSSItemBrowser.Entry) -> Void
    let onPage: (Int) -> Void
    let onBack: () -> Void
    let onStep: (Int) -> Void
    let onBuy: () -> Void
    let onYes: () -> Void
    let onNo: () -> Void
    var currency = HGSSCurrency.yen
    @Environment(\.hgssAssetBundle) private var bundle

    static let ink = Color(red: 90 / 255, green: 90 / 255, blue: 107 / 255)
    /// OBJ cell origins relative to the sprite position (`shop-artwork-manifest.json`).
    private static let anchors: [String: CGPoint] = [
        "shop-cursor-slot": CGPoint(x: -48, y: -24), "shop-cursor-page": CGPoint(x: -24, y: -16),
        "shop-cursor-back": CGPoint(x: -32, y: -16), "shop-page-left": CGPoint(x: -24, y: -16),
        "shop-page-right": CGPoint(x: -24, y: -16), "shop-back": CGPoint(x: -32, y: -16),
        "shop-back-b": CGPoint(x: -48, y: -16), "shop-up": CGPoint(x: -16, y: -16),
        "shop-down": CGPoint(x: -16, y: -24), "shop-buy": CGPoint(x: -40, y: -16),
    ]
    private static let iconCenters = [CGPoint(x: 22, y: 59), CGPoint(x: 150, y: 59), CGPoint(x: 22, y: 100),
                                      CGPoint(x: 150, y: 100), CGPoint(x: 22, y: 139), CGPoint(x: 150, y: 139)]

    static func isAvailable(in bundle: Bundle) -> Bool { url("shop-list", in: bundle) != nil }

    private static func url(_ name: String, in bundle: Bundle) -> URL? {
        bundle.url(forResource: name, withExtension: "png", subdirectory: "HGSSShopArtwork")
            ?? bundle.url(forResource: name, withExtension: "png")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch mode {
            case .list: list
            case .quantity(let maximum):
                chosen(background: "shop-quantity")
                quantityControls(maximum: maximum)
                dialogue(prompt)
            case .confirm:
                chosen(background: "shop-confirm")
                confirmation
                dialogue(prompt)
                confirmDescription
            case .message(let text):
                if selected == nil { list.disabled(true).accessibilityHidden(true) }
                else { chosen(background: "shop-confirm") }
                dialogue(text)
                Button(action: onBack) { Color.clear.frame(width: 512, height: 384).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel(L10n.t("확인"))
            }
        }
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Product list (screen 17 + plates of screen 18)

    @ViewBuilder private var list: some View {
        image("shop-list", x: 0, y: 0)
        text(currency.balanceTitle, x: 8, y: 0, width: 72, color: .white)
        text(currency.amount(money), x: 8, y: 16, width: 72, alignment: .trailing, color: .white)
        ForEach(Array(visible.enumerated()), id: \.element.id) { index, entry in
            let column = CGFloat(index % 2), row = CGFloat(index / 2)
            let isSelected = !returnSelected && selected?.id == entry.id
            Button { onSlot(entry) } label: {
                ZStack(alignment: .topLeading) {
                    image("shop-slot", x: 0, y: 0)
                    text(entry.item.itemName, x: 40, y: 3, width: 80)
                    text(entry.detail, x: 66, y: 19, width: 54)
                }
                .frame(width: 248, height: 76, alignment: .topLeading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(entry.item.itemName), \(entry.detail)")
            .accessibilityHint(entry.item.shopUsageDescription)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .offset(x: (2 + 128 * column) * 2, y: (37 + 40 * row) * 2)
            icon(entry, center: Self.iconCenters[index])
            if isSelected { sprite("shop-cursor-slot", x: 48 + 128 * column, y: 56 + 40 * row) }
        }
        if page > 0 {
            control("shop-page-left", x: 24, y: 176, label: L10n.t("이전 페이지")) { onPage(-1) }
        }
        if page + 1 < pageCount {
            control("shop-page-right", x: 64, y: 176, label: L10n.t("다음 페이지")) { onPage(1) }
        }
        text("\(page + 1)/\(pageCount)", x: 80, y: 168, width: 56, color: .white)
        control("shop-back", x: 224, y: 176, label: L10n.t("돌아가기"), action: onBack)
        text(L10n.t("돌아가기"), x: 196, y: 168, width: 56, alignment: .center, color: .white).allowsHitTesting(false)
        if returnSelected { sprite("shop-cursor-back", x: 224, y: 176) }
    }

    // MARK: Chosen product (screens 19 / 20)

    /// The chosen product's plate at the top (name window (12,7), icon moved to (86,76)) and the
    /// "In Bag" window (1,13) on the left plate.
    @ViewBuilder private func chosen(background: String) -> some View {
        image(background, x: 0, y: 0)
        if let selected {
            text(selected.item.itemName, x: 96, y: 56, width: 90)
            text(selected.detail, x: 132, y: 72, width: 54)
            icon(selected, center: CGPoint(x: 86, y: 76))
            text(L10n.t("가진 수"), x: 8, y: 108, width: 64)
            text("\(selected.heldQuantity)", x: 8, y: 124, width: 64, alignment: .trailing)
            if let requirement = selected.requirement {
                // Not in the original (HGSS marts have no locked products): under the held count.
                text(L10n.t("구입 조건"), x: 8, y: 150, width: 240, color: .white)
                text(requirement, x: 8, y: 166, width: 240, color: .white)
            }
        }
    }

    @ViewBuilder private func quantityControls(maximum: Int) -> some View {
        text("\(quantity / 10)", x: 128, y: 116, width: 16, alignment: .center)
        text("\(quantity % 10)", x: 160, y: 116, width: 16, alignment: .center)
        text(currency.amount((selected?.unitPrice ?? 0) * quantity), x: 184, y: 116, width: 64, alignment: .trailing)
            .accessibilityLabel(L10n.t("{quantity}개", ["quantity": "\(quantity)"]))
        // The original hides the tens arrows below ten purchasable items and every arrow at one.
        if maximum >= 10 {
            control("shop-up", x: 136, y: 104, label: "+10") { onStep(10) }
            control("shop-down", x: 136, y: 152, label: "−10") { onStep(-10) }
        }
        if maximum > 1 {
            control("shop-up", x: 168, y: 104, label: "+1") { onStep(1) }
            control("shop-down", x: 168, y: 152, label: "−1") { onStep(-1) }
        }
        // The original marks these with the DS A and B buttons; this app confirms with Enter and cancels with Esc.
        control("shop-buy", x: 136, y: 176, label: currency.buyTitle, action: onBuy)
        keyCap(x: 105, width: 15) { EnterGlyph().stroke(.white, lineWidth: 2) }
        text(currency.buyTitle, x: 123, y: 168, width: 50, color: .white).allowsHitTesting(false)
        control("shop-back-b", x: 224, y: 176, label: L10n.t("돌아가기"), action: onBack)
        keyCap(x: 185, width: 17) { Text(verbatim: "Esc").font(HGSS.font(12)).foregroundStyle(.white) }
        text(L10n.t("돌아가기"), x: 204, y: 168, width: 48, color: .white).allowsHitTesting(false)
    }

    /// YesNoPrompt at tile (26,6): two 48×32 buttons stacked on the right edge.
    @ViewBuilder private var confirmation: some View {
        choice(L10n.t("예"), art: confirmYes ? "shop-yes-selected" : "shop-yes", y: 48, selected: confirmYes, action: onYes)
        choice(L10n.t("아니요"), art: confirmYes ? "shop-no" : "shop-no-selected", y: 80, selected: !confirmYes, action: onNo)
    }

    private func choice(_ title: String, art: String, y: CGFloat, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                artwork(art)
                Text(title).hgssDialogue(ink: Self.ink).hgssFit(minimumScale: HGSS.Fit.tight)
                    .frame(width: 80)
            }
            .frame(width: 96, height: 64).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        .offset(x: 416, y: y * 2)
    }

    /// While asking, the prize description keeps the original's own window at the bottom (window (5,18) 27×6).
    @ViewBuilder private var confirmDescription: some View {
        if let productDescription {
            Text(productDescription).hgssDialogue(compact: true)
                .hgssFit(lines: 2, minimumScale: HGSS.Fit.tight)
                .hgssDialoguePanel()
                // Spans the screen like the dialogue above, flush with the bottom edge as that one is with the top.
                .frame(width: HGSS.Metrics.canvas.width)
                .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height, alignment: .bottom)
                .allowsHitTesting(false)
        }
    }

    /// Dialogue window (2,1) 27×4 with its 8 px frame, covering the money header as in the original. It spans the
    /// screen's full width instead of DS x 8-240, like the bag's windows (user report 2026-12-06).
    private func dialogue(_ message: String) -> some View {
        // The confirmation needs both lines; its prize was described while choosing the quantity.
        let productDescription = mode == .confirm ? nil : productDescription
        return VStack(alignment: .leading, spacing: 6) {
            Group {
                if mode == .confirm, currency == .yen, productDescription == nil, L10n.language == .korean {
                    // Prefer a whole sentence per line when the price sentence fits at native size.
                    ViewThatFits(in: .horizontal) {
                        HGSSDialogueText(text: message, ink: Self.ink).fixedSize()
                        HGSSDialogueText(text: message.replacingOccurrences(of: ". ", with: ".\n"), ink: Self.ink).fixedSize()
                        HGSSDialogueText(text: message, ink: Self.ink)
                    }
                } else {
                    HGSSDialogueText(text: message, ink: Self.ink, lines: productDescription == nil ? 2 : 1)
                }
            }
            .layoutPriority(1)
            if let productDescription {
                Text(productDescription).hgssDialogue(compact: true)
                    .hgssFit(lines: 2, minimumScale: HGSS.Fit.tight)
            }
        }
            .hgssDialoguePanel(height: productDescription == nil ? HGSS.Metrics.dialogueLine * 2 : 72)
            .frame(width: HGSS.Metrics.canvas.width)
            .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: Drawing

    /// A small dark key cap in the place of the original round A/B glyph (13 DS px tall, centred on y 176).
    private func keyCap(x: CGFloat, width: CGFloat, @ViewBuilder glyph: () -> some View) -> some View {
        glyph()
            .frame(width: width * 2, height: 26)
            .background(Self.ink, in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(.white, lineWidth: 2) }
            .offset(x: x * 2, y: 339)
            .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func artwork(_ name: String) -> some View {
        Group {
            if let url = Self.url(name, in: bundle), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none)
                    .frame(width: image.size.width * 2, height: image.size.height * 2)
            }
        }
        .accessibilityHidden(true)
    }

    private func image(_ name: String, x: CGFloat, y: CGFloat) -> some View {
        artwork(name).offset(x: x * 2, y: y * 2)
    }

    private func sprite(_ name: String, x: CGFloat, y: CGFloat) -> some View {
        let anchor = Self.anchors[name] ?? .zero
        return image(name, x: x + anchor.x, y: y + anchor.y).allowsHitTesting(false)
    }

    private func control(_ name: String, x: CGFloat, y: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        let anchor = Self.anchors[name] ?? .zero
        return Button(action: action) { artwork(name).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityLabel(label)
            .offset(x: (x + anchor.x) * 2, y: (y + anchor.y) * 2)
    }

    private func icon(_ entry: HGSSItemBrowser.Entry, center: CGPoint) -> some View {
        HGSSResourceSprite(name: entry.item.hgssSpriteName, size: HGSS.Metrics.itemIcon)
            .offset(x: center.x * 2 - HGSS.Metrics.itemIcon / 2, y: center.y * 2 - HGSS.Metrics.itemIcon / 2).allowsHitTesting(false)
    }

    /// One 16 px text line at a window position.
    /// Galmuri sits one DS pixel higher in its line than the ROM font, hence the 2 pt nudge.
    private func text(_ string: String, x: CGFloat, y: CGFloat, width: CGFloat,
                      alignment: Alignment = .leading, color: Color = HGSSShopScreen.ink) -> some View {
        Text(verbatim: string).hgssDialogue(ink: color).hgssFit(minimumScale: HGSS.Fit.tight)
            .frame(width: width * 2, height: 32, alignment: alignment)
            .offset(x: x * 2, y: y * 2 + 2)
    }
}

/// Return-key arrow: down the right side, then left to an arrowhead.
private struct EnterGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX + 7, y: rect.midY - 7))
        path.addLine(to: CGPoint(x: rect.midX + 7, y: rect.midY + 3))
        path.addLine(to: CGPoint(x: rect.midX - 7, y: rect.midY + 3))
        path.move(to: CGPoint(x: rect.midX - 3, y: rect.midY - 1))
        path.addLine(to: CGPoint(x: rect.midX - 7, y: rect.midY + 3))
        path.addLine(to: CGPoint(x: rect.midX - 3, y: rect.midY + 7))
        return path
    }
}
