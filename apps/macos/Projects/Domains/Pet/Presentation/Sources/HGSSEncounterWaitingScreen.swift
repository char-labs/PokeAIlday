import PetDomain
import SwiftUI

/// Battle panel between encounters: the same two DS screens as a battle, with the opponent platform left empty.
struct HGSSEncounterWaitingScreen<Pet: View>: View {
    let partyCount: Int
    @ViewBuilder let pet: () -> Pet
    let onMenu: () -> Void
    @Environment(\.hgssAssetBundle) private var bundle

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                HGSSBattleBackdrop(bundle: bundle)
                pet()
                    .frame(width: 224, height: 128, alignment: .bottom)
                    .offset(y: HGSSBattleLayout.playerBaseline - 128)
                HGSSBattleMessageBox(text: L10n.t("다음 만남을 기다리고 있어요") + "\n" + L10n.t("작업하면 야생 포켓몬이 나타나요."))
                    .offset(y: 288)
            }
            .frame(width: 512, height: 384)
            .clipped()
            HGSSBattleCommandScreen(mode: .idle, partyCount: partyCount, onCancel: onMenu)
        }
        .frame(width: 512, height: 768)
    }
}
