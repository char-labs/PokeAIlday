import PetDomain
import SwiftUI

/// Which part of 통신 is open.
enum CommunicationMode: Equatable {
    case menu, trade, battle

    /// A trade or a battle in progress (or one the panel returns to) skips the chooser.
    static func resolved(_ mode: CommunicationMode, tradeInProgress: Bool, battleInProgress: Bool = false) -> CommunicationMode {
        guard mode == .menu else { return mode }
        return tradeInProgress ? .trade : battleInProgress ? .battle : mode
    }
}

/// 통신: choose 교환 or 대전 (spec 2026-11-28-local-network-battle, screen 1).
struct HGSSCommunicationMenu: View {
    var pending: CommunicationMode? = nil
    var sender: String? = nil
    let onTrade: () -> Void
    let onBattle: () -> Void
    let onBack: () -> Void
    @State private var cursor = 0

    private var rows: [(title: String, icon: String, action: () -> Void)] {
        [(L10n.t("교환"), PopoverDestination.trade.icon, onTrade), (L10n.t("대전"), PopoverDestination.battle.icon, onBattle)]
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                HGSSMenuHeading(title: L10n.t("통신"), icon: PopoverDestination.trade.icon)
                Spacer()
            }
            .padding(.horizontal, 6)
            VStack(spacing: HGSS.Metrics.inset) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    Button(action: row.action) {
                        HGSSMenuButtonLabel(title: row.title, icon: row.icon,
                            notices: pending == (index == 0 ? .trade : .battle) ? [sender, L10n.t("새 신청")].compactMap { $0 } : [])
                            .pixelPanel(fill: cursor == index ? HGSS.darkGreen : HGSS.menuGreen, lineWidth: 1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white)
                    .onHover { if $0 { cursor = index } }
                }
            }
            .padding(EdgeInsets(top: HGSS.Metrics.inset, leading: 12, bottom: HGSS.Metrics.inset, trailing: 12))
            Spacer(minLength: 0)
            HGSSPromptBar(text: L10n.t("근처 트레이너와 교환하거나 대전해요."), buttonHeight: HGSS.Metrics.menuButtonHeight, onBack: onBack)
                .padding(4)
        }
        .padding(4)
        .frame(width: 512, height: 384, alignment: .topLeading)
        .environment(\.colorScheme, .light)
        .gameKeyboard(priority: 20) { key in
            switch key {
            case .up, .down: cursor = 1 - cursor
            case .confirm: rows[cursor].action()
            case .cancel, .back: onBack()
            default: return false
            }
            return true
        }
    }
}

/// A saved card can be unblocked even when it is no longer advertised.
struct NearbyBlockPanel: View {
    let nearby: [TradeTrainer]
    let blocked: [UUID]
    var names: [UUID: String] = [:]
    var directID: UUID? = nil
    let incoming: TradeTrainer?
    let save: (UUID, Bool) -> Bool
    let onBack: () -> Void

    @State private var selection: UUID?
    @State private var pending: UUID?
    @State private var confirms = false
    @State private var error: String?

    static func cards(nearby: [TradeTrainer], blocked: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return (Array(blocked.reversed()) + nearby.map(\.id)).filter { seen.insert($0).inserted }
    }

    private var cards: [UUID] { Self.cards(nearby: nearby, blocked: blocked) }
    private static let pageSize = 4
    private var page: Int { (selection.flatMap { cards.firstIndex(of: $0) } ?? 0) / Self.pageSize }
    private var target: UUID? { incoming?.id ?? directID ?? pending }

    private func title(_ id: UUID) -> String {
        let name = names[id] ?? incoming?.name ?? nearby.first(where: { $0.id == id })?.name
        return [name, "ID No. " + TrainerProfile.idText(for: id)].compactMap { $0 }.joined(separator: "  ")
    }

