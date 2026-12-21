import AppKit
import PetDomain
import SwiftUI

/// The main menu's 펫 page (spec 2026-12-17-pet-menu-discoverability item 4), laid out like a dressing room: the pet
/// stands on a stage exactly as the desktop draws it (same artwork, per-species sizing and 크게/작게 size), beside one
/// options window whose lines change it. Every change shows on the stage at once.
struct PetPage: View {
    /// The page's lines, top to bottom, one cursor stop each; `backIndex` is 돌아가기.
    enum Row: CaseIterable {
        case pin, mini, name, experience, size, github

        var item: PetMenuItem {
            switch self {
            case .pin: .pin
            case .mini: .mini
            case .name: .name
            case .experience: .experience
            case .size: .larger
            case .github: .github
            }
        }

        var title: String { self == .size ? L10n.t("크기") : item.title }
    }

    static let seenKey = "pet-page-seen"
    static let backIndex = Row.allCases.count
    /// How much of the stage's height a 100% pet window fills.
    static let stageFill: CGFloat = 0.85

    /// The pet window as the desktop draws it (`PetView.petFigure`) and its size in points.
    /// Draws the pet window for a walking direction and jump (`PetView.petFigure`), its pixels snapped to the given
    /// screen pixels per point of the drawn window (0 for the desktop's).
    let figure: (Bool?, PetJump?, CGFloat) -> AnyView
    let figureSize: CGSize
    let cursor: Int
    /// A press on a switch line flips it.
    let onPress: (Row, PetMenuItem) -> Void
    /// A finished slider drag, with the size it started from.
    let onResize: (Double) -> Void
    /// The GitHub window in place of the options while it is open; the stage pet walks under it.
    var github: AnyView?

    @AppStorage(PetDisplayPreferences.walkingKey) private var allowsWalking = false
    @AppStorage(PetDisplayPreferences.miniPetKey) private var usesMini = false
    @AppStorage(PetDisplayPreferences.showsNameKey) private var showsName = true
    @AppStorage(PetDisplayPreferences.showsExperienceKey) private var showsExperience = true
    @AppStorage(PetDisplayPreferences.petScaleKey) private var petScale = 1.0
    @Environment(\.hgssPixelsPerPoint) private var panelPixels

