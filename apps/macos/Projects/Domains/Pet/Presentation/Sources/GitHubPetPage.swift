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
}

/// The 펫 page's GitHub window, in place of its options window while the stage keeps the pet walking.
struct GitHubPetPage: View {
    enum Action: CaseIterable {
        case connect, recheck, publishNow, autoPublish, viewProfile, saveGIF, remove, disconnect

        var titleKey: String {
            switch self {
            case .connect: "GitHub 연결"
            case .recheck: "다시 확인"
            case .publishNow: "지금 반영"
            case .autoPublish: "자동 반영"
            case .viewProfile: "내 프로필 보기"
            case .saveGIF: "GIF로 저장"
            case .remove: "프로필에서 제거"
            case .disconnect: "연결 해제"
            }
        }
    }

    /// Every sentence the window can show, for the English check.
    static let copyKeys = [
        "대표 펫이 프로필 README에서 걷고 뛰고 춤춰요.", "펫 그림, 이름, 레벨만 공개돼요.",
        "대표 펫이 바뀌면 앱이 저장소에 커밋을 남겨요.",
        "브라우저에 이 코드를 붙여 넣어 주세요. 이미 복사해 뒀어요.",
        "{repo} 저장소가 없어요. GitHub에서 만들고 돌아와 주세요.",
        "{repo} 저장소에 PokeAIlday 앱을 설치하고 돌아와 주세요.",
        "{repo}에 올라가 있어요.", "마지막 반영 {time}", "GitHub에 반영하는 중이에요.",
        "제거해도 지난 커밋에는 남아요.",
    ]

    static func actions(for status: GitHubPetStatus, available: Bool) -> [Action] {
        guard available else { return [.saveGIF] }
        switch status {
        case .disconnected, .waitingForCode: return [.connect, .saveGIF]
        case .needsProfileRepo, .needsInstall: return [.recheck, .saveGIF, .disconnect]
        case .connected: return [.publishNow, .autoPublish, .viewProfile, .saveGIF, .remove, .disconnect]
        case .working: return []
        }
    }

    let state: any GitHubPetViewState
    let cursor: Int
    let onAction: (Action) -> Void

    private var actions: [Action] { Self.actions(for: state.githubStatus, available: state.githubAvailable) }

    var body: some View {
        VStack(alignment: .leading, spacing: HGSS.ds(2)) {
            ForEach(lines, id: \.self) { line in
                Text(line).font(HGSS.font(13)).foregroundStyle(HGSS.ink).fixedSize(horizontal: false, vertical: true)
            }
            if case .waitingForCode(let code) = state.githubStatus {
                Text(code).font(HGSS.font(24, bold: true)).foregroundStyle(HGSS.ink).textSelection(.enabled)
                    .frame(maxWidth: .infinity)
            }
            if let message = state.githubMessage {
                Text(message).font(HGSS.font(13, bold: true)).foregroundStyle(HGSS.coral)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                if action == .autoPublish {
                    HGSSSwitchRow(title: L10n.t(action.titleKey), isOn: autoPublish, isFocused: cursor == index) { onAction(action) }
                } else {
                    Button { onAction(action) } label: {
                        HGSSOptionRow(title: L10n.t(action.titleKey), isFocused: cursor == index) { EmptyView() }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(HGSS.ds(4))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .pixelPanel(fill: HGSS.paper)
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
        case .connected(let login, let last, let failure, _):
            let when = last.map { L10n.t("마지막 반영 {time}", ["time": $0.formatted(date: .abbreviated, time: .shortened)]) }
            return [L10n.t("{repo}에 올라가 있어요.", ["repo": repo(login)])] + [when, failure].compactMap { $0 }
                + (cursor < actions.count && actions[cursor] == .remove ? [L10n.t("제거해도 지난 커밋에는 남아요.")] : [])
        case .working: return [L10n.t("GitHub에 반영하는 중이에요.")]
        }
    }
}
