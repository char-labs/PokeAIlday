import AppKit
import PetDomain
import SwiftUI

/// Where the GitHub profile pet stands (spec 2026-12-21-github-readme-pet-gif §2, §5).
public enum GitHubPetStatus: Equatable, Sendable {
    case disconnected
    case waitingForCode(userCode: String)
    case needsProfileRepo(login: String)
    case needsInstall(login: String)
    case connected(login: String, lastPublished: Date?, lastFailure: String?, autoPublish: Bool)
    /// 연결 해제 was pressed while connected: keep or remove the profile pet first (spec §5).
    case confirmingDisconnect(login: String)
    case working
}

/// The app's side of the GitHub screen: the token, the device login and the publisher live in the app.
@MainActor
public protocol GitHubPetViewState: AnyObject, Observable {
    /// False when this build has no GitHub App Client ID: only 「GIF로 저장」 works then.
    var githubAvailable: Bool { get }
    var githubStatus: GitHubPetStatus { get }
    /// Why the last step stopped (an expired or refused code, no network), shown above the buttons.
    var githubMessage: String? { get }
    /// The GIF's size: 1× or 2× sprite pixels (spec 2026-12-21-github-readme-pet-gif §1.8).
    var githubPetScale: Int { get }
    /// The account just disconnected, whose GitHub App installation stays until the user removes it on GitHub.
    var githubUninstallLogin: String? { get }
    /// The Pokémon on the profile while the first party slot is fainted; nil otherwise.
    var githubStandIn: GamePokemon? { get }
    func connectGitHub()
    func recheckGitHub()
    func publishGitHubNow()
    func setGitHubAutoPublish(_ on: Bool)
    func setGitHubPetScale(_ scale: Int)
    func removeFromGitHub()
    func askToDisconnectGitHub()
    func cancelGitHubDisconnect()
    func disconnectGitHub(removingPet: Bool)
    func saveProfileGIF()
    /// Whether the README pet is the mini pet (its HGSS icon), for the published GIF and 「GIF로 저장」.
    var githubMini: Bool { get }
    func setGitHubMini(_ on: Bool)
    func copyGitHubCode()
}

/// The 펫 page's GitHub window, in place of its options window while the stage keeps the pet walking.
struct GitHubPetPage: View {
    enum Action: CaseIterable {
        case connect, copyCode, recheck, publishNow, autoPublish, mini, gifSize, viewProfile, saveGIF, remove, disconnect
        case removePetAndDisconnect, keepPetAndDisconnect, cancelDisconnect, uninstallApp

        var title: String {
            switch self {
            case .connect: L10n.t("GitHub 연결")
            case .copyCode: L10n.t("코드 복사")
            case .recheck: L10n.t("다시 확인")
            case .publishNow: L10n.t("지금 반영")
            case .autoPublish: L10n.t("자동 반영")
            case .mini: L10n.t("미니 펫")
            case .gifSize: L10n.t("크기")
            case .viewProfile: L10n.t("내 프로필 보기")
            case .saveGIF: L10n.t("GIF로 저장")
            case .remove: L10n.t("프로필에서 제거")
            case .disconnect: L10n.t("연결 해제")
            case .removePetAndDisconnect: L10n.t("펫도 지우기")
            case .keepPetAndDisconnect: L10n.t("펫은 남기기")
            case .cancelDisconnect: L10n.t("닫기")
            case .uninstallApp: L10n.t("앱 설치 지우기")
            }
        }
    }

    /// Lines drawn as switches, side by side on one line; the other actions go two to a line.
    static let switches: Set<Action> = [.autoPublish, .mini]

    /// GitHub's page listing the account's app installations, where 「Configure → Uninstall」 removes PokeAIlday.
    static let installationsPage = "https://github.com/settings/installations"