    var body: some View {
        HStack(spacing: HGSS.ds(6)) {
            stage
            if let github { github } else { options }
        }
        .padding(.horizontal, HGSS.ds(6))
        .padding(.vertical, HGSS.ds(4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The page fills the panel between heading and message box.
        .containerRelativeFrame(.vertical)
    }

    /// The pet as the desktop draws it, enlarged to the stage.
    private var stage: some View {
        GeometryReader { proxy in
            // A 100% pet fills most of the stage, and other sizes keep their ratio to it, so 크게/작게 and the mini
            // pet read on the stage; only a size too big for it is shrunk to fit.
            let base = PetSurfaceMetrics.size(hasPokemon: true, mini: false)
            let room = CGSize(width: proxy.size.width, height: proxy.size.height - HGSS.ds(6))
            let fit = min(room.height * Self.stageFill / base.height,
                          room.width / max(figureSize.width, 1), room.height / max(figureSize.height, 1))
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [HGSS.paper, HGSS.aqua.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                // Unpinned, the pet walks and hops across the stage as it does on the desktop. The window's
                // transparent margins may pass the stage edge, so the walk spans the stage less the wider of 60% of
                // the window and the EXP bar (with a small margin), which must stay whole.
                let body = max(figureSize.width * 0.6, PetNameplate.barWidth + HGSS.ds(4))
                PetStageWalk(walks: allowsWalking || github != nil, fit: fit, range: max(0, room.width - body * fit)) { right, jump in
                    // scaleEffect leaves the layout size alone, so scale about the centre of the full-size frame.
                    // Pixels snapped for the stage and panel scale too, so the art stays even (2026-12-19).
                    AnyView(figure(right, jump, fit * panelPixels)
                        .frame(width: figureSize.width, height: figureSize.height)
                        .scaleEffect(fit)
                        .frame(width: figureSize.width * fit, height: figureSize.height * fit))
                }
                .padding(.bottom, HGSS.ds(6))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(HGSSFrame())
        }
        .pixelPanel(fill: .clear)
        .frame(width: HGSS.ds(104))
        .accessibilityHidden(true)
    }

    private var options: some View {
        VStack(spacing: HGSS.ds(2)) {
            ForEach(Array(Row.allCases.enumerated()), id: \.offset) { index, row in
                if row == .size {
                    sizeLine(focused: cursor == index)
                } else if row == .github {
                    Button { onPress(row, row.item) } label: {
                        HGSSOptionRow(title: row.title, isFocused: cursor == index) { EmptyView() }
                    }
                    .buttonStyle(.plain)
                } else {
                    HGSSSwitchRow(title: row.title, isOn: isOn(row), isFocused: cursor == index) { onPress(row, row.item) }
                }
            }
        }
        .padding(HGSS.ds(4))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .pixelPanel(fill: HGSS.paper)
    }

    /// 크기 and its percentage on one line, the slider across the whole window under them, so the drag is long.
    private func sizeLine(focused: Bool) -> some View {
        VStack(spacing: HGSS.ds(2)) {
            HStack {
                Text(Row.size.title).font(HGSS.font(16, bold: true)).foregroundStyle(HGSS.ink)
                Spacer(minLength: 0)
                Text("\(Int((petScale * 100).rounded()))%").font(HGSS.font(14, bold: true)).monospacedDigit()
                    .foregroundStyle(HGSS.ink).fixedSize()
            }
            PetSizeSlider(scale: $petScale) { previous in onResize(previous) }
        }
        .padding(.horizontal, HGSS.ds(5))
        .padding(.vertical, HGSS.ds(2))
        .hgssOptionFocus(focused)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Row.size.title)
    }

    private func isOn(_ row: Row) -> Bool {
        switch row {
        case .pin: !allowsWalking
        case .mini: usesMini
        case .name: showsName
        case .experience: showsExperience
        case .size, .github: false
        }
    }
}

extension PetPage {
    /// What ← (`right == false`) or → does on a line: a switch turns off or on, the size steps down or up.
    static func item(for row: Row, right: Bool) -> (item: PetMenuItem, turnsOn: Bool?) {
        row == .size ? (right ? .larger : .smaller, nil) : (row.item, row == .github ? nil : right)
    }
}

extension PetView {
    /// The pet's party icon for its main menu entry and heading.
    var petMenuImage: NSImage? {
        guard let pet = desktopPokemon else { return nil }
        return (pet.isShiny ? ShinyPetSprite.menuIcon(name: pet.appearanceName, bundle: environmentAssetBundle) : nil) ?? menuIcon(pet.appearanceName)
    }

    var petPage: some View {
        PetPage(figure: { AnyView(petFigure(walkingRight: $0, jump: $1, screenPixels: $2)) },
                figureSize: PetSurfaceMetrics.size(hasPokemon: true, scale: petScale, mini: usesMiniPet),
                cursor: petPageCursor, onPress: { row, item in
            petPageCursor = PetPage.Row.allCases.firstIndex(of: row) ?? 0
            performPetMenu(item, from: .page)
        }, onResize: { previous in
            petPageCursor = PetPage.Row.allCases.firstIndex(of: .size) ?? 0
            recordPetResize(from: previous)
        }, github: showsGitHubPet ? store.githubPet.map { state in
            AnyView(GitHubPetPage(state: state, cursor: petPageCursor) { action in
                petPageCursor = gitHubActions.firstIndex(of: action) ?? 0
                performGitHub(action)
            })
        } : nil)
    }

    var gitHubActions: [GitHubPetPage.Action] {
        store.githubPet.map {
            GitHubPetPage.actions(for: $0.githubStatus, available: $0.githubAvailable, uninstall: $0.githubUninstallLogin != nil)
        } ?? []
    }

    /// 돌아가기's cursor stop: under the options, or under the GitHub window's buttons.
    var petPageBackIndex: Int { showsGitHubPet ? gitHubActions.count : PetPage.backIndex }

    func closeGitHubPet() {
        // A disconnect question does not outlive the window.
        if let state = store.githubPet, case .confirmingDisconnect = state.githubStatus { state.cancelGitHubDisconnect() }
        showsGitHubPet = false
        petPageCursor = PetPage.Row.allCases.firstIndex(of: .github) ?? 0
    }

    func performGitHub(_ action: GitHubPetPage.Action) {
        guard let state = store.githubPet else { return }
        switch action {
        case .connect: state.connectGitHub()
        case .copyCode: state.copyGitHubCode()
        case .recheck: state.recheckGitHub()
        case .publishNow: state.publishGitHubNow()
        case .autoPublish:
            if case .connected(_, _, _, let on) = state.githubStatus { state.setGitHubAutoPublish(!on) }
        case .mini: state.setGitHubMini(!state.githubMini)
        case .viewProfile:
            if case .connected(let login, _, _, _) = state.githubStatus,
               let url = URL(string: "https://github.com/\(login)") { NSWorkspace.shared.open(url) }
        case .gifSize: state.setGitHubPetScale(state.githubPetScale == 1 ? 2 : 1)
        case .saveGIF: state.saveProfileGIF()
        case .remove: state.removeFromGitHub()
        case .disconnect:
            // Connected, the pet is on the profile: ask whether it goes too. The question's buttons start at the top.
            if case .connected = state.githubStatus { state.askToDisconnectGitHub() } else { state.disconnectGitHub(removingPet: false) }
            petPageCursor = 0
        case .removePetAndDisconnect, .keepPetAndDisconnect:
            state.disconnectGitHub(removingPet: action == .removePetAndDisconnect)
            petPageCursor = 0
        case .cancelDisconnect:
            state.cancelGitHubDisconnect()
            petPageCursor = 0
        case .uninstallApp:
            if let url = URL(string: GitHubPetPage.installationsPage) { NSWorkspace.shared.open(url) }
        }
    }

    /// ↑/↓ walk the lines, then 돌아가기. Enter flips a switch, grows the size or goes back; ←/→ set a switch off/on
    /// (changing only what is not already so) and step the size.
    func handlePetPageKey(_ key: GameKey) -> Bool {
        if showsGitHubPet { return handleGitHubPetKey(key) }
        let rows = PetPage.Row.allCases
        let row = rows.indices.contains(petPageCursor) ? rows[petPageCursor] : nil
        switch key {
        case .up, .down:
            petPageCursor = GameListNavigation.move(key, index: petPageCursor, selectable: Array(0...PetPage.backIndex))
        case .left, .right:
            guard let row else { return true }
            let (item, turnsOn) = PetPage.item(for: row, right: key == .right)
            if let turnsOn, item.isOn() == turnsOn { return true }
            performPetMenu(item, from: .page)
        case .confirm:
            guard let row else { openMainMenu(); return true }
            performPetMenu(row.item, from: .page)
        default: return false
        }
        return true
    }
}

extension PetView {
    /// ↑/↓ walk the GitHub window's lines and buttons, then 돌아가기; Enter presses one (돌아가기 returns to the options),
    /// and ←/→ pick a GIF size.
    func handleGitHubPetKey(_ key: GameKey) -> Bool {
        let actions = gitHubActions
        switch key {
        case .up, .down:
            petPageCursor = GameListNavigation.move(key, index: petPageCursor, selectable: Array(0...actions.count))
        case .confirm:
            guard actions.indices.contains(petPageCursor) else { closeGitHubPet(); return true }
            performGitHub(actions[petPageCursor])
        case .left, .right:
            guard actions.indices.contains(petPageCursor), let state = store.githubPet,
                  let scale = GitHubPetPage.scale(for: key, on: actions[petPageCursor]) else { return false }
            state.setGitHubPetScale(scale)
        default: return false
        }
        return true
    }
}
