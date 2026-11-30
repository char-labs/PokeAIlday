import AppKit
import PetDomain
import SwiftUI

struct PvpBattlePanel: View {
    let battle: PvpBattle
    let owner: UUID
    let inventory: Inventory
    let busy: Bool
    let feedback: String?
    let sprite: (String) -> NSImage?
    let onAction: (PvpAction) -> Void
    let onRefresh: () -> Void
    let onClose: () -> Void
    @State private var showsBag = false
    @State private var selectedPPItem: InventoryItem?
    @State private var confirmsForfeit = false

    private var own: PvpBattle.Participant? { battle.participants.first { $0.owner == owner } }
    private var foe: PvpBattle.Participant? { battle.participants.first { $0.owner != owner } }
    private var disabled: Bool { busy || !battle.isActive || own?.submitted != false || battle.failureCode != nil }

    var body: some View {
        VStack(spacing: 0) {
            if let own, let foe {
                HGSSBattleScene(frame: BattleAnimationFrame(player: own.pokemon, opponent: foe.pokemon),
                    sprite: sprite, message: message, mode: .link, partyCount: 1)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L10n.t("통신대전 · {turn}턴", ["turn": "\(battle.turn)"])).font(HGSS.font(18, bold: true))
                        Spacer()
                        if battle.isActive {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(L10n.t("{seconds}초", ["seconds": "\(max(0, Int(battle.deadline.timeIntervalSince(context.date))))"]))
                            }
                        }
                        Button(L10n.t("새로 확인"), action: onRefresh)
                    }
                    if let feedback { Text(feedback).font(HGSS.font(14)) }
                    if !battle.isActive {
                        Text(battle.status == "VOID" ? L10n.t("전투가 취소되어 아이템과 HP·PP를 복구했습니다.") :
                            battle.winner == owner ? L10n.t("승리했습니다!") : battle.winner == nil ? L10n.t("무승부입니다.") : L10n.t("패배했습니다."))
                        Button(L10n.t("확인"), action: onClose)
                    } else if own.submitted {
                        Text(L10n.t("상대의 선택을 기다리고 있습니다. 창을 닫아도 대전은 유지됩니다."))
                    } else if let item = selectedPPItem {
                        Text(L10n.t("{item|을/를} 사용할 기술을 골라 주세요.", ["item": item.displayName]))
                        ForEach(Array(own.pokemon.moves.enumerated()), id: \.offset) { slot, move in
                            Button("\(MoveDisplayName.name(for: move.name))  \(move.pp)/\(move.maxPP)") {
                                send(kind: "ITEM", slot: slot, item: item.rawValue)
                            }.disabled(disabled || move.pp >= move.maxPP)
                        }
                        Button(L10n.t("돌아가기")) { selectedPPItem = nil }
                    } else if showsBag {
                        ScrollView {
                            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())]) {
                                ForEach(InventoryItem.allCases.filter { [.medicine, .pp].contains($0.category) && $0 != .ppUp && inventory.quantity(of: $0) > 0 }) { item in
                                    Button("\(item.displayName) ×\(inventory.quantity(of: item))") {
                                        if item.category == .pp { selectedPPItem = item }
                                        else { send(kind: "ITEM", item: item.rawValue) }
                                    }.disabled(disabled || !canUse(item, on: own.pokemon))
                                }
                            }
                        }
                        Button(L10n.t("돌아가기")) { showsBag = false }
                    } else {
                        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 10) {
                            ForEach(Array(own.pokemon.moves.enumerated()), id: \.offset) { slot, move in
                                Button("\(MoveDisplayName.name(for: move.name, moveId: move.moveId, localizedName: move.displayName))  PP \(move.pp)/\(move.maxPP)") {
                                    send(kind: "MOVE", slot: slot)
                                }.disabled(disabled || move.pp <= 0 || move.supported == false)
                            }
                            if own.pokemon.moves.allSatisfy({ $0.pp == 0 }) {
                                Button(L10n.t("발버둥")) { send(kind: "MOVE", slot: -1) }.disabled(disabled)
                            }
                        }
                        HStack {
                            Button(L10n.t("가방")) { showsBag = true }.disabled(disabled)
                            Spacer()
                            Button(L10n.t("기권")) { confirmsForfeit = true }.disabled(disabled)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(16).frame(width: 512, height: 384)
                .background(HGSS.paper).foregroundStyle(HGSS.ink).font(HGSS.font(16))
                .buttonStyle(HGSSButtonStyle())
            }
        }
        .confirmationDialog(L10n.t("기권하면 패배하며 사용한 아이템은 돌아오지 않습니다."), isPresented: $confirmsForfeit) {
            Button(L10n.t("기권"), role: .destructive) { send(kind: "FORFEIT") }
        }
    }
    private var message: String {
        if battle.failureCode != nil && battle.isActive { return L10n.t("전투를 복구하고 있습니다. 잠시 기다려 주세요.") }
        return battle.events.last(where: { $0.message != nil })?.message ?? L10n.t("포켓몬은 무엇을 할까?")
    }
    private func send(kind: String, slot: Int? = nil, item: String? = nil) {
        onAction(PvpAction(turn: battle.turn, kind: kind, moveSlot: slot, item: item))
        showsBag = false; selectedPPItem = nil
    }
    private func canUse(_ item: InventoryItem, on pokemon: GamePokemon) -> Bool {
        if pokemon.hp <= 0 { return false }
        if item.healingAmount != nil { return pokemon.hp < pokemon.maxHP }
        if item.category == .pp { return pokemon.moves.contains { $0.pp < $0.maxPP } }
        return pokemon.status.map { item.cures($0) } ?? false
    }
}
