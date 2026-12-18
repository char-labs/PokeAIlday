import Foundation

/// Johto stage 4 switch (docs/plans/2026-12-18-johto-stage4-encounters.md): on in Debug builds and tests, off in Release
/// until stage 7 turns it on. Rules that depend on it take a `johto` parameter defaulting to this value.
public enum JohtoRelease {
    #if DEBUG
    public static let isEnabled = true
    #else
    public static let isEnabled = false
    #endif
}
