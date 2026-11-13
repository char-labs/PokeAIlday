import AppKit
import PetDomain
import SwiftUI

/// The badge case shows collection progress and one sequential challenge.
struct HGSSGymChallengeView: View {
    let game: TrainerGame
    let signedIn: Bool
    let busy: Bool
    var feedback: String?
    let onStart: (GymBadge) -> Void
    @Environment(\.hgssAssetBundle) private var assetBundle

    private var tier: Int { game.gymBadgeTier }
    private var next: GymBadge? { GymBadge.next(after: tier) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.t("관동 배지")).font(HGSS.font(18, bold: true))
                Spacer()
                Text("\(tier)/8").font(HGSS.font(16)).monospacedDigit()
                    .accessibilityLabel(L10n.t("배지 8개 중 {tier}개 획득", ["tier": "\(tier)"]))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Array(GymBadge.allCases.enumerated()), id: \.element) { index, badge in
                    badgeSlot(badge, index: index)
                }
            }
            .padding(8)
            .background(HGSS.paper.opacity(0.8), in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.slate, lineWidth: 2) }
            if let next {
                let party = GymLeaderParty.party(for: next)
                HStack(spacing: 10) {
                    if let image = HGSSGymLeaderSpriteStore.image(gymId: next.rawValue, tick: 0, bundle: assetBundle) {
                        Image(nsImage: image).resizable().interpolation(.none)
                            .scaledToFit().frame(width: 36, height: 48)
                            .accessibilityLabel(L10n.t("{leaderName} 관장", ["leaderName": next.leaderName]))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(next.leaderName) · \(party.city)").font(HGSS.font(18, bold: true))
                        Text(party.members.map { "\(PokemonDisplayName.name(for: $0.species)) \($0.level)" }.joined(separator: " · "))
                            .font(HGSS.font(12)).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(party.members.map { L10n.t("{pokemon} 레벨 {level}", ["pokemon": PokemonDisplayName.name(for: $0.species), "level": "\($0.level)"]) }.joined(separator: ", "))
                    }
                    Spacer(minLength: 0)
                    Button(L10n.t("도전")) { onStart(next) }
                        .buttonStyle(HGSSButtonStyle(selected: true))
                        .fixedSize(horizontal: true, vertical: false)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canChallenge)
                        .accessibilityLabel(L10n.t("{leaderName}에게 도전", ["leaderName": next.leaderName]))
                }
                if !canChallenge { Text(challengeHint).font(HGSS.font(14)).foregroundStyle(HGSS.ink) }
            } else {
                Text(L10n.t("관동 배지 완성!")).font(HGSS.font(18, bold: true))
            }
            if let feedback, !feedback.isEmpty { Text(feedback).font(HGSS.font(14)).foregroundStyle(HGSS.ink) }
            if game.earnedGymBadges.count > tier {
                Text(L10n.t("이전 배지 기록 보관 중")).font(HGSS.font(12)).foregroundStyle(HGSS.ink)
                    .help(L10n.t("이전 로컬 배지 기록은 보존되며 서버 체육관 승리로 해금 진행을 확인합니다."))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func badgeSlot(_ badge: GymBadge, index: Int) -> some View {
        let earned = index < tier
        let upcoming = index == tier
        let state = earned ? L10n.t("획득") : upcoming ? L10n.t("도전 가능") : L10n.t("잠김, 앞선 관장 승리 필요")
        return VStack(spacing: 4) {
            Group {
                if let url = assetBundle.url(forResource: "gym-badge-\(badge.rawValue)", withExtension: "png"),
                   let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                } else {
                    Image(systemName: badge.symbolName).resizable().scaledToFit()
                }
            }
            .frame(width: 32, height: 32)
            .saturation(earned || upcoming ? 1 : 0)
            .opacity(earned || upcoming ? 1 : 0.35)
            .overlay(alignment: .bottomTrailing) {
                if earned || !upcoming {
                    Image(systemName: earned ? "checkmark.circle.fill" : "lock.fill")
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(HGSS.ink)
                        .padding(2).background(HGSS.paper, in: HGSSFrame(radius: 2))
                        .offset(x: 9, y: 2)
                }
            }
            Text(badge.shortName)
                .font(HGSS.font(12)).foregroundStyle(HGSS.ink).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(upcoming ? HGSS.ballGold.opacity(0.22) : .clear, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay {
            if upcoming { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(badge.displayName), \(badge.leaderName), \(state)")
        .help("\(badge.displayName) · \(badge.leaderName) · \(state)")
    }

    private var canChallenge: Bool {
        signedIn && !busy && game.battle == nil && game.pendingEncounter == nil && game.pendingCapturedPokemon == nil &&
            game.active.map { pet in
                pet.hp > 0 && !pet.moves.isEmpty && (GymMoveEligibility.canUseStruggle(pet.moves) || pet.moves.contains { $0.pp > 0 && GymMoveEligibility.isExecutable($0) })
            } == true
    }

    private var challengeHint: String {
        if !signedIn { return L10n.t("로그인이 필요해요.") }
        if busy { return L10n.t("처리 중…") }
        if game.battle != nil || game.pendingEncounter != nil || game.pendingCapturedPokemon != nil { return L10n.t("진행 중인 조우를 먼저 마쳐 주세요.") }
        if game.active == nil { return L10n.t("대표 포켓몬을 선택해 주세요.") }
        if (game.active?.hp ?? 0) <= 0 { return L10n.t("포켓몬을 먼저 회복해 주세요.") }
        return L10n.t("사용할 수 있는 기술이 필요해요.")
    }
}
