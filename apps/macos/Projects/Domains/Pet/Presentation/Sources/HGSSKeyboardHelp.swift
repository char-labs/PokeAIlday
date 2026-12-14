import PetDomain
import SwiftUI

struct HGSSKeyboardHelp: View {
    let onClose: () -> Void
    private let rows = [
        (L10n.t("방향키 · 1–6"), L10n.t("항목 선택")),
        ("Enter · Space", L10n.t("선택한 항목 실행")),
        ("Esc · B", L10n.t("취소 / 뒤로 · 메뉴에서는 닫기")),
        ("M · ⌘1–9", L10n.t("메뉴 / 화면 바로 이동")),
        ("[ ] · Tab", L10n.t("도구 페이지 / 가방 포켓 전환")),
        ("← → · A · H", L10n.t("상세 탭 / 대표 펫 / 회복 도구")),
        ("⌘+ · ⌘− · ⌘0", L10n.t("화면 확대 / 축소 / 원래 크기")),
        ("? · F1", L10n.t("키보드 안내 열기 / 닫기")),
    ]
    var body: some View {
        ZStack {
            HGSS.ink.opacity(0.84)
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.t("키보드 조작")).font(HGSS.font(20, bold: true))
                ForEach(rows, id: \.0) { keys, action in
                    HStack(spacing: 10) {
                        Text(keys).font(HGSS.font(14, bold: true)).frame(width: 154, alignment: .leading)
                        Text(action).font(HGSS.font(14))
                    }
                }
                Text(L10n.t("도구는 Enter로 설명을 연 뒤 다시 Enter로 사용합니다.\n기술 배우기에서 Esc는 포기 대신 나중에 배우기입니다."))
                    .font(HGSS.font(12)).fixedSize(horizontal: false, vertical: true)
                Button(L10n.t("돌아가기"), action: onClose).buttonStyle(HGSSButtonStyle())
            }
            .foregroundStyle(HGSS.ink)
            .padding(12).frame(width: 476, alignment: .leading)
            .background(HGSSFrame().fill(HGSS.paper))
            .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
            .accessibilityElement(children: .contain)
        }
        .frame(width: 512, height: 384)
    }
}
