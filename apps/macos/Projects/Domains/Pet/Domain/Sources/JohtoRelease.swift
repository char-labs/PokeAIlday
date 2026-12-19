import Foundation

/// Johto switch: added off in Release in stage 4 (docs/plans/2026-12-18-johto-stage4-encounters.md) and turned on for
/// every build in stage 7 (docs/plans/2026-12-19-johto-stage7-release-prep.md). Rules that depend on it take a `johto`
/// parameter defaulting to this value, so tests still check the Kanto-only rules with `johto: false`.
public enum JohtoRelease {
    public static let isEnabled = true
}
