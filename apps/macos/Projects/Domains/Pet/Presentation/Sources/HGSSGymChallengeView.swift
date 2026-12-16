import AppKit
import PetDomain
import SwiftUI

enum BadgeCaseFocus { case badges, challenge, back }

/// The badge case shows collection progress in a velvet case and the one sequential challenge below it.
struct HGSSGymChallengeView: View {
    let game: TrainerGame
    let signedIn: Bool
    let busy: Bool
    var feedback: String?
    /// The keyboard-selected slot (see `slot`); nil follows the current challenge.
    var selection: Int? = nil
    var focus: BadgeCaseFocus = .badges
    var onSelect: (Int) -> Void = { _ in }
    var onFocus: (BadgeCaseFocus) -> Void = { _ in }
    var onBack: () -> Void = {}
    var onStartTrainer: (SpecialTrainer) -> Void = { _ in }
    var onRematch: (GymBadge) -> Void = { _ in }
    /// The moment the rematch schedule is checked against; the domain checks again when the battle starts.
    var now = Date()
    let onStart: (GymBadge) -> Void
    @Environment(\.hgssAssetBundle) private var assetBundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tier: Int { game.gymBadgeTier }
    private var next: GymBadge? { GymBadge.next(after: tier) }
    private var slot: Int { Self.slot(selection, game: game) }

    /// The first slot after the eight badges: the complete card online, else Green and Red on the boss page.
    static let bossSlot = GymBadge.allCases.count

    /// Green and Red share the page after the badge case once they are revealed (spec 2026-12-09-boss-page),
    /// each a silhouette until its first battle.
    static func bosses(for game: TrainerGame) -> [SpecialTrainer] {
        game.revealedSpecialTrainers.isEmpty ? [] : SpecialTrainer.allCases
    }

    /// Badge slots 0–7 in the 4-column case, then 8 for the card after all eight badges, or 8 and 9 for the bosses.
    /// Beaten leaders and the next one can be selected; later leaders stay locked.
    static func selectableSlots(for game: TrainerGame) -> [Int] {
        let tier = game.gymBadgeTier
        guard tier == GymBadge.allCases.count else { return Array(0...tier) }
        return Array(0...bossSlot) + (bosses(for: game).count > 1 ? [bossSlot + 1] : [])
    }

    /// Without a selection the cursor follows the current challenge, the next boss included.
    static func slot(_ selection: Int?, game: TrainerGame) -> Int {
        let slots = selectableSlots(for: game)
        if let selection, slots.contains(selection) { return selection }
        if let trainer = game.nextSpecialTrainer, let index = bosses(for: game).firstIndex(of: trainer) { return bossSlot + index }
        return slots.last ?? 0
    }

    private var bosses: [SpecialTrainer] { Self.bosses(for: game) }
    private var showsBossPage: Bool { !bosses.isEmpty && slot >= Self.bossSlot }
    private var selectedBoss: SpecialTrainer? {
        showsBossPage && bosses.indices.contains(slot - Self.bossSlot) ? bosses[slot - Self.bossSlot] : nil
    }

    private var challengeAction: (() -> Void)? {
        if slot < tier {
            let badge = GymBadge.allCases[slot]
            guard game.canRematch(badge, at: now) else { return nil }
            return { onRematch(badge) }
        }
        if let next { return { onStart(next) } }
        if let trainer = selectedBoss, trainer == game.nextSpecialTrainer { return { onStartTrainer(trainer) } }
        return nil
    }

    private var challengeEnabled: Bool { canChallenge && challengeAction != nil }

    private func startChallenge() {
        guard canChallenge else { return }
        challengeAction?()
    }

