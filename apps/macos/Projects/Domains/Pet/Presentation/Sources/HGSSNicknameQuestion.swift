import PetDomain
import SwiftUI

/// "Give a nickname to the caught Pokémon?" after a catch (HGSS asks right after the Pokédex entry; YES is the default).
struct HGSSNicknameQuestion<Sprite: View>: View {
    let name: String
    @Binding var cursor: Int
    let onYes: () -> Void
    let onNo: () -> Void
    @ViewBuilder let sprite: () -> Sprite

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            sprite().frame(height: 160)
            Spacer()
            HStack(alignment: .bottom, spacing: 12) {
                Text(HGSS.dialogueLines(L10n.t("{pokemon}에게 이름을 붙이겠습니까?", ["pokemon": name])))
                    .hgssDialogue(window: true).hgssFit(lines: 2)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
                    .padding(.horizontal, 24).padding(.vertical, 16)
                    .background(.white, in: HGSSFrame(radius: HGSS.Radius.panel))
                    .overlay { HGSSFrame().stroke(HGSS.ink, lineWidth: 2) }
                VStack(spacing: HGSS.Metrics.inset) {
                    ForEach(Array([L10n.t("예"), L10n.t("아니요")].enumerated()), id: \.offset) { index, title in
                        Button { index == 0 ? onYes() : onNo() } label: {
                            Text(title).frame(maxWidth: .infinity)
                        }
                            .buttonStyle(HGSSButtonStyle(selected: index == cursor))
                            .onHover { if $0 { cursor = index } }
                            .accessibilityAddTraits(index == cursor ? .isSelected : [])
                    }
                }
                .frame(width: 112)
            }
            .padding(16)
        }
        .frame(width: 512, height: 768)
        .gameKeyboard(priority: 30) { key in
            switch key {
            case .up, .down: cursor = 1 - cursor
            case .confirm: cursor == 0 ? onYes() : onNo()
            case .cancel, .back: onNo()
            default: return false
            }
            return true
        }
    }
}
