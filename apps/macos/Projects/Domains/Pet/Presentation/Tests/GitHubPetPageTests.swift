import AppKit
import Foundation
import SwiftUI
import PetDomain
import Testing
@testable import PetPresentation

/// Spec 2026-12-21-github-readme-pet-gif §2 and §5: which buttons the GitHub screen shows in each state.
@MainActor
struct GitHubPetPageTests {
    @Test func withoutAClientIDOnlyTheGIFCanBeSaved() {
        #expect(GitHubPetPage.actions(for: .disconnected, available: false) == [.mini, .gifSize, .saveGIF])
        #expect(GitHubPetPage.actions(for: .connected(login: "ash", lastPublished: nil, lastFailure: nil, autoPublish: true),
                                      available: false) == [.mini, .gifSize, .saveGIF])
    }

    @Test func eachStateOffersItsNextStep() {
        // 2026-12-22 user requests: 미니 펫 in every state, for the published GIF and 「GIF로 저장」 alike, and a
        // 코드 복사 button while the code waits, beside the automatic copy.
        #expect(GitHubPetPage.actions(for: .disconnected, available: true) == [.connect, .mini, .gifSize, .saveGIF])
        #expect(GitHubPetPage.actions(for: .waitingForCode(userCode: "ABCD-1234"), available: true)
            == [.copyCode, .connect, .mini, .gifSize, .saveGIF])
        #expect(GitHubPetPage.actions(for: .needsProfileRepo(login: "ash"), available: true) == [.recheck, .mini, .gifSize, .saveGIF, .disconnect])
        #expect(GitHubPetPage.actions(for: .needsInstall(login: "ash"), available: true) == [.recheck, .mini, .gifSize, .saveGIF, .disconnect])
        #expect(GitHubPetPage.actions(for: .working, available: true).isEmpty)
        let connected = GitHubPetStatus.connected(login: "ash", lastPublished: Date(), lastFailure: nil, autoPublish: false)
        #expect(GitHubPetPage.actions(for: connected, available: true)
            == [.publishNow, .autoPublish, .mini, .viewProfile, .gifSize, .saveGIF, .remove, .disconnect])
    }

    /// Spec §5: disconnecting while connected asks about the pet; afterwards the app installation can be removed on GitHub.
    @Test func disconnectingAsksAboutThePetAndThenOffersTheInstallation() {
        #expect(GitHubPetPage.actions(for: .confirmingDisconnect(login: "ash"), available: true)
            == [.removePetAndDisconnect, .keepPetAndDisconnect, .cancelDisconnect])
        #expect(GitHubPetPage.actions(for: .disconnected, available: true, uninstall: true)
            == [.uninstallApp, .connect, .mini, .gifSize, .saveGIF])
        #expect(GitHubPetPage.installationsPage == "https://github.com/settings/installations")
    }

    /// Spec §1.8: ←/→ on the size button pick 1× and 2×; other buttons and keys leave the size alone.
    @Test func arrowsOnTheSizeLinePickTheSize() {
        #expect(GitHubPetPage.scale(for: .left, on: .gifSize) == 1)
        #expect(GitHubPetPage.scale(for: .right, on: .gifSize) == 2)
        #expect(GitHubPetPage.scale(for: .right, on: .autoPublish) == nil)
        #expect(GitHubPetPage.scale(for: .confirm, on: .gifSize) == nil)
        // Every state with lines offers the size, before 돌아가기, so ↑/↓ reach it.
        for status in [GitHubPetStatus.disconnected, .needsInstall(login: "ash"),
                       .connected(login: "ash", lastPublished: nil, lastFailure: nil, autoPublish: true)] {
            #expect(GitHubPetPage.actions(for: status, available: true).contains(.gifSize))
        }
    }

    /// 2026-12-23 user report: the last update read "12/23/2026, 11:14 PM" on the Korean screen.
    @Test func theLastUpdateFollowsTheAppLanguage() throws {
        let date = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 23, minute: 14)))
        #expect(L10n.with(.korean) { GitHubPetPage.timeText(date) } == "2026. 12. 23. 오후 11:14")
        // The formatter puts a narrow no-break space before PM.
        #expect(L10n.with(.english) { GitHubPetPage.timeText(date) }.replacingOccurrences(of: "\u{202F}", with: " ") == "12/23/2026, 11:14 PM")
    }

    @Test func theMenuItemNeedsAPokemon() {
        #expect(PetMenuItem.github.isShown(hasPokemon: true))
        #expect(!PetMenuItem.github.isShown(hasPokemon: false))
    }

    @Observable final class FakeState: GitHubPetViewState {
        var githubAvailable = true
        var githubStatus: GitHubPetStatus
        var githubMessage: String?
        var githubMini = true
        var githubPetScale = 2
        var githubUninstallLogin: String?
        var githubStandIn: GamePokemon?
        init(_ status: GitHubPetStatus, message: String? = nil) { githubStatus = status; githubMessage = message }
        func connectGitHub() {}
        func recheckGitHub() {}
        func publishGitHubNow() {}
        func setGitHubAutoPublish(_ on: Bool) {}
        func setGitHubPetScale(_ scale: Int) { githubPetScale = scale }
        func removeFromGitHub() {}
        func askToDisconnectGitHub() {}
        func cancelGitHubDisconnect() {}
        func disconnectGitHub(removingPet: Bool) {}
        func saveProfileGIF() {}
        func setGitHubMini(_ on: Bool) {}
        func copyGitHubCode() {}
    }

    /// The window fits the 펫 page's right side (canvas less the stage and gaps, between heading and message box)
    /// in every state and both languages; the PNGs go to docs/generated for a look.
    @Test func everyStateFitsThePetPageWindow() throws {
        let bundle = Bundle(for: FakeState.self)
        for name in ["Galmuri11", "Galmuri11-Bold", "Galmuri9"] {
            if let url = bundle.url(forResource: name, withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
        let width = HGSS.Metrics.canvas.width - HGSS.ds(104) - HGSS.ds(6) * 3
        let room = HGSS.Metrics.canvas.height - HGSS.Metrics.menuButtonHeight - HGSS.Metrics.buttonHeight - HGSS.ds(8) - HGSS.ds(4) * 2
        let states: () -> [(String, FakeState)] = { [
            ("disconnected", FakeState(.disconnected)),
            ("code", FakeState(.waitingForCode(userCode: "WDJB-MJHT"))),
            ("code-copied", FakeState(.waitingForCode(userCode: "WDJB-MJHT"), message: L10n.t("코드를 복사했어요."))),
            ("expired", FakeState(.disconnected, message: L10n.t("코드 시간이 지났어요. 다시 연결해 주세요."))),
            ("no-repo", FakeState(.needsProfileRepo(login: "a-rather-long-login"))),
            ("confirm-disconnect", FakeState(.confirmingDisconnect(login: "a-rather-long-login"))),
            ("disconnected-after", {
                let state = FakeState(.disconnected, message: L10n.t("프로필의 펫은 그대로 남아 있어요. 다시 연결해 「프로필에서 제거」로 지울 수 있어요."))
                state.githubUninstallLogin = "a-rather-long-login"
                return state
            }()),
            ("small", { let state = FakeState(.disconnected); state.githubPetScale = 1; return state }()),
            ("connected-now", FakeState(.connected(login: "a-rather-long-login", lastPublished: Date(timeIntervalSince1970: 1_800_000_000),
                                                   lastFailure: nil, autoPublish: true), message: L10n.t("새 그림은 최대 10분 뒤에 프로필에 보여요."))),
            ("taken-over", FakeState(.connected(login: "a-rather-long-login", lastPublished: Date(timeIntervalSince1970: 1_800_000_000),
                                                lastFailure: L10n.t("다른 Mac에서 연결해서 자동 반영을 껐어요."), autoPublish: false))),
            ("connected", FakeState(.connected(login: "a-rather-long-login", lastPublished: Date(timeIntervalSince1970: 1_800_000_000),
                                               lastFailure: L10n.t("반영하지 못했어요. 잠시 뒤 다시 해 볼게요."), autoPublish: true))),
            ("stand-in", {
                // The longest case: right after 「지금 반영」. A failure takes the line's place.
                let state = FakeState(.connected(login: "a-rather-long-login", lastPublished: Date(timeIntervalSince1970: 1_800_000_000),
                                                 lastFailure: nil, autoPublish: true), message: L10n.t("새 그림은 최대 10분 뒤에 프로필에 보여요."))
                state.githubStandIn = GamePokemon(species: "Dragonite", level: 55)
                return state
            }()),
            ("gave-up", FakeState(.connected(login: "a-rather-long-login", lastPublished: Date(timeIntervalSince1970: 1_800_000_000),
                                             lastFailure: L10n.t("반영하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요."), autoPublish: true))),
        ] }
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../../../../docs/generated/hgss-audit").standardizedFileURL
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for language in [AppLanguage.korean, .english] {
            for (name, state) in L10n.with(language, states) {
                let image = try L10n.with(language) {
                    let page = GitHubPetPage(state: state, cursor: 0) { _ in }
                        .frame(width: width).fixedSize(horizontal: false, vertical: true)
                        .environment(\.colorScheme, .light)
                    let renderer = ImageRenderer(content: page)
                    renderer.scale = 1
                    return try #require(renderer.cgImage)
                }
                #expect(CGFloat(image.height) <= room, "\(language) \(name): \(image.height) > \(room)")
                let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try data.write(to: directory.appendingPathComponent("github-pet-\(name)-\(language.rawValue).png"))
            }
        }
    }
}