    /// `uninstall`: an account was just disconnected, so its app installation can be removed on GitHub.
    static func actions(for status: GitHubPetStatus, available: Bool, uninstall: Bool = false) -> [Action] {
        // The size is a button showing its value, next to 「GIF로 저장」: connected, it fills the last line's empty half,
        // and in the other states the half beside the 미니 펫 switch.
        guard available else { return [.mini, .gifSize, .saveGIF] }
        switch status {
        case .disconnected: return (uninstall ? [.uninstallApp] : []) + [.connect, .mini, .gifSize, .saveGIF]
        case .waitingForCode: return [.copyCode, .connect, .mini, .gifSize, .saveGIF]
        case .needsProfileRepo, .needsInstall: return [.recheck, .mini, .gifSize, .saveGIF, .disconnect]
        case .connected: return [.publishNow, .autoPublish, .mini, .viewProfile, .gifSize, .saveGIF, .remove, .disconnect]
        case .confirmingDisconnect: return [.removePetAndDisconnect, .keepPetAndDisconnect, .cancelDisconnect]
        case .working: return []
        }
    }

    let state: any GitHubPetViewState
    let cursor: Int
    let onAction: (Action) -> Void

    private var actions: [Action] {
        Self.actions(for: state.githubStatus, available: state.githubAvailable, uninstall: state.githubUninstallLogin != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: HGSS.ds(2)) {
            VStack(alignment: .leading, spacing: HGSS.ds(1)) {
            ForEach(lines, id: \.self) { line in
                Text(line).font(HGSS.font(13)).foregroundStyle(HGSS.ink).fixedSize(horizontal: false, vertical: true)
            }
            if case .waitingForCode(let code) = state.githubStatus {
                Text(code).font(HGSS.font(24, bold: true)).foregroundStyle(HGSS.ink).textSelection(.enabled)
                    .frame(maxWidth: .infinity)
            }
            ForEach(Array([failure, state.githubMessage].compactMap { $0 }.enumerated()), id: \.offset) { _, message in
                Text(message).font(HGSS.font(13, bold: true)).foregroundStyle(HGSS.coral)
                    .fixedSize(horizontal: false, vertical: true)
            }
            }
            Spacer(minLength: 0)
            // The switches share one line, so 미니 펫 does not push the buttons out of the window; next to a lone
            // switch goes the size. The other buttons go two to a line.
            let indexed = Array(actions.enumerated())
            let switches = indexed.filter { Self.switches.contains($0.element) }
            let besideSwitch = switches.count == 1 ? indexed.filter { $0.element == .gifSize } : []
            HStack(spacing: HGSS.ds(2)) {
                ForEach(switches, id: \.offset) { index, action in
                    halfSwitch(action, isOn: action == .mini ? state.githubMini : autoPublish, isFocused: cursor == index)
                }
                ForEach(besideSwitch, id: \.offset) { index, action in halfButton(action, isFocused: cursor == index) }
            }
            let buttons = indexed.filter { item in !(switches + besideSwitch).contains { $0.offset == item.offset } }
            ForEach(Array(stride(from: 0, to: buttons.count, by: 2)), id: \.self) { start in
                HStack(spacing: HGSS.ds(2)) {
                    ForEach(buttons[start..<min(start + 2, buttons.count)], id: \.offset) { index, action in
                        halfButton(action, isFocused: cursor == index)
                    }
                    if start + 1 == buttons.count { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                }
            }
        }
        .padding(HGSS.ds(4))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .pixelPanel(fill: HGSS.paper)
    }

    /// On GIF 크기, ← picks the small size and → the normal one; nil elsewhere.
    static func scale(for key: GameKey, on action: Action) -> Int? {
        guard action == .gifSize else { return nil }
        switch key {
        case .left: return 1
        case .right: return 2
        default: return nil
        }
    }

    /// The size button says the size in use; pressing it switches to the other one.
    private func label(_ action: Action) -> String {
        guard action == .gifSize else { return action.title }
        return state.githubPetScale == 1 ? L10n.t("크기: 작게") : L10n.t("크기: 보통")
    }

    /// The last automatic update's failure, shown in coral with the other problems.
    private var failure: String? {
        if case .connected(_, _, let failure, _) = state.githubStatus { return failure }
        return nil
    }

    /// Half-width lines: a smaller, centred title than the options list so longer English fits.
    private func halfButton(_ action: Action, isFocused: Bool) -> some View {
        Button { onAction(action) } label: {
            Text(label(action)).font(HGSS.font(14, bold: true)).foregroundStyle(HGSS.ink)
                .lineLimit(1).hgssFit()
                .padding(.horizontal, HGSS.ds(2))
                .frame(maxWidth: .infinity, minHeight: HGSS.ds(14))
                .contentShape(Rectangle())
                .hgssOptionFocus(isFocused)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    /// `HGSSSwitchRow` at half width: the buttons' 14 pt title and narrower insets, so neither title is cut short.
    private func halfSwitch(_ action: Action, isOn: Bool, isFocused: Bool) -> some View {
        Button { onAction(action) } label: {
            HStack(spacing: HGSS.ds(2)) {
                Text(action.title).font(HGSS.font(14, bold: true)).foregroundStyle(HGSS.ink).lineLimit(1).hgssFit()
                Spacer(minLength: 0)
                HGSSSwitch(isOn: isOn)
            }
            .padding(.horizontal, HGSS.ds(2))
            .frame(maxWidth: .infinity, minHeight: HGSS.ds(14))
            .contentShape(Rectangle())
            .hgssOptionFocus(isFocused)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(action.title)
        .accessibilityValue(isOn ? L10n.t("켜짐") : L10n.t("꺼짐"))
        .accessibilityAddTraits(.isToggle)
    }

    private var autoPublish: Bool {
        if case .connected(_, _, _, let on) = state.githubStatus { return on }
        return false
    }

    /// The bundle declares no Korean localization, so the default format is English on every Mac; name the locale.
    static func timeText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .numeric, time: .shortened)
            .locale(Locale(identifier: L10n.language == .korean ? "ko_KR" : "en_US")))
    }

    private var lines: [String] {
        let repo = { (login: String) in "\(login)/\(login)" }
        switch state.githubStatus {
        case .disconnected:
            if let login = state.githubUninstallLogin {
                return [L10n.t("{login} 연결을 해제했어요.", ["login": login]),
                        L10n.t("GitHub에 남은 앱 설치는 「앱 설치 지우기」에서 {login} 계정으로 로그인해 지울 수 있어요.", ["login": login])]
            }
            return [L10n.t("대표 펫이 프로필 README에서 걷고 뛰고 춤춰요."), L10n.t("펫 그림, 이름, 레벨만 공개돼요."),
                    L10n.t("대표 펫이 바뀌면 앱이 저장소에 커밋을 남겨요.")]
        case .waitingForCode: return [L10n.t("브라우저에 이 코드를 붙여 넣어 주세요. 이미 복사해 뒀어요."),
                                      L10n.t("연결하고 몇 분 뒤에 프로필에 보여요.")]
        case .needsProfileRepo(let login): return [L10n.t("{repo} 저장소가 없어요. GitHub에서 만들고 돌아와 주세요.", ["repo": repo(login)])]
        case .needsInstall(let login): return [L10n.t("{repo} 저장소에 PokeAIlday 앱을 설치하고 돌아와 주세요.", ["repo": repo(login)])]
        case .connected(let login, let last, _, _):
            let when = last.map { L10n.t("마지막 반영 {time}", ["time": Self.timeText($0)]) }
            // Not everything fits the window: a failure matters more than the stand-in, and right after 「지금 반영」
            // the message already says when.
            let standIn = failure != nil ? nil : state.githubStandIn.map { L10n.t("파티 1번이 기절해서 {name|이/가} 대신 올라가요.", ["name": PokemonDisplayName.name(of: $0)]) }
            return [L10n.t("{login} 프로필에 올라가 있어요.", ["login": login])] + [standIn != nil && state.githubMessage != nil ? nil : when, standIn].compactMap { $0 }
        case .confirmingDisconnect(let login): return [L10n.t("{login} 연결을 해제해요. 프로필의 펫도 지울까요?", ["login": login])]
        case .working: return [L10n.t("GitHub에 반영하는 중이에요.")]
        }
    }
}
