import AppKit
import PetDomain
import SwiftUI

/// GetExpTask's six-row increase/total window on the upper battle screen.
struct HGSSLevelUpStats: View {
    struct Nameplate {
        let name: String
        let level: Int
        let icon: NSImage?
    }

    let summary: LocalBattleLevelUp
    var nameplate: Nameplate? = nil
    private let labels = ["HP", L10n.t("공격"), L10n.t("방어"), L10n.t("특수공격"), L10n.t("특수방어"), L10n.t("스피드")]

    var body: some View {
        VStack(spacing: 0) {
            if let nameplate {
                HStack(spacing: 6) {
                    if let icon = nameplate.icon {
                        Image(nsImage: icon).resizable().interpolation(.none).frame(width: 32, height: 32)
                    }
                    Text(nameplate.name).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("Lv.\(nameplate.level)").monospacedDigit()
                }
                .frame(height: 36)
                Rectangle().fill(HGSS.ink.opacity(0.4)).frame(height: 2)
            }
            ForEach(Array(summary.values.enumerated()), id: \.offset) { index, value in
                HStack {
                    Text(labels[index])
                    Spacer(minLength: 8)
                    Text(summary.showsTotals ? String(value) : "+\(value)")
                        .monospacedDigit()
                }.frame(height: 32)
            }
        }
        .font(HGSS.font(20)).foregroundStyle(HGSS.ink)
        .padding(8).frame(width: 232)
        .background(HGSSFrame().fill(.white))
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(summary.showsTotals ? L10n.t("레벨업 후 능력치") : L10n.t("레벨업 능력치 증가량"))
    }
}
