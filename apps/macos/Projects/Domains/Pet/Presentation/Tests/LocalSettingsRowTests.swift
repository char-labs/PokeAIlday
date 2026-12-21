import PetDomain
import Testing
@testable import PetPresentation

struct LocalSettingsRowTests {
    @Test func rowsFollowTheScreenOrder() {
        let rows = LocalSettingsRow.all
        #expect(rows.first == .notifications)
        #expect(rows.suffix(2) == [.update, .reset])
        #expect(Array(rows.dropFirst().dropLast(2)) == LanguagePreference.all.map(LocalSettingsRow.language)
            + [.lounge] + NearbyOption.allCases.map(LocalSettingsRow.nearby))
        #expect(rows.compactMap(\.language) == LanguagePreference.all)
    }
}