    var body: some View {
        VStack(spacing: HGSS.Metrics.inset) {
            Text(L10n.t("차단 관리")).hgssDialogue(ink: .white)
            if let id = target {
                Spacer()
                Text(title(id)).hgssDialogue(ink: .white).hgssFit()
                HGSSDialogueText(text: error ?? (blocked.contains(id)
                    ? L10n.t("차단을 풀까요?") : L10n.t("교환과 대전 신청을 차단할까요?"))).hgssDialoguePanel()
                HGSSContextMenuWindow(titles: error == nil ? [L10n.t("예"), L10n.t("아니요")] : [L10n.t("돌아가기")],
                                      selectedIndex: confirms || error != nil ? 0 : 1, accessibilityLabel: title(id)) {
                    if $0 == 0, error == nil { change(id) } else { back() }
                }
                Spacer()
            } else {
                if cards.isEmpty {
                    Spacer()
                    HGSSDialogueText(text: L10n.t("차단한 트레이너도 근처 트레이너도 없어요.")).hgssDialoguePanel()
                    Spacer()
                } else {
                    let ids = cards
                    let start = page * Self.pageSize
                    ForEach(Array(ids.dropFirst(start).prefix(Self.pageSize)), id: \.self) { id in
                        Button { choose(id) } label: {
                            HStack {
                                Text(title(id)).hgssDialogue(ink: .white, compact: true).hgssFit()
                                Spacer()
                                Text(blocked.contains(id) ? L10n.t("차단 해제") : L10n.t("차단"))
                                    .hgssDialogue(ink: .white, compact: true)
                            }
                            .padding(.horizontal, HGSS.Metrics.gap)
                            .frame(height: HGSS.Metrics.menuButtonHeight)
                            .pixelPanel(fill: (selection ?? ids.first) == id ? HGSS.darkGreen : HGSS.menuGreen, lineWidth: 1)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    if ids.count > Self.pageSize {
                        HStack {
                            Button("◀") { selection = ids[max(0, start - Self.pageSize)] }
                                .disabled(start == 0)
                            Text("\(page + 1) / \((ids.count - 1) / Self.pageSize + 1)").hgssDialogue(ink: .white)
                            Button("▶") {
                                let next = start + Self.pageSize
                                if ids.indices.contains(next) { selection = ids[next] }
                            }
                            .disabled(start + Self.pageSize >= ids.count)
                        }
                        .buttonStyle(HGSSButtonStyle(selected: false))
                    }
                }
                HGSSPromptBar(text: L10n.t("차단 목록 · {count}명", ["count": "\(blocked.count)"]), onBack: onBack)
            }
        }
        .padding(HGSS.Metrics.gap)
        .frame(width: HGSS.Metrics.canvas.width, height: HGSS.Metrics.canvas.height)
        .background(HGSSTrainerCardArt(name: "lower-background"))
        .onChange(of: cards) { _, ids in
            if let selection, !ids.contains(selection) { self.selection = nil }
        }
        .gameKeyboard(priority: 30) { key in
            let ids = cards
            switch key {
            case .cancel, .back: back()
            case .confirm:
                if error != nil { back() }
                else if let target { if confirms { change(target) } else { back() } }
                else if let id = selection ?? ids.first { choose(id) }
            case .up, .down, .left, .right:
                if target != nil { confirms.toggle() }
                else if !ids.isEmpty {
                    let index = selection.flatMap { ids.firstIndex(of: $0) } ?? 0
                    let step = key == .up || key == .left ? -1 : 1
                    selection = ids[(index + step + ids.count) % ids.count]
                }
            default: return false
            }
            return true
        }
    }

    private func choose(_ id: UUID) {
        selection = id
        pending = id
        confirms = false
    }

    private func back() {
        if pending == nil { onBack() }
        else { pending = nil; confirms = false; error = nil }
    }

    private func change(_ id: UUID) {
        let blocking = !blocked.contains(id)
        if blocking, blocked.count >= TrainerGame.blockedTraderLimit {
            error = L10n.t("차단 목록이 가득 찼어요. 먼저 한 명을 해제해 주세요.")
        } else if save(id, blocking) {
            selection = nil
            back()
        } else {
            error = L10n.t("차단 목록을 저장하지 못했어요.")
        }
    }
}


/// The cursor indexes the whole list, followed by the footer buttons.
struct NearbyPage {
    static let size = 3
    let count: Int
    let cursor: Int
    var last: Int { max(0, count - 1) / Self.size }
    var number: Int { min(last, max(0, cursor) / Self.size) }
    var start: Int { number * Self.size }
    func next(_ step: Int) -> Int {
        let page = (number + step + last + 1) % (last + 1)
        return min(max(0, count - 1), page * Self.size + min(cursor, max(0, count - 1)) % Self.size)
    }

    static func relocated(_ cursor: Int, from old: [UUID], to new: [UUID]) -> Int {
        guard old.indices.contains(cursor) else { return old.isEmpty ? 0 : new.count + max(0, cursor - old.count) }
        // A departure must not turn the next Enter into a request to a different person.
        return new.firstIndex(of: old[cursor]) ?? new.count
    }
}

struct NearbyPageButtons: View {
    let page: NearbyPage
    @Binding var cursor: Int

    var body: some View {
        if page.last > 0 {
            HStack(spacing: HGSS.Metrics.gap) {
                Spacer()
                Button("◀") { cursor = page.next(-1) }
                Text("\(page.number + 1) / \(page.last + 1)").hgssDialogue(ink: .white, compact: true)
                Button("▶") { cursor = page.next(1) }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, HGSS.Metrics.gap)
            .frame(height: HGSS.Metrics.buttonHeight)
        }
    }
}