    func handle(_ key: GameKey) -> Bool {
        let actionFocus: BadgeCaseFocus = challengeEnabled ? .challenge : .back
        switch (focus, key) {
        case (.badges, .down) where challengeEnabled:
            onFocus(.challenge)
        case (.badges, .left), (.badges, .right):
            // Reading order across the row break (user request 2026-12-06), skipping locked badges.
            let selectable = Self.selectableSlots(for: game)
            let target = key == .left ? selectable.last { $0 < slot } : selectable.first { $0 > slot }
            if let target { onSelect(target) }
        case (.badges, .up), (.badges, .down):
            // The boss page is a page of its own: ↓ from the second badge row goes to the buttons, not to it.
            let count = bosses.isEmpty ? Self.bossSlot + 1 : Self.bossSlot
            let selectable = Self.selectableSlots(for: game).filter { $0 < count }
            let target = selectable.contains(slot)
                ? GameGridNavigation.move(key, index: slot, count: count, columns: 4, selectable: selectable) : slot
            if target != slot { onSelect(target) }
            else if key == .down { onFocus(actionFocus) }
        case (.badges, .confirm): onFocus(actionFocus)
        case (.challenge, .up), (.challenge, .left): onFocus(.badges)
        case (.challenge, .down), (.challenge, .right): onFocus(.back)
        case (.challenge, .confirm): startChallenge()
        case (.back, .up), (.back, .left): onFocus(actionFocus == .challenge ? .challenge : .badges)
        case (.back, .down), (.back, .right): break
        case (.back, .confirm): onBack()
        default: return false
        }
        return true
    }

