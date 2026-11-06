import AppKit
import PetDomain
import SwiftUI

/// Extends the existing badge case with its next, sequential challenge.
struct HGSSGymChallengeView: View {
    let game: TrainerGame
    let signedIn: Bool
    let busy: Bool
    var feedback: String?
    let onStart: (GymBadge) -> Void
    @Environment(\.hgssAssetBundle) private var assetBundle

    private var tier: Int { game.verifiedGymBadgeTier }
    private var next: GymBadge? { GymBadge.next(after: tier) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("관동 체육관 · 배지 케이스").font(HGSS.font(18, bold: true))
                Spacer()
                Text("\(tier)/8").font(HGSS.font(16))
            }
            if let next {
                let party = GymLeaderParty.party(for: next)
                HStack(alignment: .center, spacing: 12) {
                    if let image = HGSSGymLeaderSpriteStore.image(gymId: next.rawValue, tick: 0, bundle: assetBundle) {
                        Image(nsImage: image).resizable().interpolation(.none)
                            .frame(width: image.size.width * 2, height: image.size.height * 2)
                            .accessibilityLabel("\(next.leaderName) 관장")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("다음 도전: \(party.city) \(next.leaderName)").font(HGSS.font(18))
                        Text(party.members.map { "\(PokemonDisplayName.name(for: $0.species)) Lv.\($0.level)" }.joined(separator: " · "))
                            .font(HGSS.font(14)).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text(challengeHint).font(HGSS.font(14)).foregroundStyle(HGSS.slate)
                Button("\(next.leaderName)에게 도전") { onStart(next) }
                    .buttonStyle(HGSSButtonStyle(selected: true))
                    .fixedSize(horizontal: true, vertical: false)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canChallenge)
            } else {
                Text("관동 8개 체육관을 모두 클리어했습니다.").font(HGSS.font(18))
            }
            if let feedback { Text(feedback).font(HGSS.font(14)).foregroundStyle(HGSS.slate) }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(Array(GymBadge.allCases.enumerated()), id: \.element) { index, badge in
                    let cleared = index < tier
                    VStack(spacing: 4) {
                        Image(systemName: cleared ? badge.symbolName : "lock.fill")
                            .foregroundStyle(cleared ? HGSS.ballGold : HGSS.slate)
                        Text("\(index + 1). \(badge.leaderName) · \(badge.displayName)").font(HGSS.font(14))
                        Text(cleared ? "클리어" : index == tier ? "다음 도전" : "앞선 체육관 클리어 필요")
                            .font(HGSS.font(12)).foregroundStyle(HGSS.slate)
                    }
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .background(cleared ? HGSS.ballGold.opacity(0.15) : HGSS.paper, in: HGSSFrame(radius: HGSS.Radius.panel))
                    .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.slate, lineWidth: 2) }
                    .accessibilityElement(children: .combine)
                }
            }
            if game.earnedGymBadges.count > tier {
                Text("이전 로컬 배지 기록은 보존되며 서버 체육관 승리로 해금 진행을 확인합니다.")
                    .font(HGSS.font(12)).foregroundStyle(HGSS.slate)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var canChallenge: Bool {
        signedIn && !busy && game.battle == nil && game.pendingEncounter == nil && game.pendingCapturedPokemon == nil &&
            game.active.map { pet in
                pet.hp > 0 && !pet.moves.isEmpty && (GymMoveEligibility.canUseStruggle(pet.moves) || pet.moves.contains { $0.pp > 0 && GymMoveEligibility.isExecutable($0) })
            } == true
    }

    private var challengeHint: String {
        if !signedIn { return "GitHub 로그인 후 서버 체육관에 도전할 수 있습니다." }
        if game.battle != nil || game.pendingEncounter != nil || game.pendingCapturedPokemon != nil { return "현재 조우와 포획 후 정리를 먼저 마쳐 주세요." }
        if (game.active?.hp ?? 0) <= 0 { return "대표 포켓몬을 먼저 회복해 주세요." }
        if let pet = game.active, GymMoveEligibility.canUseStruggle(pet.moves) {
            return "이 관장전에서 쓸 수 있는 기술의 PP가 없어 발버둥으로 싸웁니다."
        }
        return "앞선 관장부터 순서대로 도전합니다. 패배 후 같은 관장에 재도전할 수 있습니다."
    }
}
