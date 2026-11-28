import AppKit
import PetDomain
import SwiftUI

/// GetExpTask's six-row increase/total window on the upper battle screen (battle_command.c,
/// STATE_GET_EXP_LEVEL_UP_SUMMARY_*): a 14×12-tile window at tile (17, 7) inside DrawFrameAndWindow1's 8 px frame.
/// FONT_SYSTEM rows every 16 px: the stat name at x 0, "+N" (two digits, right-aligned) at x 80, and the totals
/// right-aligned in x 72–108. The text uses the battle dialogue face, as the original prints both with FONT_SYSTEM.
struct HGSSLevelUpStats: View {
    struct Nameplate {
        let name: String
        let level: Int
        let icon: NSImage?
    }

    /// Outer frame including the 8 DS px border; its top-left sits at DS (128, 48) on the 256×192 screen.
    static let size = CGSize(width: HGSS.ds(128), height: HGSS.ds(112))
    static let origin = CGPoint(x: HGSS.ds(128), y: HGSS.ds(48))

    let summary: LocalBattleLevelUp
    var nameplate: Nameplate? = nil
    private let labels = ["HP", L10n.t("공격"), L10n.t("방어"), L10n.t("특수공격"), L10n.t("특수방어"), L10n.t("스피드")]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(summary.values.enumerated()), id: \.offset) { index, value in
                let y = HGSS.ds(16 * CGFloat(index))
                Text(labels[index]).hgssDialogue().lineLimit(1).offset(y: y)
                if summary.showsTotals {
                    Text(String(value)).hgssDialogue().monospacedDigit()
                        .frame(width: HGSS.ds(36), alignment: .trailing).offset(x: HGSS.ds(72), y: y)
                } else {
                    HStack(spacing: 0) {
                        Text("+").hgssDialogue()
                        // msg_0197_00948 buffers the number in two right-aligned digits.
                        ZStack(alignment: .trailing) {
                            Text("00").hgssDialogue().monospacedDigit().hidden()
                            Text(String(value)).hgssDialogue().monospacedDigit()
                        }
                    }
                    .fixedSize().offset(x: HGSS.ds(80), y: y)
                }
            }
        }
        .frame(width: HGSS.ds(112), height: HGSS.ds(96), alignment: .topLeading)
        .padding(HGSS.ds(8))
        .background(HGSSFrame().fill(.white))
        .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
        // BattleSystem_LoadLevelUpNameplate: a separate plate above the window for a Pokémon off the field.
        .overlay(alignment: .top) {
            if let nameplate {
                HStack(spacing: 6) {
                    if let icon = nameplate.icon {
                        Image(nsImage: icon).resizable().interpolation(.none).frame(width: 32, height: 32)
                    }
                    Text(nameplate.name).hgssDialogue().lineLimit(1)
                    Spacer(minLength: 4)
                    Text("Lv.\(nameplate.level)").hgssDialogue().monospacedDigit()
                }
                .padding(.horizontal, HGSS.ds(4)).frame(width: Self.size.width, height: 36)
                .background(HGSSFrame().fill(.white))
                .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                .alignmentGuide(.top) { $0[.bottom] }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(summary.showsTotals ? L10n.t("레벨업 후 능력치") : L10n.t("레벨업 능력치 증가량"))
    }
}
