import Foundation
import PetDomain
import Testing
@testable import PetPresentation

/// Spec 2026-12-21-github-readme-pet-gif §2 and §5: which buttons the GitHub screen shows in each state.
@MainActor
struct GitHubPetPageTests {
    @Test func withoutAClientIDOnlyTheGIFCanBeSaved() {
        #expect(GitHubPetPage.actions(for: .disconnected, available: false) == [.saveGIF])
        #expect(GitHubPetPage.actions(for: .connected(login: "ash", lastPublished: nil, lastFailure: nil, autoPublish: true),
                                      available: false) == [.saveGIF])
    }

    @Test func eachStateOffersItsNextStep() {
        #expect(GitHubPetPage.actions(for: .disconnected, available: true) == [.connect, .saveGIF])
        #expect(GitHubPetPage.actions(for: .waitingForCode(userCode: "ABCD-1234"), available: true) == [.connect, .saveGIF])
        #expect(GitHubPetPage.actions(for: .needsProfileRepo(login: "ash"), available: true) == [.recheck, .saveGIF, .disconnect])
        #expect(GitHubPetPage.actions(for: .needsInstall(login: "ash"), available: true) == [.recheck, .saveGIF, .disconnect])
        #expect(GitHubPetPage.actions(for: .working, available: true).isEmpty)
        let connected = GitHubPetStatus.connected(login: "ash", lastPublished: Date(), lastFailure: nil, autoPublish: false)
        #expect(GitHubPetPage.actions(for: connected, available: true)
            == [.publishNow, .autoPublish, .viewProfile, .saveGIF, .remove, .disconnect])
    }

    @Test func theMenuItemNeedsAPokemon() {
        #expect(PetMenuItem.github.isShown(hasPokemon: true))
        #expect(!PetMenuItem.github.isShown(hasPokemon: false))
    }

    @Test func everyLineHasAnEnglishTitle() {
        let keys = GitHubPetPage.Action.allCases.map(\.titleKey) + GitHubPetPage.copyKeys + ["GitHub 프로필에 펫 올리기"]
        #expect(keys.filter { !L10n.hasTranslation($0, in: .english) } == [])
    }
}
