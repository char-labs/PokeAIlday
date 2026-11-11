import Foundation
import Mixpanel
import PetDomain

/// Sends analytics through the Mixpanel SDK queue (see the 2026-11-11 instrumentation plan).
@MainActor
final class MixpanelAnalyticsRecorder: AnalyticsRecorder {
    static let tokenInfoKey = "PokeAIldayMixpanelToken"
    /// The SDK stores its queue at ~/Library/Caches/<instanceName>_MPDB.sqlite, so the name must be unique.
    private static let instanceName = "com.pokeailday.macos.analytics"
    static let metricDefinitionVersion = 1
    static let eventSchemaVersion = 1

    private let mixpanel: MixpanelInstance
    private var profileOrigin: AnalyticsProfile.Origin?

    /// Returns nil when the build has no token, so the caller falls back to the disabled recorder.
    static func make(bundle: Bundle = .main) -> MixpanelAnalyticsRecorder? {
        guard let token = bundle.object(forInfoDictionaryKey: tokenInfoKey) as? String,
              !token.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        #if DEBUG
        let environment = "development"
        #else
        let environment = "production"
        #endif
        return MixpanelAnalyticsRecorder(token: token, environment: environment)
    }

    private init(token: String, environment: String) {
        let options = MixpanelOptions(token: token, instanceName: Self.instanceName, trackAutomaticEvents: true,
                                      superProperties: ["environment": AnalyticsValueLabel.korean(property: "environment", value: environment)])
        mixpanel = Mixpanel.initialize(options: options)
    }

    func identify(_ profile: AnalyticsProfile) {
        profileOrigin = profile.origin
        mixpanel.identify(distinctId: profile.id.uuidString)
    }

    func record(_ event: AnalyticsEvent) {
        var properties: Properties = [
            "$insert_id": event.eventID.uuidString,
            "time": (event.occurredAt.timeIntervalSince1970 * 1000).rounded(),
            "metricDefinitionVersion": Self.metricDefinitionVersion,
            "eventSchemaVersion": Self.eventSchemaVersion,
        ]
        if let profileOrigin { properties["profileOrigin"] = AnalyticsValueLabel.korean(property: "profileOrigin", value: profileOrigin.rawValue) }
        for (key, value) in event.properties {
            switch value {
            case .string(let text): properties[key] = AnalyticsValueLabel.korean(property: key, value: text)
            case .int(let number): properties[key] = number
            case .double(let number): properties[key] = number
            case .bool(let flag): properties[key] = flag
            }
        }
        mixpanel.track(event: event.name, properties: properties)
    }
}
