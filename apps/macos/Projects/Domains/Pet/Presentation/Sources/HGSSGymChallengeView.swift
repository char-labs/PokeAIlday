import AppKit
import PetDomain
import SwiftUI

/// The badge case shows collection progress in a velvet case and the one sequential challenge below it.
struct HGSSGymChallengeView: View {
    let game: TrainerGame
    let signedIn: Bool
    let busy: Bool
    var feedback: String?
    let onStart: (GymBadge) -> Void
    @Environment(\.hgssAssetBundle) private var assetBundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tier: Int { game.gymBadgeTier }
    private var next: GymBadge? { GymBadge.next(after: tier) }

    var body: some View {
        // Tight enough that the leader card and its bottom border fit the panel without scrolling.
        VStack(alignment: .leading, spacing: 4) {
            header
            badgeCase
            if let next { leaderCard(next) } else { completeCard }
            if let feedback, !feedback.isEmpty { Text(feedback).font(HGSS.font(14)).foregroundStyle(HGSS.ink) }
            if game.earnedGymBadges.count > tier {
                Text(L10n.t("이전 배지 기록 보관 중")).font(HGSS.font(12)).foregroundStyle(HGSS.ink)
                    .help(L10n.t("이전 로컬 배지 기록은 보존되며 서버 체육관 승리로 해금 진행을 확인합니다."))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(L10n.t("관동 배지")).font(HGSS.font(18, bold: true))
            Spacer()
            HStack(spacing: 3) {
                ForEach(0..<8, id: \.self) { index in
                    Rectangle().fill(index < tier ? HGSS.ballGold : HGSS.slate.opacity(0.35))
                        .frame(width: 10, height: 6)
                }
            }
            .accessibilityHidden(true)
            Text("\(tier)/8").font(HGSS.font(16, bold: true)).monospacedDigit()
                .accessibilityLabel(L10n.t("배지 8개 중 {tier}개 획득", ["tier": "\(tier)"]))
        }
    }

    // MARK: Badge case

    private var badgeCase: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let blinkOn = reduceMotion || Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                ForEach(Array(GymBadge.allCases.enumerated()), id: \.element) { index, badge in
                    badgeSlot(badge, index: index, blinkOn: blinkOn)
                }
            }
        }
        .padding(6)
        .background(HGSS.badgeCase, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) }
    }

    private func badgeSlot(_ badge: GymBadge, index: Int, blinkOn: Bool) -> some View {
        let earned = index < tier
        let upcoming = index == tier
        let state = earned ? L10n.t("획득") : upcoming ? L10n.t("도전 가능") : L10n.t("잠김, 앞선 관장 승리 필요")
        return VStack(spacing: 3) {
            ZStack {
                Ellipse().fill(Color.black.opacity(0.28)).frame(width: 40, height: 34)
                badgeImage(badge)
                    .frame(width: 32, height: 32)
                    .colorMultiply(earned ? .white : Color(white: 0.08))
                    .opacity(earned ? 1 : upcoming ? 0.75 : 0.55)
            }
            .frame(width: 50, height: 38)
            .overlay {
                if upcoming {
                    Rectangle().stroke(blinkOn ? HGSS.ballGold : HGSS.ballGold.opacity(0.35), lineWidth: 2)
                }
            }
            Text(badge.shortName)
                .font(HGSS.font(12, bold: earned || upcoming))
                .foregroundStyle(earned || upcoming ? HGSS.paper : HGSS.slate)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(badge.displayName), \(badge.leaderName), \(state)")
        .help("\(badge.displayName) · \(badge.leaderName) · \(state)")
    }

    @ViewBuilder private func badgeImage(_ badge: GymBadge) -> some View {
        if let url = assetBundle.url(forResource: "gym-badge-\(badge.rawValue)", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
        } else {
            Image(systemName: badge.symbolName).resizable().scaledToFit().foregroundStyle(HGSS.ballGold)
        }
    }

    // MARK: Next leader

    private func leaderCard(_ next: GymBadge) -> some View {
        // The badge silhouette has its own column, so no text can run under it; it is dropped when the text
        // (a longer language, a bigger party) needs that width.
        ViewThatFits(in: .horizontal) {
            leaderRow(next, showsBadge: true)
            leaderRow(next, showsBadge: false)
        }
        .padding(6)
        .background(HGSS.paper, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.slate, lineWidth: 2) }
    }

    private func leaderRow(_ next: GymBadge, showsBadge: Bool) -> some View {
        let party = GymLeaderParty.party(for: next)
        let ace = party.members.map(\.level).max() ?? 0
        return HStack(alignment: .top, spacing: 10) {
            Group {
                if let image = HGSSGymLeaderSpriteStore.image(gymId: next.rawValue, tick: 0, bundle: assetBundle) {
                    Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                } else {
                    Color.clear
                }
            }
            // 3:4 like the sprite canvas, as tall as the text column beside it.
            .frame(width: 78, height: 104)
            .background(HGSS.aqua.opacity(0.45), in: HGSSFrame(radius: HGSS.Radius.control))
            .accessibilityLabel(L10n.t("{leaderName} 관장", ["leaderName": next.leaderName]))
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.t("다음 관장")).font(HGSS.font(12)).foregroundStyle(HGSS.slate)
                Text("\(next.leaderName) · \(party.city)").font(HGSS.font(18, bold: true)).lineLimit(1)
                // The leader's Pokémon stay a surprise until the battle: one closed Poké Ball each, plus the count
                // and the strongest level so the player can still judge whether they are ready.
                // Stacked rather than side by side so the column stays narrow enough for the badge beside it.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 0) {
                        ForEach(party.members.indices, id: \.self) { _ in
                            HGSSPartyArtwork(name: "party-ball").frame(width: 16, height: 16)
                        }
                    }
                    Text(L10n.t("포켓몬 {count}마리 · 최고 Lv.{level}", ["count": "\(party.members.count)", "level": "\(ace)"]))
                        .font(HGSS.font(12)).monospacedDigit().foregroundStyle(HGSS.ink).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.t("포켓몬 {count}마리, 최고 레벨 {level}", ["count": "\(party.members.count)", "level": "\(ace)"]))
                Spacer(minLength: 0)
                activeSummary(ace: ace).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsBadge {
                // The badge at stake, unrevealed like its slot in the case above.
                badgeImage(next).frame(width: 72, height: 72).colorMultiply(Color(white: 0.08)).opacity(0.12)
                    .rotationEffect(.degrees(-14)).frame(width: 84, height: 104).accessibilityHidden(true)
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text(L10n.t("상금 ¥{prize}", ["prize": "\(LocalGymPrizePolicy.amount(for: next))"]))
                    .font(HGSS.font(12)).monospacedDigit().foregroundStyle(HGSS.ink).fixedSize()
                Spacer(minLength: 0)
                Button(L10n.t("도전")) { onStart(next) }
                    .buttonStyle(HGSSButtonStyle(selected: true))
                    .fixedSize()
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canChallenge)
                    .accessibilityLabel(L10n.t("{leaderName}에게 도전", ["leaderName": next.leaderName]))
            }
        }
        .frame(height: 104)
    }

    /// Shows why the button is disabled, otherwise how the lead compares to the leader's strongest Pokémon.
    @ViewBuilder private func activeSummary(ace: Int) -> some View {
        if !canChallenge {
            Text(challengeHint).font(HGSS.font(12)).foregroundStyle(HGSS.coral)
        } else if let active = game.active {
            let level = active.progression.profile.level
            let behind = level < ace
            Text(L10n.t("대표 {pokemon} Lv.{level}", ["pokemon": PokemonDisplayName.name(of: active), "level": "\(level)"]))
                .font(HGSS.font(12, bold: behind)).foregroundStyle(behind ? HGSS.coral : HGSS.ink)
                .help(behind ? L10n.t("관장의 가장 강한 포켓몬보다 레벨이 낮아요.") : "")
        }
    }

    private var completeCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("관동 배지 완성!")).font(HGSS.font(18, bold: true))
            Text(L10n.t("관동의 관장 8명을 모두 이겼어요.")).font(HGSS.font(14)).foregroundStyle(HGSS.ink)
            HStack(spacing: 0) {
                ForEach(GymBadge.allCases) { badge in
                    Group {
                        if let image = HGSSGymLeaderSpriteStore.image(gymId: badge.rawValue, tick: 0, bundle: assetBundle) {
                            Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                        } else {
                            Color.clear
                        }
                    }
                    .frame(maxWidth: .infinity).frame(height: 52)
                    .help(badge.leaderName)
                }
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(HGSS.ballGold.opacity(0.25), in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ballGold, lineWidth: 2) }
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
