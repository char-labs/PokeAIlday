import AppKit
@testable import PetDomain
import Testing
@testable import PetPresentation

private final class JohtoDialogueResources: NSObject {}

/// Spec 2026-12-17-johto-dialogue: every page of the Johto scripts fits the two-line battle and field window at full
/// size, in Korean and English, with the longest player name.
@MainActor
struct JohtoDialogueLayoutTests {
    @Test(arguments: [AppLanguage.korean, .english]) func everyLineFitsTheDialogueWindow(language: AppLanguage) throws {
        let bundle = Bundle(for: JohtoDialogueResources.self)
        let url = try #require(bundle.url(forResource: "Galmuri11", withExtension: "ttf"))
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        let font = try #require(NSFont(name: "Galmuri11-Regular", size: HGSS.ds(10)))
        // HGSSDialogueWindow: the panel insets on both sides and the room kept for ▼; the text shadow adds 0.8 pt.
        let width = HGSS.Metrics.canvas.width - 2 * HGSS.Metrics.dialogueInset - (HGSS.ds(16) - HGSS.Metrics.dialogueInset) - 1
        let name = language == .korean ? String(repeating: "뷁", count: TrainerProfile.maximumNameLength)
            : String(repeating: "W", count: TrainerProfile.maximumNameLength)
        var widest = ("", CGFloat(0))
        try L10n.with(language) {
            let scripts = JohtoGymBadge.allCases.map { $0.script(player: name) }
                + JohtoBoss.allCases.filter { $0 != .silver }.map { $0.script(player: name, silverStage: 0, champion: false) }
                + (0...5).flatMap { stage in [false, true].map { JohtoBoss.silver.script(player: name, silverStage: stage, champion: $0) } }
            for script in scripts {
                for page in script.opening + script.last + script.half + script.lose + script.reaction + script.win {
                    for line in page.split(separator: "\n") {
                        let measured = (String(line) as NSString).size(withAttributes: [.font: font]).width
                        if measured > widest.1 { widest = (String(line), measured) }
                        #expect(measured <= width, "\(line): \(measured) > \(width)")
                    }
                }
            }
            try #require(widest.1 > 0)
        }
    }
}