    var body: some View {
        // Tight enough that the leader card and its bottom border fit the panel without scrolling.
        VStack(alignment: .leading, spacing: 4) {
            if showsBossPage {
                bossHeader
                bossCase
            } else {
                header
                badgeCase
            }
            Group {
                if slot < tier {
                    leaderCard(GymBadge.allCases[slot], cleared: true)
                } else if let next {
                    leaderCard(next, cleared: false)
                } else if let trainer = selectedBoss {
                    trainerCard(trainer)
                } else {
                    completeCard
                }
            }
            .overlay {
                if slot == Self.bossSlot && bosses.isEmpty && focus == .badges {
                    HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ballGold, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            if let feedback, !feedback.isEmpty { Text(feedback).font(HGSS.font(14)).foregroundStyle(HGSS.ink) }
            if game.earnedGymBadges.count > tier {
                Text(L10n.t("이전 배지 기록 보관 중")).font(HGSS.font(12)).foregroundStyle(HGSS.ink)
                    .help(L10n.t("이전 로컬 배지 기록은 보존되며 서버 체육관 승리로 해금 진행을 확인합니다."))
            }
        }
        .onChange(of: challengeEnabled) { _, enabled in
            if !enabled && focus == .challenge { onFocus(.back) }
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
            if !bosses.isEmpty {
                // The next page holds the bosses; → from the last badge, or this arrow, turns to it.
                Button { onSelect(max(Self.slot(nil, game: game), Self.bossSlot)) } label: {
                    HGSSPageArrow(pointsRight: true, size: HGSS.Metrics.badgePageArrow)
                }
                .buttonStyle(.plain).accessibilityLabel(L10n.t("다음 페이지"))
            }
        }
    }

    /// The boss page's header: the arrow back to the badges, then the bosses beaten out of two.
    private var bossHeader: some View {
        let beaten = bosses.filter(game.hasDefeated).count
        return HStack(spacing: 8) {
            Button { onSelect(Self.bossSlot - 1) } label: {
                HGSSPageArrow(pointsRight: false, size: HGSS.Metrics.badgePageArrow)
            }
            .buttonStyle(.plain).accessibilityLabel(L10n.t("이전 페이지"))
            Text(beaten == bosses.count ? L10n.t("관동 정복!") : L10n.t("보스")).font(HGSS.font(18, bold: true))
            Spacer()
            HStack(spacing: 3) {
                ForEach(bosses.indices, id: \.self) { index in
                    Rectangle().fill(index < beaten ? HGSS.ballGold : HGSS.slate.opacity(0.35)).frame(width: 10, height: 6)
                }
            }
            .accessibilityHidden(true)
            Text("\(beaten)/\(bosses.count)").font(HGSS.font(16, bold: true)).monospacedDigit()
        }
    }

    /// Green and Red in the velvet case, as tall as the badge case so turning the page does not move the card.
    private var bossCase: some View {
        badgeGrid(blinkOn: true).hidden().overlay {
            HStack(spacing: 4) {
                ForEach(Array(bosses.enumerated()), id: \.element) { index, trainer in
                    bossSlotView(trainer, selected: focus == .badges && slot == Self.bossSlot + index)
                        .onTapGesture { onSelect(Self.bossSlot + index) }
                }
            }
        }
        .padding(6)
        .background(HGSS.badgeCase, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) }
    }

    private func bossSlotView(_ trainer: SpecialTrainer, selected: Bool) -> some View {
        let known = Self.isKnown(trainer, game: game)
        return VStack(spacing: 3) {
            Group {
                if let image = bossPortrait(trainer) {
                    // A black silhouette disappears into the navy case, so the unknown figure is slate here.
                    Image(nsImage: image).resizable().renderingMode(known ? .original : .template)
                        .interpolation(.none).scaledToFit().foregroundStyle(HGSS.slate)
                }
            }
            .frame(maxHeight: .infinity)
            Text(known ? trainer.name : "???").font(HGSS.font(12, bold: true)).foregroundStyle(.white)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if selected { HGSSFrame(radius: HGSS.Radius.control).stroke(HGSS.ballGold, lineWidth: 2).allowsHitTesting(false) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(known ? trainer.name : L10n.t("알 수 없는 보스"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// A boss stays a silhouette until its first battle starts; a beaten one is always shown.
    static func isKnown(_ trainer: SpecialTrainer, game: TrainerGame) -> Bool {
        game.metSpecialTrainers.contains(trainer.rawValue) || game.hasDefeated(trainer)
    }

    private func bossPortrait(_ trainer: SpecialTrainer) -> NSImage? {
        Self.trimmed("boss-\(trainer.rawValue)") { HGSSGymLeaderArtwork.image("gym-front-\(trainer.rawValue)-0", bundle: assetBundle) }
    }

    // MARK: Badge case

    private var badgeCase: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            badgeGrid(blinkOn: reduceMotion || Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0)
        }
        .padding(6)
        .background(HGSS.badgeCase, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) }
    }

    private func badgeGrid(blinkOn: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            ForEach(Array(GymBadge.allCases.enumerated()), id: \.element) { index, badge in
                badgeSlot(badge, index: index, blinkOn: blinkOn)
            }
        }
    }

    private func badgeSlot(_ badge: GymBadge, index: Int, blinkOn: Bool) -> some View {
        let earned = index < tier
        let upcoming = index == tier
        let selected = focus == .badges && index == slot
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
                if selected {
                    Rectangle().stroke(blinkOn ? HGSS.ballGold : HGSS.ballGold.opacity(0.35), lineWidth: 2)
                }
            }
            Text(badge.shortName)
                .font(HGSS.font(12, bold: earned || upcoming))
                .foregroundStyle(earned || upcoming ? HGSS.paper : HGSS.slate)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { if earned || upcoming { onSelect(index); onFocus(.badges) } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(selected ? .isSelected : [])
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

    private func leaderCard(_ badge: GymBadge, cleared: Bool) -> some View {
        let party = GymLeaderParty.party(for: badge)
        // After the eighth badge a beaten leader shows the rematch party, its schedule and, in its slot, the button.
        let rematch = cleared && game.rematchUnlocked
        let members = rematch ? GymRematch.members(for: badge) : party.members
        // The leader's representative: the highest level, the later one on a tie (the ace usually comes last).
        let top = members.map(\.level).max()
        let open = rematch && challengeAction != nil
        let caption = !cleared ? L10n.t("다음 관장")
            : !rematch ? L10n.t("이긴 관장")
            : open ? L10n.t("지금 재대결할 수 있어요")
            : L10n.t("재대결 {weekday} {hours}", Self.scheduleArguments(badge))
        let prize = rematch ? GymRematch.prize(for: badge) : LocalGymPrizePolicy.amount(for: badge)
        let opponent = Opponent(
            portrait: Self.trimmed("leader-\(badge.rawValue)") { HGSSGymLeaderSpriteStore.image(gymId: badge.rawValue, tick: 0, bundle: assetBundle) },
            name: badge.leaderName, portraitLabel: L10n.t("{leaderName} 관장", ["leaderName": badge.leaderName]),
            caption: caption, title: "\(badge.leaderName) · \(party.city)",
            count: members.count, ace: members.last { $0.level == top },
            prize: L10n.t("상금 {prize}원", ["prize": "\(prize)"]), stake: badge,
            cleared: cleared, rematchParty: rematch)
        return opponentCard(opponent)
    }

    static func scheduleArguments(_ badge: GymBadge) -> KeyValuePairs<String, String> {
        let schedule = GymRematch.schedule(for: badge)
        let weekday = [L10n.t("일요일"), L10n.t("월요일"), L10n.t("화요일"), L10n.t("수요일"),
                       L10n.t("목요일"), L10n.t("금요일"), L10n.t("토요일")][schedule.weekday - 1]
        return ["weekday": weekday, "hours": schedule.slot == .afternoon ? L10n.t("12~18시") : L10n.t("18~24시")]
    }

    private func trainerCard(_ trainer: SpecialTrainer) -> some View {
        // Unknown until the first battle starts: a black silhouette and "???", revealed by the battle entrance.
        let known = Self.isKnown(trainer, game: game)
        let name = known ? trainer.name : "???"
        let beaten = game.hasDefeated(trainer)
        let opponent = Opponent(
            portrait: bossPortrait(trainer), silhouette: !known,
            name: name, portraitLabel: name, caption: beaten ? L10n.t("이긴 보스") : L10n.t("보스"), title: name,
            count: trainer.partySize, ace: known ? trainer.ace : nil, prize: nil, stake: nil, cleared: beaten,
            locked: !beaten && trainer != game.nextSpecialTrainer)
        return opponentCard(opponent)
    }

    private struct Opponent {
        let portrait: NSImage?
        var silhouette = false
        let name: String, portraitLabel: String, caption: String, title: String
        /// The representative Pokémon; a boss shows it once known.
        let count: Int, ace: GymLeaderParty.Member?
        let prize: String?
        let stake: GymBadge?
        var cleared = false
        /// The card shows the stronger rematch party, so its ace line says so.
        var rematchParty = false
        /// A boss after one not yet beaten: no button, only what opens it.
        var locked = false
    }

    private func opponentCard(_ opponent: Opponent) -> some View {
        // The badge silhouette has its own column, so no text can run under it; it is dropped when the text
        // (a longer language, a bigger party) needs that width.
        ViewThatFits(in: .horizontal) {
            opponentRow(opponent, showsBadge: true)
            opponentRow(opponent, showsBadge: false)
        }
        .padding(6)
        .background(HGSS.paper, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.slate, lineWidth: 2) }
    }

    private func opponentRow(_ opponent: Opponent, showsBadge: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if let image = opponent.portrait {
                    Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
                        .colorMultiply(opponent.silhouette ? .black : .white)
                } else {
                    Color.clear
                }
            }
            // 3:4 like the sprite canvas, as tall as the text column beside it.
            .frame(width: 78, height: 104)
            .background(HGSS.aqua.opacity(0.45), in: HGSSFrame(radius: HGSS.Radius.control))
            .accessibilityLabel(opponent.portraitLabel)
            VStack(alignment: .leading, spacing: 3) {
                Text(opponent.caption).font(HGSS.font(12)).foregroundStyle(HGSS.slate)
                Text(opponent.title).font(HGSS.font(18, bold: true)).lineLimit(1)
                // The opponent's Pokémon stay a surprise until the battle: one closed Poké Ball each and the count;
                // a leader's representative below lets the player judge whether they are ready.
                // Stacked rather than side by side so the column stays narrow enough for the badge beside it.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 0) {
                        ForEach(0..<opponent.count, id: \.self) { _ in
                            HGSSPartyArtwork(name: "party-ball").frame(width: 16, height: 16)
                        }
                    }
                    Text(L10n.t("포켓몬 {count}마리", ["count": "\(opponent.count)"]))
                        .font(HGSS.font(12)).monospacedDigit().foregroundStyle(HGSS.ink).lineLimit(1)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.t("포켓몬 {count}마리", ["count": "\(opponent.count)"]))
                Spacer(minLength: 0)
                if opponent.locked {
                    Text(L10n.t("앞의 보스를 이기면 도전할 수 있어요.")).font(HGSS.font(12)).foregroundStyle(HGSS.ink).lineLimit(1)
                } else {
                    aceSummary(opponent).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsBadge, let stake = opponent.stake {
                // The badge at stake, unrevealed like its slot in the case above; a won badge shows in colour.
                badgeImage(stake).frame(width: 72, height: 72)
                    .colorMultiply(opponent.cleared ? .white : Color(white: 0.08)).opacity(opponent.cleared ? 0.9 : 0.12)
                    .rotationEffect(.degrees(-14)).frame(width: 84, height: 104).accessibilityHidden(true)
            }
            VStack(alignment: .trailing, spacing: 0) {
                if let prize = opponent.prize {
                    Text(prize).font(HGSS.font(12)).monospacedDigit().foregroundStyle(HGSS.ink).fixedSize()
                }
                Spacer(minLength: 0)
                if opponent.locked {
                    EmptyView()
                } else if opponent.cleared && challengeAction == nil {
                    Text(L10n.t("승리")).font(HGSS.font(16, bold: true)).foregroundStyle(HGSS.ballGold).fixedSize()
                } else {
                    Button(opponent.cleared ? L10n.t("재대결") : L10n.t("도전"), action: startChallenge)
                        .buttonStyle(HGSSButtonStyle(selected: focus == .challenge && canChallenge))
                        .fixedSize()
                        .disabled(!canChallenge)
                        .accessibilityLabel(opponent.cleared
                            ? L10n.t("{leaderName}에게 재대결", ["leaderName": opponent.name])
                            : L10n.t("{leaderName}에게 도전", ["leaderName": opponent.name]))
                }
            }
        }
        .frame(height: 104)
    }

