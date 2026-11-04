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
        var id: InventoryItem { item }
    }

    let categories: [InventoryCategory]
    @Binding var category: InventoryCategory
    let entries: [Entry]
    let money: Int?
    let notice: String?
    let emptyMessage: String
    let emptyAction: (() -> Void)?
    let action: (InventoryItem) -> Void
    @State private var page = 0
    @State private var selectedID: InventoryItem?

    private var pageCount: Int { max(1, (entries.count + 5) / 6) }
    private var currentPage: Int { min(page, pageCount - 1) }
    private var visible: [Entry] { Array(entries.dropFirst(currentPage * 6).prefix(6)) }
    private var selected: Entry? { visible.first { $0.id == selectedID } ?? visible.first }
    private var pocketColor: Color {
        category == .balls ? Color(red: 0.94, green: 0.72, blue: 0.16) : Color(red: 1, green: 0.48, blue: 0.21)
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                ForEach(categories) { pocket in
                    Button {
                        category = pocket
                    } label: {
                        HStack(spacing: 2) {
                            HGSSPocketIcon(isBall: pocket == .balls)
                            Text(pocket.displayName).font(HGSS.font(14))
                        }
                        .padding(.horizontal, 4)
                        .background(HGSSFrame().fill(category == pocket ? pocketColor : .white))
                        .overlay { HGSSFrame().stroke(category == pocket ? HGSS.ink : HGSS.slate, lineWidth: 2) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(pocket.displayName) 포켓")
                    .accessibilityAddTraits(category == pocket ? .isSelected : [])
                }
                Spacer(minLength: 0)
                if let money {
                    Text("소지금\n¥\(money)").font(HGSS.font(14)).multilineTextAlignment(.trailing)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 34)
            .background(HGSS.paper)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(0..<6, id: \.self) { index in
                    if index < visible.count {
                        slot(visible[index])
                    } else {
                        HGSSFrame().stroke(.white.opacity(0.65), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                            .frame(height: 48).accessibilityHidden(true)
                    }
                }
            }
            .padding(.horizontal, 4)

            HStack(spacing: 16) {
                Button { changePage(-1) } label: { HGSSPageArrow(pointsRight: false) }
                    .disabled(currentPage == 0).accessibilityLabel("이전 페이지")
                Text("\(currentPage + 1) / \(pageCount)").font(HGSS.font(16)).foregroundStyle(.white)
                Button { changePage(1) } label: { HGSSPageArrow(pointsRight: true) }
                    .disabled(currentPage + 1 == pageCount).accessibilityLabel("다음 페이지")
            }
            .buttonStyle(.plain)
            .frame(height: 22)

            HStack(spacing: 6) {
                if let selected {
                    HGSSResourceSprite(name: selected.item.hgssSpriteName, size: 32)
                    Text(notice ?? selected.explanation).font(HGSS.font(14))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(selected.actionTitle) { action(selected.item) }
                        .disabled(!selected.canAct)
                } else {
                    Text(emptyMessage).font(HGSS.font(14))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let emptyAction {
                        Button("상점으로", action: emptyAction)
                    }
                }
            }
            .padding(6)
            .frame(minHeight: 40)
            .background(HGSSFrame().fill(.white))
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.updatesFrequently)
        }
        .padding(4)
        .foregroundStyle(HGSS.ink)
        .background(money == nil ? pocketColor : Color(red: 0.20, green: 0.59, blue: 0.98))
        .onChange(of: category) { _, _ in page = 0; selectedID = nil }
        .onChange(of: entries.map(\.id)) { _, _ in
            page = min(page, pageCount - 1)
            if !visible.contains(where: { $0.id == selectedID }) { selectedID = nil }
        }
    }

    private func slot(_ entry: Entry) -> some View {
        let isSelected = selected?.id == entry.id
        return Button { selectedID = entry.id } label: {
            HStack(spacing: 4) {
                HGSSResourceSprite(name: entry.item.hgssSpriteName, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.item.displayName).font(HGSS.font(16))
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Text(entry.detail).font(HGSS.font(14)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .frame(height: 48)
            .background {
                HGSSFrame().fill(money == nil ? Color(white: 0.73) : Color(red: 0.67, green: 0.78, blue: 0.82))
                    .overlay(alignment: .top) { Color.white.frame(height: 24) }
                    .clipShape(HGSSFrame())
            }
            .overlay { HGSSFrame().stroke(isSelected ? .red : HGSS.ink, lineWidth: isSelected ? 3 : 2) }
            .overlay { if isSelected { HGSSFrame().stroke(.white, lineWidth: 1).padding(3) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(entry.item.displayName), \(entry.detail)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func changePage(_ delta: Int) {
        page = min(max(0, currentPage + delta), pageCount - 1)
        selectedID = nil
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
        .frame(width: 26, height: 22)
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
    let name: String
    let size: CGFloat
    var body: some View {
        Group {
            if let url = Bundle.main.url(forResource: name, withExtension: "png"), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
            } else {
                HGSSBallMark()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private extension InventoryItem {
    var hgssSpriteName: String {
        let names: [InventoryItem: String] = [
            .pokeBall: "poke-ball", .greatBall: "great-ball", .ultraBall: "ultra-ball",
            .potion: "potion", .superPotion: "super-potion", .hyperPotion: "hyper-potion", .maxPotion: "max-potion",
            .antidote: "antidote", .burnHeal: "burn-heal", .iceHeal: "ice-heal", .awakening: "awakening",
            .paralyzeHeal: "paralyze-heal", .fullHeal: "full-heal", .ether: "ether", .maxEther: "max-ether", .ppUp: "pp-up",
        ]
        return "item-\(names[self] ?? rawValue)"
    }
}
