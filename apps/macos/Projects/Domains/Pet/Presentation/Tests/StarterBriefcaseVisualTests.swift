import AppKit
import CoreText
import SwiftUI
import Testing
@testable import PetPresentation

private final class StarterFixtureResources: NSObject {}

@MainActor
@Suite(.serialized)
struct StarterBriefcaseVisualTests {
    @Test func rendersEachChoiceAndConfirmationWithRealBundledPokemon() throws {
        let bundle = Bundle(for: StarterFixtureResources.self)
        for name in ["Galmuri11", "Galmuri9"] {
            let url = try #require(bundle.url(forResource: name, withExtension: "ttf"))
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        for index in 0..<3 {
            var state = StarterSelectionState()
            state.move(to: index)
            let candidate = state.candidate
            let image = try #require(HGSSBattleSpriteStore.image(name: candidate.species, back: false, bundle: bundle))
            #expect(image.size.width > 0 && image.size.height > 0)
            try capture(StarterBriefcaseView(initialState: state, snapshotElapsed: 0.2, onChoose: { _ in false }), name: "starter-choice-\(index)")
            state.preview(at: 0)
            try capture(StarterBriefcaseView(initialState: state, snapshotElapsed: 0, sprite: { _ in image }, onChoose: { _ in false }), name: "starter-preview-\(index)")
        }
        var preview = StarterSelectionState()
        preview.preview(at: 0)
        try capture(StarterBriefcaseView(initialState: preview, snapshotElapsed: 0, sprite: { _ in nil }, onChoose: { _ in false }), name: "starter-missing-sprite")
        try capture(StarterBriefcaseView(snapshotElapsed: 0.2, reducedMotion: true, onChoose: { _ in false }), name: "starter-reduced-motion")
        try capture(StarterInvitationView(), name: "starter-invitation", size: CGSize(width: 104, height: 88))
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
        let directory = root.appendingPathComponent("docs/generated/hgss-audit")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
