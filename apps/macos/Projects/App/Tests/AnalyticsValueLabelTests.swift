import PetDomain
import PetPresentation
import Testing

struct AnalyticsValueLabelTests {
    private func isLabeled(_ property: String, _ value: String) -> Bool {
        AnalyticsValueLabel.korean(property: property, value: value) != value
    }

    @Test func everyCodeTheAppSendsHasAKoreanLabel() {
        let commands = ["startBattle", "strike", "capture", "runAway", "switchGym", "resolveVictory", "useItem",
                        "purchase", "rest", "chooseActive", "release", "startGym", "forfeitGym",
                        "learnMove", "acceptEvolution", "cancelEvolution"]
        #expect(commands.allSatisfy { isLabeled("command", $0) })
        #expect(AnalyticsSurface.allCases.allSatisfy { isLabeled("surface", $0.rawValue) && isLabeled("panel", $0.rawValue) })
        #expect(["won", "lost", "captured", "fled", "forfeited"].allSatisfy { isLabeled("outcome", $0) })
        #expect(["ok", "recoveredFromBackup", "blocked", "encodeFailed", "writeFailed", "unsupportedVersion"].allSatisfy { isLabeled("result", $0) })
        #expect(["copy", "signature", "existingNewer", "launch", "save"].allSatisfy { isLabeled("reason", $0) })
        #expect(["rejected", "timeout", "writeFailed"].allSatisfy { isLabeled("reason", $0) })
        #expect(["none", "connected", "paused", "published"].allSatisfy { isLabeled("githubPetStatus", $0) })
        #expect(["manual", "automatic", "remove"].allSatisfy { isLabeled("trigger", $0) })
        #expect(["expired", "denied", "network"].allSatisfy { isLabeled("connectFailure", $0) })
        #expect(["network", "forbidden", "conflict", "http"].allSatisfy { isLabeled("publishFailure", $0) })
        #expect(["profileRepo", "install"].allSatisfy { isLabeled("setupNeed", $0) })
        #expect(["app", "disconnect", "readme"].allSatisfy { isLabeled("removedFrom", $0) })
        #expect(["user", "expired"].allSatisfy { isLabeled("disconnectReason", $0) })
        #expect(["user", "anotherMac"].allSatisfy { isLabeled("autoPublishReason", $0) })
        #expect(AnalyticsBattlePhase.allCases.allSatisfy { isLabeled("battlePhase", $0.rawValue) })
        #expect(AnalyticsPanelVisibility.allCases.allSatisfy { isLabeled("panelVisibility", $0.rawValue) })
        #expect(isLabeled("item", "github"))
        #expect(["enabled", "requiresApproval", "failed"].allSatisfy { isLabeled("loginItemStatus", $0) })
        #expect(["checking", "downloading", "validating", "extracting", "preparing", "installing"].allSatisfy { isLabeled("failedStage", $0) })
        #expect([AnalyticsProfile.Origin.newAdventure, .existingSave].allSatisfy { isLabeled("profileOrigin", $0.rawValue) })
        #expect(["token", "battle", "other"].allSatisfy { isLabeled("growthSource", $0) })
        #expect(AnalyticsValueLabel.korean(property: "tokenUsageBucket", value: "10000_to_39999") == "1만 이상~4만 미만")
        #expect(AnalyticsValueLabel.korean(property: "durationBucket", value: "1h_to_3h") == "1시간 이상~3시간 미만")
        #expect(["token_only", "mostly_token", "mixed", "mostly_desktop", "desktop_only", "unknown"].allSatisfy {
            isLabeled("desktopContribution", $0)
        })
    }

    @Test func outcomeIsShownInKoreanAndIDsAreUnchanged() {
        #expect(AnalyticsValueLabel.korean(property: "outcome", value: "won") == "승리")
        #expect(AnalyticsValueLabel.korean(property: "boss", value: "green") == "그린")
        #expect(AnalyticsValueLabel.korean(property: "boss", value: "red") == "레드")
        let id = "6F9619FF-8B86-D011-B42D-00C04FC964FF"
        #expect(AnalyticsValueLabel.korean(property: "milestoneId", value: id) == id)
    }
}
