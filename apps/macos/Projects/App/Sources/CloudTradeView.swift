import AppKit
import PetDomain
import SwiftUI

/// The API owns the transaction. Never commit the preview game or reserve a local party slot.
struct CloudTradeView: View {
    let model: CloudAccount
    @State private var peer = ""
    @State private var selection: UUID?
    @State private var trades: [Exchange] = []
    @State private var pending: Approval?
    @State private var unavailable = false
    @State private var loaded = false
    @State private var expanded = false

    private static let endpoint = "/v1/cloud/trades"

    private struct Exchange: Decodable, Identifiable {
        let id: UUID
        let sender: UUID
        let recipient: UUID
        let status: String
        let firstId: UUID
        let secondId: UUID?
        let firstVersion: Int
        let secondVersion: Int?
        let firstPet: GamePokemon?
        let secondPet: GamePokemon?

        var active: Bool { status == "OFFERED" || status == "ACCEPTED" }

        // Cloud snapshots omit local counters. Restore the required progression field for decoding only.
        static func decode(_ data: Data) throws -> [Self] {
            let object = try JSONSerialization.jsonObject(with: data)
            let rows: [[String: Any]]
            if let list = object as? [[String: Any]] { rows = list }
            else if let response = object as? [String: Any] { rows = [response] }
            else { throw CloudError.invalidResponse }
            return try rows.map { row in
                var item = row
                for key in ["firstPet", "secondPet"] {
                    guard var pet = row[key] as? [String: Any], var progression = pet["progression"] as? [String: Any] else { continue }
                    progression["processedTokenCount"] = 0
                    pet["progression"] = progression
                    if pet["heldItem"] as? String == InventoryItem.expShare.heldID { pet.removeValue(forKey: "heldItem") }
                    item[key] = pet
                }
                let trade = try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: item))
                guard trade.firstPet == nil || trade.firstPet?.id == trade.firstId,
                      trade.secondPet == nil || trade.secondPet?.id == trade.secondId else { throw CloudError.invalidResponse }
                return trade
            }
        }
    }

    private struct Command: Encodable {
        let action: String
        var peer: UUID?
        var pokemon: UUID?
        var version: Int?
    }

    private struct Approval: Identifiable {
        let id: UUID
        let owner: UUID
        let outgoing: GamePokemon
        let incoming: GamePokemon
        let version: Int?
        let action: String
    }

    private var selected: GamePokemon? { model.store.game.pokemon.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading) {
            if model.enabled, !unavailable, let owner = model.owner {
                DisclosureGroup(L10n.t("온라인 교환"), isExpanded: $expanded) {
                    VStack(alignment: .leading, spacing: 10) {
                        Button(L10n.t("새로고침")) { refresh() }
                        if loaded {
                            TextField(L10n.t("상대 계정 ID"), text: $peer)
                            Picker(L10n.t("보낼 포켓몬"), selection: $selection) {
                                Text("—").tag(nil as UUID?)
                                ForEach(model.store.game.pokemon) { pet in
                                    Text(label(pet)).tag(Optional(pet.id))
                                }
                            }
                            let target = UUID(uuidString: peer.trimmingCharacters(in: .whitespacesAndNewlines))
                            Button(L10n.t("교환 신청")) {
                                if let target, let selected {
                                    submit(UUID(), owner: owner, command: Command(action: "OFFER", peer: target, pokemon: selected.id), giving: selected)
                                }
                            }.disabled(target == nil || target == owner || selected == nil || model.conflict != nil)
                            ForEach(trades.filter(\.active)) { trade in
                                Divider()
                                proposal(trade, owner: owner)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                }
            }
        }
        .task(id: model.enabled ? model.owner : nil) {
            peer = ""
            selection = nil
            pending = nil
            trades = []
            unavailable = false
            loaded = false
            expanded = false
            guard model.enabled, let owner = model.owner else { return }
            // Probe once after sign-in. Poll only while the user is looking at trades.
            while model.busy {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            if !Task.isCancelled && model.owner == owner { refresh() }
        }
        .task(id: expanded) {
            guard expanded, let owner = model.owner else { return }
            while !Task.isCancelled && model.owner == owner && !unavailable {
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                if !model.busy, pending == nil, model.isWindowActive {
                    refresh()
                }
            }
        }
        .alert(item: $pending) { choice in
            Alert(title: Text(L10n.t("포켓몬을 교환할까요?")),
                  message: Text(label(choice.outgoing) + " ⇄ " + label(choice.incoming) + "\n" +
                      L10n.t("학습장치는 보내지 않고 가방에 돌려놔요. 교환으로 진화하면 지닌 도구를 쓸 수 있어요.")),
                  primaryButton: .default(Text(choice.action == "ACCEPT" ? L10n.t("교환 수락") : L10n.t("교환 확정"))) {
                      let command = Command(action: choice.action, pokemon: choice.action == "ACCEPT" ? choice.outgoing.id : nil)
                      submit(choice.id, owner: choice.owner, command: command, giving: choice.outgoing,
                             receiving: choice.incoming, expectedVersion: choice.version)
                  }, secondaryButton: .cancel(Text(L10n.t("다음에"))))
        }
    }

    private func label(_ pet: GamePokemon) -> String {
        var result = (pet.isShiny ? "★ " : "") + PokemonDisplayName.name(for: pet.name) + " Lv.\(pet.progression.profile.level)"
        if let item = pet.heldItemDisplayName { result += " · " + item }
        let species = KantoSpecies.species(named: pet.name)
        let evolution = species?.tradeEvolution ?? KantoSpecies.heldItemTradeEvolution(of: pet.name, holding: pet.heldItem)?.target
        if let evolution { result += " → " + PokemonDisplayName.name(for: evolution.name) }
        return result
    }

    @ViewBuilder private func proposal(_ trade: Exchange, owner: UUID) -> some View {
        let sender = trade.sender == owner
        let canAccept = !sender && trade.status == "OFFERED"
        let canConfirm = sender && trade.status == "ACCEPTED"
        let mine = sender ? trade.firstPet : trade.secondPet
        let other = sender ? trade.secondPet : trade.firstPet
        Text((sender ? trade.recipient : trade.sender).uuidString).textSelection(.enabled).font(.caption.monospaced())
        if let mine { Text(L10n.t("보낼 포켓몬") + " · " + label(mine)) }
        if let other { Text(L10n.t("받는 포켓몬") + " · " + label(other)) }
        if !canAccept && !canConfirm { Text(L10n.t("교환을 기다리고 있어요.")) }
        HStack {
            if let other, canAccept || canConfirm {
                Button(canAccept ? L10n.t("교환 수락") : L10n.t("교환 확정")) {
                    guard let giving = canAccept ? selected : model.store.game.pokemon.first(where: { $0.id == trade.firstId }) else { return }
                    pending = Approval(id: trade.id, owner: owner, outgoing: giving, incoming: other,
                                       version: canConfirm ? trade.firstVersion : nil, action: canAccept ? "ACCEPT" : "CONFIRM")
                }.disabled(model.conflict != nil || (canAccept && selected == nil))
            }
            Button(L10n.t("교환 취소")) { submit(trade.id, owner: owner, command: Command(action: "CANCEL")) }
        }
    }

    private func refresh() {
        guard let owner = model.owner, model.enabled else { return }
        model.perform {
            do {
                let rows = try await Exchange.decode(model.request(Self.endpoint))
                guard model.owner == owner, model.enabled else { return }
                let activeIDs = Set(trades.filter(\.active).map(\.id))
                trades = rows.filter { $0.sender == owner || $0.recipient == owner }
                loaded = true
                if trades.contains(where: { $0.status == "COMPLETED" && activeIDs.contains($0.id) }) {
                    try await synchronizeResult()
                }
            } catch CloudError.http(404) {
                unavailable = true
            }
        }
    }

    private func submit(_ id: UUID, owner: UUID, command: Command, giving: GamePokemon? = nil,
                        receiving: GamePokemon? = nil, expectedVersion: Int? = nil) {
        model.perform {
            guard owner == model.owner, model.enabled else { return }
            var request = command
            if let giving {
                guard model.conflict == nil else { return }
                _ = try model.availableStore()
                let cloud = try await CloudSnapshot.read(model.request("/v1/cloud/save"))
                let revision = model.store.gameRevision
                var copy = model.store.game
                let game = copy
                let fingerprint = try await Task.detached { try CloudSnapshot(game).fingerprint }.value
                _ = try model.availableStore()
                guard owner == model.owner, model.enabled, model.store.canCommitLocalSave(from: revision),
                      copy.pokemon.first(where: { $0.id == giving.id }) == giving,
                      fingerprint == cloud.snapshot.fingerprint, expectedVersion == nil || expectedVersion == cloud.version
                else { throw CloudSnapshot.Issue.changed }
                let rejection: TradeRejection?
                if let receiving {
                    rejection = copy.trade(giving: giving.id, receiving: receiving)
                    // Native trade rebuilds stats, ability and moves. The server commits the immutable offer,
                    // so reject discrepancies instead of relying on this discarded preview to correct them.
                    if rejection == nil {
                        guard var rebuilt = copy.pokemon.first(where: { $0.id == receiving.id }) else {
                            throw CloudSnapshot.Issue.incompatible
                        }
                        rebuilt.progression = receiving.progression // arrival changes friendship and evolution
                        guard rebuilt == receiving else {
                            model.message = TradeRejection.illegalPokemon.message
                            return
                        }
                    }
                } else {
                    rejection = copy.tradeRejection(giving: giving.id)
                }
                if let rejection {
                    model.message = rejection.message
                    return
                }
                if request.action != "CONFIRM" { request.version = cloud.version }
            }
            let data = try await model.request(Self.endpoint + "/" + id.uuidString, method: "POST", body: JSONEncoder().encode(request))
            guard let response = try Exchange.decode(data).first, response.id == id,
                  response.sender == owner || response.recipient == owner else { throw CloudError.invalidResponse }
            trades.removeAll { $0.id == id }
            trades.insert(response, at: 0)
            if response.status == "COMPLETED" { try await synchronizeResult() }
            if response.status == "STALE" || response.status == "EXPIRED" { throw CloudSnapshot.Issue.changed }
        }
    }

    private func synchronizeResult() async throws {
        model.message = L10n.t("교환이 끝났어요. 클라우드 저장을 확인해 주세요.")
        if model.conflict == nil { try await model.synchronize() }
    }
}
