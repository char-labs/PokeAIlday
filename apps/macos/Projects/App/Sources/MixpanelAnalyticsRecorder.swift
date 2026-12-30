import AppKit
import Foundation
import Mixpanel
import PetDomain

/// Sends analytics through the Mixpanel SDK queue (see the 2026-11-11 instrumentation plan).
@MainActor
final class MixpanelAnalyticsRecorder: AnalyticsRecorder {
    static let tokenInfoKey = "PokeAIldayMixpanelToken"
    static let serverURLInfoKey = "PokeAIldayMixpanelServerURL"
    static let metricDefinitionVersion = 1
    static let eventSchemaVersion = 7
    static let isQARun = ProcessInfo.processInfo.environment["POKEAILDAY_ANALYTICS_QA"] == "1"

    private static let lastEventTimeKey = "analytics-last-event-time"

    private let mixpanel: MixpanelInstance
    private var inactiveFlush: Task<Void, Never>?
    private let trafficProperties: Properties
    private var identity: AnalyticsIdentity
    private let defaults: UserDefaults
    private let qaDistinctID: String?
    private let linkedQAID: UUID?
    private let lastEventTimeKey: String
    private var clockCheck: AnalyticsClockCheck
    private var profileOrigin: AnalyticsProfile.Origin?
    private var isIdentified = false
    private var profilePetSettings: [String: AnalyticsEvent.Value]?

    /// Returns nil when the build has no token, so the caller falls back to the disabled recorder.
    static func make(bundle: Bundle = .main, linkedQAID: UUID? = nil) -> MixpanelAnalyticsRecorder? {
        guard let token = bundle.object(forInfoDictionaryKey: tokenInfoKey) as? String,
              !token.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        #if DEBUG
        let environment = "development"
        // QA builds may send to a local capture server instead of Mixpanel.
        let serverURL = (bundle.object(forInfoDictionaryKey: serverURLInfoKey) as? String).flatMap { $0.isEmpty ? nil : $0 }
        #else
        let environment = "production"
        let serverURL: String? = nil
        #endif
        // The SDK stores its queue at ~/Library/Caches/<instanceName>_MPDB.sqlite, so the name follows the bundle:
        // a QA build with another bundle ID keeps its own queue.
        let instanceName = "\(bundle.bundleIdentifier ?? "com.pokeailday.macos").analytics"
        return MixpanelAnalyticsRecorder(token: token, environment: environment, instanceName: isQARun ? "\(instanceName).qa" : instanceName,
                                         serverURL: serverURL, isQA: isQARun, linkedQAID: linkedQAID)
    }

    private init(token: String, environment: String, instanceName: String, serverURL: String?, isQA: Bool, linkedQAID: UUID?) {
        trafficProperties = [
            "environment": AnalyticsValueLabel.korean(property: "environment", value: environment),
            "traffic_type": isQA ? "qa" : environment,
        ]
        let options = MixpanelOptions(token: token, instanceName: instanceName, trackAutomaticEvents: true,
                                      superProperties: trafficProperties, serverURL: serverURL)
        mixpanel = Mixpanel.initialize(options: options)
        identity = AnalyticsIdentity(userID: mixpanel.userId,
                                     productionDefaults: !isQA && environment == "production" ? .standard : nil)
        defaults = .standard
        self.linkedQAID = isQA ? linkedQAID : nil
        qaDistinctID = isQA ? UUID().uuidString : nil
        lastEventTimeKey = isQA ? "\(Self.lastEventTimeKey)-qa" : Self.lastEventTimeKey
        clockCheck = AnalyticsClockCheck(lastEventTime: defaults.object(forKey: lastEventTimeKey) as? Date)
        if self.linkedQAID == nil, let qaDistinctID { selectIdentity(qaDistinctID) }
        registerPetSettings()
    }

    private func selectIdentity(_ id: String) {
        identity.select(id, reset: {
            mixpanel.reset()
            // reset clears super properties. Restore the traffic filter before identifying the next profile.
            mixpanel.registerSuperProperties(trafficProperties)
            profilePetSettings = nil
        }, identify: { id, completion in mixpanel.identify(distinctId: id, completion: completion) })
    }

    /// Spec 2026-12-17-pet-settings-analytics: read again before each event; the SDK queue keeps the order.
    /// The profile gets the same values once identified, and again only when they change.
    private func registerPetSettings() {
        let settings = AnalyticsEvent.petSettings(in: defaults)
        let values = settings.reduce(into: Properties()) { $0[$1.key] = Self.mixpanelValue(property: $1.key, $1.value) }
        mixpanel.registerSuperProperties(values)
        guard isIdentified, !Self.isQARun, settings != profilePetSettings else { return }
        mixpanel.people.set(properties: values)
        profilePetSettings = settings
    }

    private static func mixpanelValue(property: String, _ value: AnalyticsEvent.Value) -> MixpanelType {
        switch value {
        case .string(let text): AnalyticsValueLabel.korean(property: property, value: text)
        case .int(let number): number
        case .double(let number): number
        case .bool(let flag): flag
        }
    }

    func identify(_ profile: AnalyticsProfile) {
        profileOrigin = profile.origin
        if profile.id == linkedQAID || qaDistinctID == nil {
            selectIdentity(profile.id.uuidString)
        } else if linkedQAID != nil, let qaDistinctID {
            selectIdentity(qaDistinctID)
        }
        if !Self.isQARun {
            mixpanel.people.setOnce(properties: [
                "profileOrigin": AnalyticsValueLabel.korean(property: "profileOrigin", value: profile.origin.rawValue),
            ])
        }
        isIdentified = true
        registerPetSettings()
    }

    func record(_ event: AnalyticsEvent) {
        var properties: Properties = [
            "$insert_id": event.eventID.uuidString,
            "time": (event.occurredAt.timeIntervalSince1970 * 1000).rounded(),
            "metricDefinitionVersion": Self.metricDefinitionVersion,
            "eventSchemaVersion": Self.eventSchemaVersion,
        ]
        // Growth summaries use the completed period's time even after an idle flush or relaunch.
        if event.name != "token_growth_daily", event.name != "token_growth_window" {
            if clockCheck.isAnomalous(event.occurredAt) { properties["clockAnomaly"] = true }
            defaults.set(clockCheck.lastEventTime, forKey: lastEventTimeKey)
        } else {
            // The pet settings now may not be the ones of that period, so these leave them empty.
            for key in AnalyticsEvent.petSettings(in: defaults).keys { properties[key] = NSNull() }
        }
        if let profileOrigin { properties["profileOrigin"] = AnalyticsValueLabel.korean(property: "profileOrigin", value: profileOrigin.rawValue) }
        for (key, value) in event.properties { properties[key] = Self.mixpanelValue(property: key, value) }
        registerPetSettings()
        mixpanel.track(event: event.name, properties: properties)
        // The SDK stops its timer on resigning active. The menu bar pet keeps producing events.
        guard !NSApp.isActive, inactiveFlush == nil else { return }
        inactiveFlush = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.inactiveFlush = nil
            self?.mixpanel.flush()
        }
    }

    /// The SDK runs a flush after every earlier `track` on the same queue, so completion means they are stored.
    func flush(completion: @escaping @Sendable () -> Void) {
        inactiveFlush?.cancel()
        inactiveFlush = nil
        mixpanel.flush(completion: completion)
    }
}
