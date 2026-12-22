import AppKit
import PetDomain
import SwiftUI

enum BadgeCaseFocus { case badges, challenge, back }

/// The badge case: the Kanto badges, then the Johto badges, the Elite Four and the bosses as pages of their own
/// (spec 2026-12-17-johto-generation §7), with the selected opponent's card below.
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
    /// A Johto battle: the command, and the name the confirmation asks about.
    var onJohto: (GameCommand, String) -> Void = { _, _ in }
    /// The moment the rematch schedule is checked against; the domain checks again when the battle starts.
    var now = Date()
    /// The Johto release; Kanto-only tests turn it off.
    var johto = JohtoRelease.isEnabled
    let onStart: (GymBadge) -> Void
    @Environment(\.hgssAssetBundle) private var assetBundle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Page: Equatable { case kanto, johto, league, bosses }
    enum Boss: Hashable { case silver, kanto(SpecialTrainer) }

    private var tier: Int { game.gymBadgeTier }
    private var next: GymBadge? { GymBadge.next(after: tier) }
    private var slot: Int { Self.slot(selection, game: game, johto: johto) }
    private var pages: [(page: Page, count: Int)] { Self.pages(for: game, johto: johto) }
    private var location: (page: Page, index: Int) { Self.locate(slot, game: game, johto: johto) }
    private var bosses: [Boss] { Self.bosses(for: game, johto: johto) }

    /// Kanto alone numbers its badges 0–7, then 8 for the complete card online, or 8 and 9 for Green and Red.
    static let bossSlot = GymBadge.allCases.count

    /// Silver from the first Kanto badge with Green and Red beside him; without him, Green and Red once revealed
    /// (spec 2026-12-09-boss-page). Each is a silhouette until its first battle.
    static func bosses(for game: TrainerGame, johto: Bool = JohtoRelease.isEnabled) -> [Boss] {
        let silver = game.silverRevealed(johto: johto)
        let kanto = silver || !game.revealedSpecialTrainers.isEmpty ? SpecialTrainer.allCases.map(Boss.kanto) : []
        return (silver ? [.silver] : []) + kanto
    }

    /// The visible pages in order with their slot counts; slots number on across them.
    static func pages(for game: TrainerGame, johto: Bool = JohtoRelease.isEnabled) -> [(page: Page, count: Int)] {
        let bosses = bosses(for: game, johto: johto)
        let johtoOpen = game.johtoGymsUnlocked(johto: johto)
        let complete = game.gymBadgeTier == GymBadge.allCases.count && bosses.isEmpty && !johtoOpen
        var pages: [(page: Page, count: Int)] = [(.kanto, GymBadge.allCases.count + (complete ? 1 : 0))]
        if johtoOpen {
            pages.append((.johto, JohtoGymBadge.allCases.count))
            if game.johtoBadgeTier == JohtoGymBadge.allCases.count { pages.append((.league, JohtoBoss.league.count)) }
        }
        if !bosses.isEmpty { pages.append((.bosses, bosses.count)) }
        return pages
    }

    static func base(of page: Page, game: TrainerGame, johto: Bool = JohtoRelease.isEnabled) -> Int? {
        var base = 0
        for entry in pages(for: game, johto: johto) {
            if entry.page == page { return base }
            base += entry.count
        }
        return nil
    }

    static func locate(_ slot: Int, game: TrainerGame, johto: Bool = JohtoRelease.isEnabled) -> (page: Page, index: Int) {
        var base = 0
        for entry in pages(for: game, johto: johto) {
            if slot < base + entry.count { return (entry.page, max(0, slot - base)) }
            base += entry.count
        }
        return (.kanto, 0)
    }

    /// Beaten leaders and the next one can be selected, later leaders stay locked; every figure on the Elite Four
    /// and boss pages can be selected, a locked one saying what opens it.
    static func selectableSlots(for game: TrainerGame, johto: Bool = JohtoRelease.isEnabled) -> [Int] {
        var slots: [Int] = [], base = 0
        for (page, count) in pages(for: game, johto: johto) {
            let open = switch page {
            case .kanto: min(game.gymBadgeTier + 1, count)
            case .johto: min(game.johtoBadgeTier + 1, count)
            case .league, .bosses: count
            }
            slots += Array(base..<base + open)
            base += count
        }
        return slots
    }

    /// Without a selection the cursor follows the current challenge: Kanto, Johto, the league, then the bosses.
    static func slot(_ selection: Int?, game: TrainerGame, johto: Bool = JohtoRelease.isEnabled) -> Int {
        let slots = selectableSlots(for: game, johto: johto)
        if let selection, slots.contains(selection) { return selection }
        if game.gymBadgeTier < GymBadge.allCases.count { return game.gymBadgeTier }
        if let next = game.nextJohtoGym(johto: johto), let base = base(of: .johto, game: game, johto: johto),
           let index = JohtoGymBadge.allCases.firstIndex(of: next) { return base + index }
        if !game.hasDefeated(JohtoBoss.lance) || game.leagueRunWins > 0, let boss = game.nextLeagueBoss(johto: johto), let base = base(of: .league, game: game, johto: johto),
           let index = JohtoBoss.league.firstIndex(of: boss) { return base + index }
        if let trainer = game.nextSpecialTrainer, let base = base(of: .bosses, game: game, johto: johto),
           let index = bosses(for: game, johto: johto).firstIndex(of: .kanto(trainer)) { return base + index }
        return slots.last ?? 0
    }

    private var challengeAction: (() -> Void)? {
        let (page, index) = location
        switch page {
        case .kanto:
            if index < tier {
                let badge = GymBadge.allCases[index]
                guard game.canRematch(badge, at: now) else { return nil }
                return { onRematch(badge) }
            }
            if let next, index == tier { return { onStart(next) } }
            return nil
        case .johto:
            guard JohtoGymBadge.allCases.indices.contains(index) else { return nil }
            let badge = JohtoGymBadge.allCases[index]
            if index < game.johtoBadgeTier {
                guard game.canRematch(badge, at: now, johto: johto) else { return nil }
                return { onJohto(.rematchJohtoGym(badge), badge.leaderName) }
            }
            guard badge == game.nextJohtoGym(johto: johto) else { return nil }
            return { onJohto(.startJohtoGym(badge), badge.leaderName) }
        case .league:
            guard JohtoBoss.league.indices.contains(index) else { return nil }
            let boss = JohtoBoss.league[index]
            guard boss == game.nextLeagueBoss(johto: johto) else { return nil }
            return { onJohto(.startJohtoBoss(boss), Self.isKnown(boss, game: game) ? boss.name : "???") }
        case .bosses:
            guard bosses.indices.contains(index) else { return nil }
            switch bosses[index] {
            case .silver:
                guard game.canBattleSilver(at: now, johto: johto) else { return nil }
                return { onJohto(.startJohtoBoss(.silver), Self.isKnown(JohtoBoss.silver, game: game) ? JohtoBoss.silver.name : "???") }
            case let .kanto(trainer):
                guard game.canBattle(trainer, at: now) else { return nil }
                return { onStartTrainer(trainer) }
            }
        }
    }

    private var challengeEnabled: Bool { canChallenge && challengeAction != nil }

    private func startChallenge() {
        guard canChallenge else { return }
        challengeAction?()
    }

    func handle(_ key: GameKey) -> Bool {
        let actionFocus: BadgeCaseFocus = challengeEnabled ? .challenge : .back
        switch (focus, key) {
        case (.badges, .down) where challengeEnabled && location.page != .league:
            onFocus(.challenge)
        case (.badges, .left), (.badges, .right):
            // Reading order across the row break (user request 2026-12-06) and the pages, skipping locked badges.
            let selectable = Self.selectableSlots(for: game, johto: johto)
            let target = key == .left ? selectable.last { $0 < slot } : selectable.first { $0 > slot }
            if let target { onSelect(target) }
        case (.badges, .up), (.badges, .down):
            // Each page is a grid of its own: ↓ from its last row goes to the buttons, not to the next page.
            let (page, index) = location
            let base = slot - index
            let count = pages.first { $0.page == page }?.count ?? 0
            let selectable = Self.selectableSlots(for: game, johto: johto).filter { (base..<base + count).contains($0) }.map { $0 - base }
            var target = index
            switch page {
            case .kanto, .johto:
                if selectable.contains(index) {
                    target = GameGridNavigation.move(key, index: index, count: count, columns: 4, selectable: selectable)
                }
            case .league:
                // Lance stands above the four.
                let lance = JohtoBoss.league.count - 1
                if key == .up, index < lance { target = lance } else if key == .down, index == lance { target = 1 }
            case .bosses: break
            }
            if target != index { onSelect(base + target) } else if key == .down { onFocus(actionFocus) }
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
            header
            casePanel
            Group {
                let (page, index) = location
                switch page {
                case .kanto:
                    if index < tier {
                        leaderCard(GymBadge.allCases[index], cleared: true)
                    } else if let next {
                        leaderCard(next, cleared: false)
                    } else {
                        completeCard
                    }
                case .johto:
                    let badge = JohtoGymBadge.allCases[min(index, JohtoGymBadge.allCases.count - 1)]
                    johtoLeaderCard(badge, cleared: index < game.johtoBadgeTier)
                case .league:
                    leagueCard(JohtoBoss.league[min(index, JohtoBoss.league.count - 1)])
                case .bosses:
                    if bosses.indices.contains(index) { bossCard(bosses[index]) }
                }
            }
            .overlay {
                if location == (.kanto, Self.bossSlot) && focus == .badges {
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

    // MARK: Header

    private var header: some View {
        let page = location.page
        let position = pages.firstIndex { $0.page == page } ?? 0
        let progress: (title: String, done: Int, total: Int) = switch page {
        case .kanto: (L10n.t("관동 배지"), tier, GymBadge.allCases.count)
        case .johto: (L10n.t("성도 배지"), game.johtoBadgeTier, JohtoGymBadge.allCases.count)
        case .league: (L10n.t("사천왕"), leagueShownWins, JohtoBoss.league.count)
        case .bosses: bossProgress
        }
        return HStack(spacing: 8) {
            if position > 0 {
                Button { turn(to: position - 1) } label: {
                    HGSSPageArrow(pointsRight: false, size: HGSS.Metrics.badgePageArrow)
                }
                .buttonStyle(.plain).accessibilityLabel(L10n.t("이전 페이지"))
            }
            Text(progress.title).font(HGSS.font(18, bold: true))
            Spacer()
            HStack(spacing: 3) {
                ForEach(0..<progress.total, id: \.self) { index in
                    Rectangle().fill(index < progress.done ? HGSS.ballGold : HGSS.slate.opacity(0.35))
                        .frame(width: 10, height: 6)
                }
            }
            .accessibilityHidden(true)
            Text("\(progress.done)/\(progress.total)").font(HGSS.font(16, bold: true)).monospacedDigit()
                .accessibilityLabel(page == .kanto || page == .johto
                    ? L10n.t("배지 8개 중 {tier}개 획득", ["tier": "\(progress.done)"]) : "\(progress.done)/\(progress.total)")
            if position < pages.count - 1 {
                // → from the last slot of a page, or this arrow, turns to the next page.
                Button { turn(to: position + 1) } label: {
                    HGSSPageArrow(pointsRight: true, size: HGSS.Metrics.badgePageArrow)
                }
                .buttonStyle(.plain).accessibilityLabel(L10n.t("다음 페이지"))
            }
        }
    }

    /// Green and Red alone keep the Kanto conquest title once both are beaten; Silver comes back every week.
    private var bossProgress: (title: String, done: Int, total: Int) {
        let beaten = bosses.filter { boss in
            if case let .kanto(trainer) = boss { return game.hasDefeated(trainer) }
            return game.hasDefeated(JohtoBoss.silver)
        }.count
        let conquered = beaten == bosses.count && !bosses.contains(.silver)
        return (conquered ? L10n.t("관동 정복!") : L10n.t("보스"), beaten, bosses.count)
    }

    /// Turning back lands on the page's last open slot, forward on its current challenge or first slot.
    private func turn(to position: Int) {
        guard pages.indices.contains(position) else { return }
        let page = pages[position]
        let base = Self.base(of: page.page, game: game, johto: johto) ?? 0
        let open = Self.selectableSlots(for: game, johto: johto).filter { (base..<base + page.count).contains($0) }
        let current = pages.firstIndex { $0.page == location.page } ?? 0
        let preferred = Self.slot(nil, game: game, johto: johto)
        if open.contains(preferred) { onSelect(preferred) }
        else if let target = position < current ? open.last : open.first { onSelect(target) }
    }

    // MARK: Cases

    private struct BadgeItem {
        let image: String, symbol: String?
        let shortName: String, displayName: String, leaderName: String
    }

    private static let kantoItems = GymBadge.allCases.map {
        BadgeItem(image: "gym-badge-\($0.rawValue)", symbol: $0.symbolName, shortName: $0.shortName,
                  displayName: $0.displayName, leaderName: $0.leaderName)
    }

    private static var johtoItems: [BadgeItem] {
        JohtoGymBadge.allCases.map {
            BadgeItem(image: "gym-badge-\($0.rawValue)", symbol: nil, shortName: $0.shortName,
                      displayName: $0.displayName, leaderName: $0.leaderName)
        }
    }

    @ViewBuilder private var casePanel: some View {
        switch location.page {
        case .kanto: badgeCase(Self.kantoItems, earned: tier, base: 0)
        case .johto:
            badgeCase(Self.johtoItems, earned: game.johtoBadgeTier, base: Self.base(of: .johto, game: game, johto: johto) ?? 0)
        case .league: figureCase { leagueFigures }
        case .bosses: figureCase { bossFigures }
        }
    }

    private func badgeCase(_ items: [BadgeItem], earned: Int, base: Int) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            badgeGrid(items, earned: earned, base: base,
                      blinkOn: reduceMotion || Int(context.date.timeIntervalSinceReferenceDate * 2) % 2 == 0)
        }
        .padding(6)
        .background(HGSS.badgeCase, in: HGSSFrame(radius: HGSS.Radius.panel))
        .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) }
    }

    /// The Elite Four and boss pages, as tall as the badge case so turning the page does not move the card.
    private func figureCase<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        badgeGrid(Self.kantoItems, earned: 0, base: -GymBadge.allCases.count, blinkOn: true).hidden()
            .overlay { content() }
            .padding(6)
            .background(HGSS.badgeCase, in: HGSSFrame(radius: HGSS.Radius.panel))
            .overlay { HGSSFrame(radius: HGSS.Radius.panel).stroke(HGSS.ink, lineWidth: 2) }
    }

    private func badgeGrid(_ items: [BadgeItem], earned: Int, base: Int, blinkOn: Bool) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                badgeSlot(item, index: index, earned: earned, base: base, blinkOn: blinkOn)
            }
        }
    }

    private func badgeSlot(_ item: BadgeItem, index: Int, earned tier: Int, base: Int, blinkOn: Bool) -> some View {
        let earned = index < tier
        let upcoming = index == tier
        let selected = focus == .badges && base + index == slot
        let state = earned ? L10n.t("획득") : upcoming ? L10n.t("도전 가능") : L10n.t("잠김, 앞선 관장 승리 필요")
        return VStack(spacing: 3) {
            ZStack {
                Ellipse().fill(Color.black.opacity(0.28)).frame(width: 40, height: 34)
                badgeImage(item)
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
            Text(item.shortName)
                .font(HGSS.font(12, bold: earned || upcoming))
                .foregroundStyle(earned || upcoming ? HGSS.paper : HGSS.slate)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
        .onTapGesture { if earned || upcoming { onSelect(base + index); onFocus(.badges) } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(item.displayName), \(item.leaderName), \(state)")
        .help("\(item.displayName) · \(item.leaderName) · \(state)")
    }

    @ViewBuilder private func badgeImage(_ item: BadgeItem) -> some View {
        if let url = assetBundle.url(forResource: item.image, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            Image(nsImage: image).resizable().interpolation(.none).scaledToFit()
        } else if let symbol = item.symbol {
            Image(systemName: symbol).resizable().scaledToFit().foregroundStyle(HGSS.ballGold)
        }
    }

    // MARK: Figures

    /// This run's wins; a cleared league stays complete until the next run's first win.
    private var leagueShownWins: Int {
        game.leagueRunWins == 0 && game.hasDefeated(JohtoBoss.lance) ? JohtoBoss.league.count : game.leagueRunWins
    }

    /// Lance above, the four in a row below (spec §7).
    private var leagueFigures: some View {
        let base = Self.base(of: .league, game: game, johto: johto) ?? 0
        func figure(_ index: Int) -> some View {
            let boss = JohtoBoss.league[index]
            let known = Self.isKnown(boss, game: game)
            return leagueFigure(portrait: portrait(boss.rawValue), known: known, name: known ? boss.name : "???",
                                note: index < leagueShownWins ? L10n.t("승리") : nil,
                                selected: focus == .badges && slot == base + index)
                .onTapGesture { onSelect(base + index) }
        }
        // Lance's cell is as wide as one of the four below, centred above them.
        return GeometryReader { proxy in
            VStack(spacing: 4) {
                figure(JohtoBoss.league.count - 1).frame(width: (proxy.size.width - 12) / 4)
                HStack(spacing: 4) { ForEach(0..<JohtoBoss.league.count - 1, id: \.self) { figure($0) } }
            }
            .frame(width: proxy.size.width)
        }
    }

    /// A small figure with its name beside it; the picture keeps its own column so a wide one cannot reach the name.
    private func leagueFigure(portrait: NSImage?, known: Bool, name: String, note: String?, selected: Bool) -> some View {
        HStack(spacing: 4) {
            // One square box for every figure, so Lance above is no larger than the four.
            figureImage(portrait, known: known)
                .frame(width: HGSS.Metrics.leagueFigureWidth, height: HGSS.Metrics.leagueFigureWidth)
            // The note line is always there, so every name in a row sits on the same line.
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(HGSS.font(12, bold: true)).foregroundStyle(.white).lineLimit(1)
                Text(note ?? " ").font(HGSS.font(11, bold: true)).foregroundStyle(HGSS.ballGold).lineLimit(1)
                    .opacity(note == nil ? 0 : 1)
            }
            .fixedSize()
        }
        .padding(3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if selected { HGSSFrame(radius: HGSS.Radius.control).stroke(HGSS.ballGold, lineWidth: 2).allowsHitTesting(false) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(known ? name : L10n.t("알 수 없는 보스"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var bossFigures: some View {
        let base = Self.base(of: .bosses, game: game, johto: johto) ?? 0
        return HStack(spacing: 4) {
            ForEach(Array(bosses.enumerated()), id: \.element) { index, boss in
                bossSlotView(boss, selected: focus == .badges && slot == base + index)
                    .onTapGesture { onSelect(base + index) }
            }
        }
    }

    private func bossSlotView(_ boss: Boss, selected: Bool) -> some View {
        let known = Self.isKnown(boss, game: game)
        let name = known ? Self.name(boss) : "???"
        let note: String? = switch boss {
        case .silver: known ? (game.canBattleSilver(at: now, johto: johto) ? L10n.t("이번 주") : nil) : nil
        case let .kanto(trainer): game.hasDefeated(trainer) && bosses.contains(.silver) ? L10n.t("승리") : nil
        }
        return VStack(spacing: 3) {
            figureImage(portrait(Self.id(boss)), known: known).frame(maxHeight: .infinity)
            HStack(spacing: 4) {
                Text(name).font(HGSS.font(12, bold: true)).foregroundStyle(.white)
                if let note { Text(note).font(HGSS.font(11, bold: true)).foregroundStyle(HGSS.ballGold) }
            }
            .lineLimit(1)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if selected { HGSSFrame(radius: HGSS.Radius.control).stroke(HGSS.ballGold, lineWidth: 2).allowsHitTesting(false) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(known ? name : L10n.t("알 수 없는 보스"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func figureImage(_ image: NSImage?, known: Bool) -> some View {
        if let image {
            // A black silhouette disappears into the navy case, so the unknown figure is slate here.
            Image(nsImage: image).resizable().renderingMode(known ? .original : .template)
                .interpolation(.none).scaledToFit().foregroundStyle(HGSS.slate)
        } else {
            Color.clear
        }
    }

    /// A boss stays a silhouette until its first battle starts; a beaten one is always shown.
    static func isKnown(_ trainer: SpecialTrainer, game: TrainerGame) -> Bool {
        game.metSpecialTrainers.contains(trainer.rawValue) || game.hasDefeated(trainer)
    }

    static func isKnown(_ boss: JohtoBoss, game: TrainerGame) -> Bool {
        game.metSpecialTrainers.contains(boss.rawValue) || game.hasDefeated(boss)
    }

    static func isKnown(_ boss: Boss, game: TrainerGame) -> Bool {
        switch boss {
        case .silver: isKnown(JohtoBoss.silver, game: game)
        case let .kanto(trainer): isKnown(trainer, game: game)
        }
    }

    private static func id(_ boss: Boss) -> String {
        switch boss {
        case .silver: JohtoBoss.silver.rawValue
        case let .kanto(trainer): trainer.rawValue
        }
    }

    private static func name(_ boss: Boss) -> String {
        switch boss {
        case .silver: JohtoBoss.silver.name
        case let .kanto(trainer): trainer.name
        }
    }

    /// The HGSS front picture of a leader or boss, trimmed so the figure is centred.
    private func portrait(_ id: String) -> NSImage? {
        Self.trimmed("boss-\(id)") { HGSSGymLeaderArtwork.image("gym-front-\(id)-0", bundle: assetBundle) }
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
            : rematchCaption(badge.rawValue, GymRematch.schedule(for: badge))
        let prize = rematch ? GymRematch.prize(for: badge) : LocalGymPrizePolicy.amount(for: badge)
        let opponent = Opponent(
            portrait: Self.trimmed("leader-\(badge.rawValue)") { HGSSGymLeaderSpriteStore.image(gymId: badge.rawValue, tick: 0, bundle: assetBundle) },
            name: badge.leaderName, portraitLabel: L10n.t("{leaderName} 관장", ["leaderName": badge.leaderName]),
            caption: caption, title: "\(badge.leaderName) · \(party.city)",
            count: members.count, ace: members.last { $0.level == top },
            prize: L10n.t("상금 {prize}원", ["prize": "\(prize)"]), stake: Self.kantoItems[GymBadge.allCases.firstIndex(of: badge) ?? 0],
            cleared: cleared, rematchParty: rematch)
        return opponentCard(opponent)
    }

    /// The Kanto card's layout with the Johto party, prize, schedule and badge.
    private func johtoLeaderCard(_ badge: JohtoGymBadge, cleared: Bool) -> some View {
        let rematch = cleared && game.johtoRematchUnlocked(johto: johto)
        let members = JohtoGym.members(for: badge, rematch: rematch)
        let top = members.map(\.level).max()
        let open = rematch && challengeAction != nil
        let caption = !cleared ? L10n.t("다음 관장")
            : !rematch ? L10n.t("이긴 관장")
            : open ? L10n.t("지금 재대결할 수 있어요")
            : rematchCaption(badge.rawValue, JohtoGym.schedule(for: badge))
        let prize = rematch ? JohtoGym.rematchPrize(for: badge) : JohtoGym.prize(for: badge)
        let index = JohtoGymBadge.allCases.firstIndex(of: badge) ?? 0
        let opponent = Opponent(
            portrait: portrait(badge.rawValue),
            name: badge.leaderName, portraitLabel: L10n.t("{leaderName} 관장", ["leaderName": badge.leaderName]),
            caption: caption, title: "\(badge.leaderName) · \(JohtoGym.city(for: badge))",
            count: members.count, ace: members.last { $0.level == top },
            prize: L10n.t("상금 {prize}원", ["prize": "\(prize)"]), stake: Self.johtoItems[index],
            cleared: cleared, rematchParty: rematch)
        return opponentCard(opponent)
    }

    /// After today's win the card names next week's day, so the same weekday does not read as still open.
    private func rematchCaption(_ badgeID: String, _ schedule: (weekday: Int, slot: GymRematch.Slot)) -> String {
        game.hasWonRematch(badgeID, on: now)
            ? L10n.t("다음 재대결 다음 주 {weekday}", ["weekday": Self.weekdayName(schedule.weekday)])
            : L10n.t("재대결 {weekday} {hours}", Self.scheduleArguments(weekday: schedule.weekday, slot: schedule.slot))
    }

    static func scheduleArguments(weekday: Int, slot: GymRematch.Slot) -> KeyValuePairs<String, String> {
        ["weekday": weekdayName(weekday), "hours": slot == .afternoon ? L10n.t("12~18시") : L10n.t("18~24시")]
    }

    /// Calendar weekday 1 (Sunday) to 7.
    static func weekdayName(_ weekday: Int) -> String {
        let names = [L10n.t("일요일"), L10n.t("월요일"), L10n.t("화요일"), L10n.t("수요일"),
                     L10n.t("목요일"), L10n.t("금요일"), L10n.t("토요일")]
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : ""
    }

    // MARK: Elite Four and bosses

    /// Unknown until the first battle starts: a black silhouette and "???", revealed by the battle entrance.
    private func leagueCard(_ boss: JohtoBoss) -> some View {
        let known = Self.isKnown(boss, game: game)
        let name = known ? boss.name : "???"
        let beaten = (JohtoBoss.league.firstIndex(of: boss) ?? 0) < leagueShownWins
        let members = game.johtoBossMembers(boss)
        let top = members.map(\.level).max()
        let lock = beaten || boss == game.nextLeagueBoss(johto: johto) ? nil : L10n.t("앞의 상대를 이기면 도전할 수 있어요.")
        let opponent = Opponent(
            portrait: portrait(boss.rawValue), silhouette: !known,
            name: name, portraitLabel: name, caption: known ? lock ?? boss.className : boss.className, title: name,
            count: members.count, ace: known ? members.last { $0.level == top } : nil,
            prize: L10n.t("상금 {prize}원", ["prize": "\(game.johtoBossPrize(boss))"]), stake: nil, cleared: beaten,
            lockText: lock)
        return opponentCard(opponent)
    }

    @ViewBuilder private func bossCard(_ boss: Boss) -> some View {
        switch boss {
        case .silver: silverCard
        case let .kanto(trainer): trainerCard(trainer)
        }
    }

    /// Silver comes back every week: the card says whether he can be battled now, else when he can again.
    private var silverCard: some View {
        let known = Self.isKnown(JohtoBoss.silver, game: game)
        let name = known ? JohtoBoss.silver.name : "???"
        let status = game.canBattleSilver(at: now, johto: johto) ? L10n.t("이번 주 도전할 수 있어요")
            : Self.nextSilverText(game.nextSilverBattleAt(after: now))
        let opponent = Opponent(
            portrait: portrait(JohtoBoss.silver.rawValue), silhouette: !known,
            name: name, portraitLabel: name, caption: L10n.t("라이벌 · 주 1회"), title: name,
            count: game.johtoBossMembers(.silver).count, ace: nil,
            prize: L10n.t("상금 {prize}원", ["prize": "\(game.johtoBossPrize(.silver))"]), stake: nil, status: status)
        return opponentCard(opponent)
    }

    static func nextSilverText(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .day, .weekday], from: date)
        return L10n.t("다음 도전 {month}월 {day}일 {weekday} 0시", ["month": "\(parts.month ?? 1)", "day": "\(parts.day ?? 1)",
                                                               "weekday": weekdayName(parts.weekday ?? 2)])
    }

    private func trainerCard(_ trainer: SpecialTrainer) -> some View {
        // Unknown until the first battle starts: a black silhouette and "???", revealed by the battle entrance.
        let known = Self.isKnown(trainer, game: game)
        let name = known ? trainer.name : "???"
        let beaten = game.hasDefeated(trainer)
        let caption = !beaten ? L10n.t("보스")
            : challengeAction != nil ? L10n.t("지금 재대결할 수 있어요")
            : trainer == .green ? rematchCaption(trainer.rawValue, GymRematch.greenSchedule)
            : L10n.t("사천왕과 챔피언을 이기면 다시 나타나요")
        let lock: String? = beaten || trainer == game.nextSpecialTrainer ? nil
            : game.revealedSpecialTrainers.contains(trainer) ? L10n.t("앞의 보스를 이기면 도전할 수 있어요.")
            : L10n.t("관동 배지 8개를 모으면 도전할 수 있어요.")
        let opponent = Opponent(
            portrait: portrait(trainer.rawValue), silhouette: !known,
            name: name, portraitLabel: name, caption: caption, title: name,
            count: trainer.partySize, ace: known ? beaten ? trainer.rematchAce : trainer.ace : nil, prize: nil, stake: nil, cleared: beaten,
            rematchParty: beaten && trainer == .green, lockText: lock)
        return opponentCard(opponent)
    }

    private struct Opponent {
        let portrait: NSImage?
        var silhouette = false
        let name: String, portraitLabel: String, caption: String, title: String
        /// The representative Pokémon; a boss shows it once known.
        let count: Int, ace: GymLeaderParty.Member?
        let prize: String?
        let stake: BadgeItem?
        var cleared = false
        /// The card shows the stronger rematch party, so its ace line says so.
        var rematchParty = false
        /// An opponent not open yet: no button, only what opens it.
        var lockText: String? = nil
        /// Shown in place of the representative Pokémon (Silver's week).
        var status: String? = nil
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
                // A known league opponent keeps its representative here while locked; the caption tells why.
                if let lock = opponent.lockText, opponent.ace == nil {
                    Text(lock).font(HGSS.font(12)).foregroundStyle(HGSS.ink).lineLimit(1)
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
                if opponent.lockText != nil || (!opponent.cleared && challengeAction == nil) {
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
        } else if let status = opponent.status {
            Text(status).font(HGSS.font(12, bold: challengeable)).foregroundStyle(challengeable ? HGSS.coral : HGSS.ink)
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
        if game.battle != nil { return L10n.t("진행 중인 배틀을 먼저 마쳐 주세요.") }
        if game.pendingEncounter != nil { return L10n.t("야생 포켓몬 조우를 먼저 마쳐 주세요.") }
        if game.pendingCapturedPokemon != nil { return L10n.t("놓아줄 포켓몬을 먼저 골라 주세요.") }
        if game.active == nil { return L10n.t("대표 포켓몬을 선택해 주세요.") }
        if (game.active?.hp ?? 0) <= 0 { return L10n.t("포켓몬을 먼저 회복해 주세요.") }
        return L10n.t("사용할 수 있는 기술이 필요해요.")
    }
}
