import Foundation

/// Battle controller61D30: move attribute9(byte0b) bit0x40 keeps the HP bars.
/// Otherwise FD14/FE02 disables them before the VM and FE50 restores afterwards.
@MainActor
struct HGSSMovePresentationFlags {
    struct Catalog: Decodable {
        let version: Int
        let sourceCommit: String
        let sourceSHA256: String
        let flags: [Int]
    }
    private static var cache: [String: Catalog] = [:]
    static func load(bundle: Bundle) -> Catalog? {
        if let found = cache[bundle.bundlePath] { return found }
        guard let url = bundle.url(forResource:"HGSSMovePresentationFlags",withExtension:"json"),
              let data = try? Data(contentsOf:url), let found = try? JSONDecoder().decode(Catalog.self,from:data),
              found.version == 1, found.flags.count == 468 else { return nil }
        cache[bundle.bundlePath] = found; return found
    }
    static func hidesHUD(moveID: Int, bundle: Bundle = .main) -> Bool {
        guard (1...467).contains(moveID), let catalog = load(bundle:bundle) else { return false }
        return catalog.flags[moveID] & 0x40 == 0
    }
    /// The same attribute byte's bit 0x80 removes the Pokepic shadows for the whole animation.
    static func hidesShadow(moveID: Int, bundle: Bundle = .main) -> Bool {
        guard (1...467).contains(moveID), let catalog = load(bundle:bundle) else { return false }
        return catalog.flags[moveID] & 0x80 != 0
    }
}
