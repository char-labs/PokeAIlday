import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetPresentation

private final class StarterFixtureResources: NSObject {}

@MainActor
@Suite(.serialized)
struct StarterBriefcaseVisualTests {
    @Test func onboardingEntryWelcomeAndConnectionFitDSCanvas() throws {
        let bundle = Bundle(for: StarterFixtureResources.self)
        for name in ["Galmuri11", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        let actions: [AdventureChoicePanel.Action] = [
            .init(id: "new", title: "새 모험") {},
            .init(id: "restore", title: "기존 모험 불러오기") {},
            .init(id: "dismiss", title: "나중에") {}
        ]
        try capture(AdventureChoicePanel(title: "모험을 시작할까요?",
            message: "처음이라면 새 모험을 시작하세요.\n다른 Mac의 모험은 GitHub 계정으로 불러올 수 있어요.", actions: actions), name: "onboarding-entry")
        try capture(AdventureChoicePanel(title: "이상해씨를 선택했어요!",
            message: "CLI: Claude Code·Codex 로컬 토큰으로 성장해요.\nDesktop: 로그인·온라인 중 앱 활동으로 성장해요. 대화 토큰은 측정하지 않아요.",
            detail: "이 Mac에 저장됨 · 로그인하면 온라인 모험을 이어갈 수 있어요.", pokemon: "Bulbasaur",
            actions: [.init(id: "connect", title: "GitHub 연결하기") {}, .init(id: "dismiss", title: "나중에") {}])
            .environment(\.hgssAssetBundle, bundle), name: "onboarding-welcome")
        // The local guide's copy (`PetView.firstPokemonGuide`), Korean and English.
        let localGuide = [
            ("ko", "이상해씨를 선택했어요!", "Claude Code·Codex의 로컬 토큰으로 성장해요. 웹·클라우드 작업은 기록이 없어 세지 않아요.\nClaude·ChatGPT 앱 활동도 성장에 반영해요. 대화 내용이나 앱의 토큰은 수집하지 않아요.", "모험 시작"),
            ("en", "You chose Bulbasaur!", "It grows from local Claude Code and Codex tokens. Web and cloud tasks leave no local record, so they don't count.\nClaude and ChatGPT app activity counts too. Conversations and app tokens are never collected.", "Start")
        ]
        for (language, title, message, start) in localGuide {
            try capture(AdventureChoicePanel(title: title, message: message, pokemon: "Bulbasaur",
                actions: [.init(id: "start", title: start) {}])
                .environment(\.hgssAssetBundle, bundle), name: "onboarding-local-guide-\(language)")
        }
        for phase in [GameConnectionPhase.pending, .conflict, .needsReview] {
            try capture(AdventureChoicePanel(title: phase.title, message: "기존 모험과 저장본을 먼저 확인해 주세요",
                detail: "다시 확인은 저장 상태만 확인해요. 구매나 배틀 행동을 새로 실행하지 않아요.",
                actions: [.init(id: "account", title: "저장본 선택하기") {}, .init(id: "retry", title: "다시 확인", enabled: phase != .conflict) {}, .init(id: "dismiss", title: "닫기") {}]),
                name: "onboarding-\(phase.rawValue)")
        }
        var preview = StarterSelectionState(johto: false)
        preview.preview(at: 0)
        preview.moveConfirmation(to: 1)
        try capture(StarterBriefcaseView(initialState: preview, snapshotElapsed: 0.5,
            sprite: { HGSSBattleSpriteStore.image(name: $0, back: false, bundle: bundle) }, onChoose: { _ in false }), name: "starter-confirm-back")
    }

    @Test func rendersEachChoiceAndConfirmationWithRealBundledPokemon() throws {
        let bundle = Bundle(for: StarterFixtureResources.self)
        for name in ["Galmuri11", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        for index in 0..<3 {
            var state = StarterSelectionState(johto: false)
            state.move(to: index)
            let candidate = state.candidate
            let image = try #require(HGSSBattleSpriteStore.image(name: candidate.species, back: false, bundle: bundle))
            #expect(image.size.width > 0 && image.size.height > 0)
            try capture(StarterBriefcaseView(initialState: state, snapshotElapsed: 0.5, onChoose: { _ in false }), name: "starter-choice-\(index)")
            state.preview(at: 0)
            try capture(StarterBriefcaseView(initialState: state, snapshotElapsed: 0.5, sprite: { _ in image }, onChoose: { _ in false }), name: "starter-preview-\(index)")
        }
        var preview = StarterSelectionState(johto: false)
        preview.preview(at: 0)
        try capture(StarterBriefcaseView(initialState: preview, snapshotElapsed: 0.35, sprite: { _ in nil }, onChoose: { _ in false }), name: "starter-confirm-waiting")
        try capture(StarterBriefcaseView(initialState: StarterSelectionState(johto: false), snapshotElapsed: 0.15, onChoose: { _ in false }), name: "starter-reveal-half")
        try capture(StarterBriefcaseView(initialState: preview, snapshotElapsed: 0.5, sprite: { _ in nil }, onChoose: { _ in false }), name: "starter-missing-sprite")
        try capture(StarterBriefcaseView(initialState: StarterSelectionState(johto: false), snapshotElapsed: 0.2, reducedMotion: true, onChoose: { _ in false }), name: "starter-reduced-motion")
        try capture(StarterInvitationView(), name: "starter-invitation", size: PetSurfaceMetrics.size(hasPokemon: false))
    }

    private func capture<V: View>(_ view: V, name: String, size: CGSize = CGSize(width: 512, height: 384)) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width == Int(size.width) && image.height == Int(size.height))
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("AGENTS.md").path) {
            guard root.path != "/" else { throw CocoaError(.fileNoSuchFile) }
            root.deleteLastPathComponent()
        }
        let directory = AuditOutput.directory(root: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
