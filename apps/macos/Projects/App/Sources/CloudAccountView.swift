import AppKit
import SwiftUI
import PetDomain

struct CloudUnavailableView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.t("이 버전에서는 로그인할 수 없어요."), systemImage: "icloud.slash").font(.headline)
            Text(L10n.t("계정 서버가 설정되지 않았어요. 이 Mac에서는 로그인 없이도 모험을 계속하고 저장할 수 있어요."))
                .fixedSize(horizontal: false, vertical: true)
        }.padding(24).frame(width: 400)
    }
}

struct CloudAccountView: View {
    let model: CloudAccount
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label(model.login.map { "@\($0)" } ?? L10n.t("계정 및 클라우드 저장"), systemImage: "person.crop.circle")
                        .font(.title2.bold())
                    Spacer()
                    if model.busy { ProgressView().controlSize(.small) }
                }
                if let message = model.message { Text(message).foregroundStyle(.secondary) }
                if model.owner == nil {
                    Text(L10n.t("처음 로그인하면 계정을 만들어요. 클라우드 저장은 로그인한 뒤 따로 켤 수 있어요."))
                    Button(L10n.t("웹에서 GitHub 또는 Google로 로그인")) { model.perform { try await model.signIn() } }
                        .buttonStyle(.borderedProminent)
                } else {
                    if !model.providers.isEmpty {
                        HStack {
                            Text(L10n.t("로그인 방법")).font(.headline)
                            Spacer()
                            ForEach(CloudTransport.Provider.allCases, id: \.rawValue) { provider in
                                if model.providers.contains(provider) {
                                    Label(provider == .github ? "GitHub" : "Google", systemImage: "checkmark.circle.fill")
                                } else {
                                    Button(provider == .github ? L10n.t("GitHub 연결") : L10n.t("Google 연결")) {
                                        model.perform { try await model.signIn(linking: provider) }
                                    }
                                }
                            }
                        }
                        Divider()
                    }
                    sync
                    if let history = model.history {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L10n.t("온라인 대전 전적")).font(.headline)
                                Text(L10n.t("{wins}승 {losses}패 {draws}무", [
                                    "wins": String(history.onlineWins), "losses": String(history.onlineLosses), "draws": String(history.onlineDraws)
                                ]))
                                Text(L10n.t("클라우드 모험 · 재대결에서 이긴 상대 {rematches}명 · 리그 {league}승",
                                            ["rematches": String(history.rematchWins), "league": String(history.leagueWins)]))
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(6)
                        }
                    }
                    CloudSocialView(model: model).id(model.owner)
                    sessions
                }
            }
            .disabled(model.busy)
            .padding(24)
        }
        .frame(width: 490, height: model.owner == nil ? 280 : 580)
        .alert(L10n.t("회원탈퇴할까요?"), isPresented: $confirmDelete) {
            Button(L10n.t("다음에"), role: .cancel) {}
            Button(L10n.t("회원탈퇴"), role: .destructive) { model.perform { try await model.leave(delete: true) } }
        } message: {
            Text(L10n.t("서버의 계정과 클라우드 저장을 삭제해요. 이 Mac의 모험과 GitHub 프로필은 그대로 남아요."))
        }
    }

    @ViewBuilder private var sync: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(L10n.t("이 Mac에서 클라우드 저장"), isOn: Binding(get: { model.enabled }, set: { model.setConsent($0) }))
                .toggleStyle(.switch).font(.headline)
            Text(L10n.t("트레이너 정보, 별명과 모험 진행 상황을 계정에 저장해요. 다른 기기에서 이어서 플레이할 수 있어요. 작업 기록과 근처 대전 전적은 보내지 않아요."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.enabled {
                HStack {
                    Button(L10n.t("지금 동기화")) { model.perform { try await model.synchronize() } }
                    if let date = model.lastSync {
                        Text(date, format: .dateTime.month().day().hour().minute()).foregroundStyle(.secondary)
                    }
                }
                if let conflict = model.conflict {
                    let game = model.store.game
                    Text(L10n.t("선택한 모험으로 두 기기의 저장을 맞춰요. 두 진행 상황을 합치지는 않아요."))
                    choice(.mac, L10n.t("이 Mac"), game.active?.name ?? "—", game.active?.progression.profile.level ?? 0, game.gymBadgeTier)
                        .disabled(game.pokemon.isEmpty)
                    choice(.cloud, L10n.t("클라우드"), conflict.name, conflict.level, conflict.badges)
                    Button(L10n.t("백업 폴더 열기")) { NSWorkspace.shared.open(conflict.folder) }
                }
            }
        }
    }

    private func choice(_ choice: CloudAccount.Choice, _ title: String, _ name: String, _ level: Int, _ badges: Int) -> some View {
        Button {
            model.perform { try await model.synchronize(choice: choice) }
        } label: {
            Text(L10n.t("{source} 선택 · {name} Lv.{level} · 배지 {count}개",
                        ["source": title, "name": name, "level": String(level), "count": String(badges)]))
        }
    }

    @ViewBuilder private var sessions: some View {
        Divider()
        HStack {
            Text(L10n.t("로그인한 기기")).font(.headline)
            Spacer()
            Button(L10n.t("새로고침")) { model.perform { try await model.loadAccount() } }
        }
        ForEach(model.devices, id: \.deviceId) { device in
            HStack {
                Text(device.deviceName)
                Spacer()
                if device.deviceId == model.api.device { Text(L10n.t("이 Mac")).foregroundStyle(.secondary) }
                else { Button(L10n.t("연결 해제")) { model.perform { try await model.revoke(device.deviceId) } } }
            }
        }
        HStack {
            Button(L10n.t("로그아웃")) { model.perform { try await model.leave(delete: false) } }
            Spacer()
            Button(L10n.t("회원탈퇴"), role: .destructive) { confirmDelete = true }
        }
    }
}
