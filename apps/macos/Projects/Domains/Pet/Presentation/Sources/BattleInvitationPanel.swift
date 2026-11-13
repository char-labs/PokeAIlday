import PetDomain
import SwiftUI

struct BattleInvitationPanel: View {
    let owner: UUID?
    let invitations: [BattleInvitation]
    let busy: Bool
    let message: String?
    let onSend: (UUID) -> Void
    let onRespond: (UUID, BattleInvitation.Status) -> Void
    let onRefresh: () -> Void
    let onBack: () -> Void
    @State private var recipient = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(L10n.t("도전장 우편함")).font(HGSS.font(18, bold: true)); Spacer(); Button(L10n.t("새로 확인"), action: onRefresh); Button(L10n.t("뒤로"), action: onBack) }
            if let owner { Text(L10n.t("내 ID: {uuidString}", ["uuidString": "\(owner.uuidString)"])).font(HGSS.font(12)).textSelection(.enabled) }
            HStack {
                TextField(L10n.t("상대 사용자 ID (UUID)"), text: $recipient).font(HGSS.font(14))
                Button(L10n.t("신청")) { if let id = UUID(uuidString: recipient.trimmingCharacters(in: .whitespacesAndNewlines)) { onSend(id) } }
                    .disabled(busy || UUID(uuidString: recipient.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
            }
            Text(L10n.t("5분 안에 답장해 주세요. 수락하면 대표 포켓몬으로 실전 대전을 시작합니다. 아이템과 HP·PP가 저장됩니다.")).font(HGSS.font(13)).fixedSize(horizontal: false, vertical: true)
            if let message { Text(message).font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true) }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if invitations.isEmpty { Text(L10n.t("아직 도전장이 없어요. 친구에게 내 ID를 알려 주세요!")).font(HGSS.font(14)) }
                    ForEach(invitations) { invitation in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(invitation.senderId == owner ? L10n.t("{recipientName}님에게 보낸 도전장", ["recipientName": invitation.recipientName]) : L10n.t("{senderName}님의 도전장", ["senderName": invitation.senderName])).font(HGSS.font(16))
                            if invitation.isPending() {
                                HStack {
                                    if invitation.recipientId == owner {
                                        Button(L10n.t("수락")) { onRespond(invitation.id, .accepted) }
                                        Button(L10n.t("거절")) { onRespond(invitation.id, .declined) }
                                    } else { Button(L10n.t("신청 취소")) { onRespond(invitation.id, .cancelled) } }
                                }.disabled(busy)
                            } else { Text(status(invitation)).font(HGSS.font(14)) }
                        }.padding(6).frame(maxWidth: .infinity, alignment: .leading).background(HGSS.paper)
                    }
                }
            }
        }.padding(8).buttonStyle(HGSSButtonStyle()).foregroundStyle(HGSS.ink)
    }
    private func status(_ value: BattleInvitation) -> String {
        if value.status == .pending { return L10n.t("기한이 지난 도전장이에요.") }
        switch value.status {
        case .accepted: return L10n.t("수락한 도전장이에요.")
        case .declined: return L10n.t("거절한 도전장이에요.")
        case .cancelled: return L10n.t("취소한 도전장이에요.")
        default: return L10n.t("기한이 지난 도전장이에요.")
        }
    }
}
