import SwiftUI
import PetDomain

/// Casual matches use a server-side copy of the last synced lead and never replace a local battle or its HP.
struct CloudSocialView: View {
    let model: CloudAccount
    @State private var recipient = ""
    @State private var invitations: [BattleInvitation] = []
    @State private var battle: PvpBattle?
    @State private var confirmForfeit = false
    private let inbox = "/v1/battle-invitations"

    var body: some View {
        if let owner = model.owner {
            Divider()
            Text(L10n.t("내 계정 ID")).font(.headline)
            Text(owner.uuidString).font(.body.monospaced()).textSelection(.enabled)
            DisclosureGroup(L10n.t("온라인 대전")) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L10n.t("마지막으로 동기화한 대표 포켓몬으로 대전해요. 모험의 HP와 PP는 줄지 않아요."))
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button(L10n.t("대전과 신청 새로고침")) { model.perform { try await refresh() } }
                    if let battle { match(battle, owner) }
                    if battle?.isActive != true { invites(owner) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            }
            CloudTradeView(model: model)
        }
    }

    @ViewBuilder private func invites(_ owner: UUID) -> some View {
        HStack {
            TextField(L10n.t("상대 계정 ID"), text: $recipient)
            let id = UUID(uuidString: recipient.trimmingCharacters(in: .whitespacesAndNewlines))
            Button(L10n.t("대전 신청")) {
                guard let id, id != owner else { return }
                model.perform {
                    _ = try model.availableStore()
                    let body = try JSONEncoder().encode(["recipientId": id.uuidString, "requestId": UUID().uuidString])
                    _ = try await model.request(inbox, method: "POST", body: body)
                    recipient = ""
                    try await refresh()
                }
            }.disabled(!model.enabled || id == nil || id == owner || model.conflict != nil)
        }
        ForEach(invitations) { invite in
            HStack {
                if invite.recipientId == owner {
                    Text(invite.senderName)
                    Spacer()
                    Button(L10n.t("대전 수락")) { respond(invite, .accepted) }.disabled(!model.enabled || model.conflict != nil)
                    Button(L10n.t("거절")) { respond(invite, .declined) }
                } else {
                    Text(invite.recipientName)
                    Spacer()
                    Button(L10n.t("신청 취소")) { respond(invite, .cancelled) }
                }
            }
        }
    }

    private func respond(_ invite: BattleInvitation, _ status: BattleInvitation.Status) {
        model.perform {
            if status == .accepted { _ = try model.availableStore() }
            let body = try JSONEncoder().encode(["status": status.rawValue])
            _ = try await model.request("\(inbox)/\(invite.id)/response", method: "POST", body: body)
            try await refresh()
        }
    }

    @MainActor private func refresh() async throws {
        let snapshot = try await model.request("/v1/pvp/current")
        battle = snapshot.isEmpty ? nil : try CloudTransport.wireDecoder().decode(PvpBattle.self, from: snapshot)
        let list = try await JSONDecoder().decode(InvitationInbox.self, from: model.request(inbox))
        guard list.userId == model.owner else { throw CloudError.expired }
        invitations = list.invitations.filter { $0.isPending() }
    }

    @ViewBuilder private func match(_ match: PvpBattle, _ owner: UUID) -> some View {
        ForEach(match.participants, id: \.owner) { player in
            HStack {
                Text(player.owner == owner ? L10n.t("나") : L10n.t("상대"))
                Text(player.pokemon.name).bold()
                Spacer()
                Text("HP \(player.pokemon.hp)/\(player.pokemon.maxHP)").monospacedDigit()
            }
        }
        if let message = match.events.last(where: { $0.message != nil })?.message { Text(message) }
        if match.isActive, let player = match.participants.first(where: { $0.owner == owner }) {
            if player.submitted {
                Text(L10n.t("상대의 선택을 기다려요. 잠시 뒤 새로고침해 주세요."))
            } else {
                Text(match.deadline, style: .timer).monospacedDigit()
                let moves = player.pokemon.moves
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                    ForEach(Array(moves.enumerated()), id: \.offset) { index, move in
                        let status = move.supported == false ? L10n.t("온라인 미지원") : "PP \(move.pp)"
                        Button("\(move.displayName ?? move.name) · \(status)") { submit(match, slot: index) }
                            .disabled(move.pp <= 0 || move.supported == false)
                    }
                    if moves.allSatisfy({ $0.pp <= 0 }) {
                        Button(L10n.t("발버둥")) { submit(match, slot: -1) }
                    }
                }
                Button(L10n.t("기권")) { confirmForfeit = true }
                    .confirmationDialog(L10n.t("기권하면 패배해요."), isPresented: $confirmForfeit, titleVisibility: .visible) {
                        Button(L10n.t("기권"), role: .destructive) { submit(match, slot: nil) }
                    }
            }
        } else if match.status == "VOID" {
            Text(L10n.t("무효 대전"))
        } else {
            Text(match.winner == nil ? L10n.t("무승부") : match.winner == owner ? L10n.t("승리") : L10n.t("패배"))
        }
    }

    private func submit(_ match: PvpBattle, slot: Int?) {
        guard let owner = model.owner else { return }
        let key = model.api.scope + ".\(owner).pvp"
        model.perform {
            let defaults = model.store.defaults
            let pending = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(PendingPvpAction.self, from: $0) }
            let action: PvpAction
            if let pending, pending.battleID == match.id, pending.action.turn == match.turn {
                guard pending.action.moveSlot == slot else {
                    model.message = L10n.t("먼저 새로고침한 뒤 같은 행동을 다시 선택해 주세요.")
                    return
                }
                action = pending.action
            } else {
                action = PvpAction(turn: match.turn, kind: slot == nil ? "FORFEIT" : "MOVE", moveSlot: slot)
                defaults.set(try JSONEncoder().encode(PendingPvpAction(battleID: match.id, action: action)), forKey: key)
            }
            do {
                let data = try await model.request("/v1/pvp/\(match.id)/actions", method: "POST", body: JSONEncoder().encode(action))
                battle = try CloudTransport.wireDecoder().decode(PvpBattle.self, from: data)
                defaults.removeObject(forKey: key)
            } catch CloudError.http(let status) where (400..<500).contains(status) && status != 429 {
                defaults.removeObject(forKey: key)
                throw CloudError.http(status)
            }
        }
    }
}
