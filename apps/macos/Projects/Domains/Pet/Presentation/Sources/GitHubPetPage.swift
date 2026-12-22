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
    func connectGitHub()
    func recheckGitHub()
    func publishGitHubNow()
    func setGitHubAutoPublish(_ on: Bool)
    func removeFromGitHub()
    func disconnectGitHub()
    func saveProfileGIF()
    /// Whether the README pet is the mini pet (its HGSS icon), for the published GIF and 「GIF로 저장」.
    var githubMini: Bool { get }
    func setGitHubMini(_ on: Bool)
    func copyGitHubCode()
}

/// The 펫 page's GitHub window, in place of its options window while the stage keeps the pet walking.
struct GitHubPetPage: View {
    enum Action: CaseIterable {
        case connect, copyCode, recheck, publishNow, autoPublish, mini, viewProfile, saveGIF, remove, disconnect

        var title: String {
            switch self {
            case .connect: L10n.t("GitHub 연결")
            case .copyCode: L10n.t("코드 복사")
            case .recheck: L10n.t("다시 확인")
            case .publishNow: L10n.t("지금 반영")
            case .autoPublish: L10n.t("자동 반영")
            case .mini: L10n.t("미니 펫")
            case .viewProfile: L10n.t("내 프로필 보기")
            case .saveGIF: L10n.t("GIF로 저장")
            case .remove: L10n.t("프로필에서 제거")
            case .disconnect: L10n.t("연결 해제")
            }
        }
    }

    /// Lines drawn as switches, side by side on one line; the other actions go two to a line.
    static let switches: Set<Action> = [.autoPublish, .mini]

    static func actions(for status: GitHubPetStatus, available: Bool) -> [Action] {
        guard available else { return [.mini, .saveGIF] }
        switch status {
        case .disconnected: return [.connect, .mini, .saveGIF]
        case .waitingForCode: return [.copyCode, .connect, .mini, .saveGIF]
        case .needsProfileRepo, .needsInstall: return [.recheck, .mini, .saveGIF, .disconnect]
        case .connected: return [.publishNow, .autoPublish, .mini, .viewProfile, .saveGIF, .remove, .disconnect]
        case .working: return []
        }
    }

    let state: any GitHubPetViewState
    let cursor: Int
    let onAction: (Action) -> Void

    private var actions: [Action] { Self.actions(for: state.githubStatus, available: state.githubAvailable) }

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
            // The switch takes a whole line; the other buttons go two to a line so six of them fit the window.
            // The switches share one line, so 미니 펫 does not push the buttons out of the window.
            HStack(spacing: HGSS.ds(2)) {
                ForEach(Array(actions.enumerated()).filter { Self.switches.contains($0.element) }, id: \.offset) { index, action in
                    halfSwitch(action, isOn: action == .mini ? state.githubMini : autoPublish, isFocused: cursor == index)
                }
            }
            let buttons = Array(actions.enumerated()).filter { !Self.switches.contains($0.element) }
            ForEach(Array(stride(from: 0, to: buttons.count, by: 2)), id: \.self) { start in
                HStack(spacing: HGSS.ds(2)) {
                    ForEach(buttons[start..<min(start + 2, buttons.count)], id: \.offset) { index, action in
                        // Half-width lines: a smaller, centred title than the options list so longer English fits.
                        Button { onAction(action) } label: {
                            Text(action.title).font(HGSS.font(14, bold: true)).foregroundStyle(HGSS.ink)
                                .lineLimit(1).hgssFit()
                                .padding(.horizontal, HGSS.ds(2))
                                .frame(maxWidth: .infinity, minHeight: HGSS.ds(14))
                                .contentShape(Rectangle())
                                .hgssOptionFocus(cursor == index)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                    if start + 1 == buttons.count { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                }
            }
        }
        .padding(HGSS.ds(4))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .pixelPanel(fill: HGSS.paper)
    }

    /// The last automatic update's failure, shown in coral with the other problems.
    private var failure: String? {
        if case .connected(_, _, let failure, _) = state.githubStatus { return failure }
        return nil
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

    private var lines: [String] {
        let repo = { (login: String) in "\(login)/\(login)" }
        switch state.githubStatus {
        case .disconnected:
            return [L10n.t("대표 펫이 프로필 README에서 걷고 뛰고 춤춰요."), L10n.t("펫 그림, 이름, 레벨만 공개돼요."),
                    L10n.t("대표 펫이 바뀌면 앱이 저장소에 커밋을 남겨요.")]
        case .waitingForCode: return [L10n.t("브라우저에 이 코드를 붙여 넣어 주세요. 이미 복사해 뒀어요.")]
        case .needsProfileRepo(let login): return [L10n.t("{repo} 저장소가 없어요. GitHub에서 만들고 돌아와 주세요.", ["repo": repo(login)])]
        case .needsInstall(let login): return [L10n.t("{repo} 저장소에 PokeAIlday 앱을 설치하고 돌아와 주세요.", ["repo": repo(login)])]
        case .connected(let login, let last, _, _):
            let when = last.map { L10n.t("마지막 반영 {time}", ["time": $0.formatted(date: .numeric, time: .shortened)]) }
            return [L10n.t("{login} 프로필에 올라가 있어요.", ["login": login])] + [when].compactMap { $0 }
        case .working: return [L10n.t("GitHub에 반영하는 중이에요.")]
        }
    }
}
