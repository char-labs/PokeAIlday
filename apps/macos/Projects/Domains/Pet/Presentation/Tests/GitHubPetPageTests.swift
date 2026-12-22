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
        #expect(GitHubPetPage.actions(for: .disconnected, available: false) == [.mini, .saveGIF])
        #expect(GitHubPetPage.actions(for: .connected(login: "ash", lastPublished: nil, lastFailure: nil, autoPublish: true),
                                      available: false) == [.mini, .saveGIF])
    }

    @Test func eachStateOffersItsNextStep() {
        // 2026-12-22 user request: 미니 펫으로 올리기 in every state, for the published GIF and 「GIF로 저장」 alike.
        #expect(GitHubPetPage.actions(for: .disconnected, available: true) == [.connect, .mini, .saveGIF])
        // 2026-12-22 user request: a 코드 복사 button while the code waits, beside the automatic copy.
        #expect(GitHubPetPage.actions(for: .waitingForCode(userCode: "ABCD-1234"), available: true)
            == [.copyCode, .connect, .mini, .saveGIF])
        #expect(GitHubPetPage.actions(for: .needsProfileRepo(login: "ash"), available: true) == [.recheck, .mini, .saveGIF, .disconnect])
        #expect(GitHubPetPage.actions(for: .needsInstall(login: "ash"), available: true) == [.recheck, .mini, .saveGIF, .disconnect])
        #expect(GitHubPetPage.actions(for: .working, available: true).isEmpty)
        let connected = GitHubPetStatus.connected(login: "ash", lastPublished: Date(), lastFailure: nil, autoPublish: false)
        #expect(GitHubPetPage.actions(for: connected, available: true)
            == [.publishNow, .autoPublish, .mini, .viewProfile, .saveGIF, .remove, .disconnect])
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
        init(_ status: GitHubPetStatus, message: String? = nil) { githubStatus = status; githubMessage = message }
        func connectGitHub() {}
        func recheckGitHub() {}
        func publishGitHubNow() {}
        func setGitHubAutoPublish(_ on: Bool) {}
        func removeFromGitHub() {}
        func disconnectGitHub() {}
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
            ("expired", FakeState(.disconnected, message: L10n.t("코드 시간이 지났어요. 다시 연결해 주세요."))),
            ("no-repo", FakeState(.needsProfileRepo(login: "a-rather-long-login"))),
            ("connected", FakeState(.connected(login: "a-rather-long-login", lastPublished: Date(timeIntervalSince1970: 1_800_000_000),
                                               lastFailure: L10n.t("반영하지 못했어요. 잠시 뒤 다시 해 볼게요."), autoPublish: true))),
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
