import Foundation
import Testing

struct LoginItemTests {
    @Test func registersOnceAfterTheStarterAndOnlyWhereTheAppCanStay() {
        let defaults = UserDefaults(suiteName: "login-item-\(UUID())")!
        var calls = 0
        let register = { () -> String in calls += 1; return "enabled" }
        #expect(LoginItem.registerOnce(hasStarter: false, eligible: true, defaults: defaults, register: register) == nil)
        #expect(LoginItem.registerOnce(hasStarter: true, eligible: false, defaults: defaults, register: register) == nil)
        let event = LoginItem.registerOnce(hasStarter: true, eligible: true, defaults: defaults, register: register)
        #expect(event?.name == "login_item_registered" && event?.properties["loginItemStatus"] == .string("enabled"))
        // Turned off later in System Settings: never registered again.
        #expect(LoginItem.registerOnce(hasStarter: true, eligible: true, defaults: defaults, register: register) == nil)
        #expect(calls == 1)
    }
}
