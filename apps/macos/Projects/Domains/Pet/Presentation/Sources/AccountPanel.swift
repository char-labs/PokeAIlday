import PetDomain
import SwiftUI

struct AccountPanelState {
    var isSigningIn = false
    var showsDeviceSessions = false
    var accountConfirmation: Bool?
}

struct AccountPanel<Store: TokenUsageViewState>: View {
    var store: Store
    @Binding var state: AccountPanelState
    let onCheckUpdates: (Bool) -> Void
    let onInvitations: () -> Void

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 10) {
            Button(L10n.t("업데이트 확인")) { onCheckUpdates(true) }
            LanguageSettingRow()
            Text(store.notificationStatus).font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L10n.t("알림 허용")) { Task { await store.refreshNotificationPermission(request: true) } }
                Button(L10n.t("알림 설정")) { store.openNotificationSettings() }
                if (store.online?.isSignedIn == true) {
                    Button(L10n.t("배틀 신청")) { onInvitations(); Task { await store.online?.refreshBattleInvitations(force: true) } }
                }
            }
            if let message = store.notificationMessage { Text(message).font(HGSS.font(14)) }
            Text((store.online?.isSignedIn == true) ? L10n.t("계정 연결됨") : L10n.t("계정 연결"))
                .font(HGSS.font(18, bold: true))
            Text((store.online?.isSignedIn == true) ? L10n.t("GitHub · 포켓몬과 저장 데이터를 동기화합니다.") : L10n.t("로그인하고 다른 기기에서도 모험을 이어가세요."))
                .font(HGSS.font(14)).foregroundStyle(HGSS.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !(store.online?.isSignedIn == true) {
                ProviderLoginButton(providerName: "GitHub", isLoading: state.isSigningIn, action: {
                    state.isSigningIn = true
                    Task {
                        await store.online?.signInAndSync()
                        state.isSigningIn = false
                    }
                }, icon: { PixelGitHubIcon() })
            } else {
                HStack(spacing: 8) {
                    PixelGitHubIcon().frame(width: 24, height: 24)
                    Text(L10n.t("GitHub 연결됨")).font(HGSS.font(14))
                }
                .padding(8).background(HGSS.darkGreen).foregroundStyle(.white)
            }
            if let syncStatus = store.syncStatus { Text(syncStatus).font(HGSS.font(14)).foregroundStyle(.secondary) }
            if let message = store.accountMessage { Text(message).font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true) }
            if (store.online?.hasSyncConflict == true) {
                Text(L10n.t("다른 기기에서 저장이 변경되었습니다")).font(.caption.weight(.semibold))
                HStack {
                    Button(L10n.t("이 기기 저장 사용")) { store.online?.resolveSyncConflict(useServer: false) }.disabled(store.game.pokemon.isEmpty)
                    Button(L10n.t("서버 저장 사용")) { store.online?.resolveSyncConflict(useServer: true) }
                }
            }
            if (store.online?.isSignedIn == true) {
                HStack {
                    Button(L10n.t("로그아웃")) { state.accountConfirmation = false }
                    Button(L10n.t("회원탈퇴"), role: .destructive) { state.accountConfirmation = true }
                }
                .disabled((store.online?.accountOperationInFlight == true) || store.gameCommandInFlight)
                if (store.online?.accountOperationInFlight == true) { ProgressView(L10n.t("처리 중…")) }
                Button(state.showsDeviceSessions ? L10n.t("기기 목록 닫기") : L10n.t("연결된 기기 관리")) {
                    state.showsDeviceSessions.toggle()
                    if state.showsDeviceSessions { Task { await store.online?.refreshDeviceSessions() } }
                }
                if state.showsDeviceSessions {
                    ForEach((store.online?.deviceSessions ?? [])) { device in
                        HStack { Text(device.deviceName).font(HGSS.font(14)); Spacer(); Button(L10n.t("해제")) { Task { await store.online?.revokeDeviceSession(device.id) } }.font(HGSS.font(14)) }
                    }
                }
            }
        }
        }
        .confirmationDialog(state.accountConfirmation == true ? L10n.t("회원탈퇴하시겠습니까?") : L10n.t("로그아웃하시겠습니까?"),
            isPresented: Binding(get: { state.accountConfirmation != nil }, set: { if !$0 { state.accountConfirmation = nil } }),
            titleVisibility: .visible) {
                Button(state.accountConfirmation == true ? L10n.t("계정과 저장 데이터 삭제") : L10n.t("로그아웃"), role: .destructive) {
                    let deleting = state.accountConfirmation == true
                    state.accountConfirmation = nil
                    Task { await store.online?.endAccountSession(deletingAccount: deleting) }
                }
                Button(L10n.t("취소"), role: .cancel) { state.accountConfirmation = nil }
            } message: {
                Text(state.accountConfirmation == true
                    ? L10n.t("서버 계정·저장·모든 기기 인증이 삭제됩니다. 이 Mac의 펫도 초기화됩니다. 다른 기기의 로컬 파일은 남을 수 있습니다. GitHub 계정은 삭제되지 않습니다.")
                    : L10n.t("이 기기의 동기화를 해제합니다. 펫과 진행 상태는 이 Mac에 남습니다."))
            }
    }

}
