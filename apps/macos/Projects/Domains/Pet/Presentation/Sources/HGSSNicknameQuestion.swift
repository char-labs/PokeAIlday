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
            // The field question: the message box with the YES/NO window above its right end.
            VStack(alignment: .trailing, spacing: HGSS.Metrics.gap) {
                HGSSFieldChoices(titles: [L10n.t("예"), L10n.t("아니요")], selected: cursor, onHover: { cursor = $0 }) {
                    $0 == 0 ? onYes() : onNo()
                }
                HGSSDialogueText(text: L10n.t("{pokemon}에게 이름을 붙이겠습니까?", ["pokemon": name])).hgssDialoguePanel()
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