    /// Shows why the button is disabled, otherwise the leader's representative Pokémon, in coral when the
    /// player's lead is below it. A boss shows it only once known (met or beaten).
    @ViewBuilder private func aceSummary(_ opponent: Opponent) -> some View {
        let challengeable = challengeAction != nil
        if challengeable, !canChallenge {
            Text(challengeHint).font(HGSS.font(12)).foregroundStyle(HGSS.coral)
        } else if let ace = opponent.ace {
            let behind = challengeable && (game.active?.progression.profile.level ?? 0) < ace.level
            let arguments: KeyValuePairs<String, String> = ["pokemon": PokemonDisplayName.name(for: ace.species), "level": "\(ace.level)"]
            Text(opponent.rematchParty ? L10n.t("재대결 대표 {pokemon} Lv.{level}", arguments) : L10n.t("대표 {pokemon} Lv.{level}", arguments))
                .font(HGSS.font(12, bold: behind)).foregroundStyle(behind ? HGSS.coral : HGSS.ink)
                .help(behind ? L10n.t("내 대표 포켓몬의 레벨이 관장의 대표 포켓몬보다 낮아요.") : "")
        }
    }

    /// Portraits are trimmed to their opaque pixels so every figure is centred in its frame; source canvases
    /// place the figure off-centre (HGSS front pictures stand right of centre in a 80×80 cell).
    @MainActor private static var trimmedCache: [String: NSImage] = [:]

    @MainActor static func trimmed(_ key: String, _ load: () -> NSImage?) -> NSImage? {
        if let cached = trimmedCache[key] { return cached }
        guard let image = load(), let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let width = source.width, height = source.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height { for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 0 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        // The bitmap's rows run top-down, as `cropping(to:)` expects.
        guard maxX >= minX, let cropped = source.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return image }
        let result = NSImage(cgImage: cropped, size: NSSize(width: cropped.width, height: cropped.height))
        trimmedCache[key] = result
        return result
    }

    private var completeCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("관동 배지 완성!")).font(HGSS.font(18, bold: true))
            Text(L10n.t("관동의 관장 8명을 모두 이겼어요."))
                .font(HGSS.font(14)).foregroundStyle(HGSS.ink)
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
                pet.hp > 0 && ((!game.serverAuthority && game.activitySyncVersion == 0) || !pet.moves.isEmpty)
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
