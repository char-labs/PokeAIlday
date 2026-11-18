import Foundation

/// Where render audits write their PNGs. With `POKEAILDAY_RENDER_LANGUAGE=en` the same screens go to
/// `docs/generated/hgss-audit-en` so they can be compared side by side with the default Korean captures.
enum AuditOutput {
    static func directory(root: URL) -> URL {
        let language = ProcessInfo.processInfo.environment["POKEAILDAY_RENDER_LANGUAGE"]
        return root.appendingPathComponent("docs/generated/hgss-audit" + (language.map { "-\($0)" } ?? ""), isDirectory: true)
    }
}
