import Foundation

/// Pinned HGSS waza_tbl.narc move-record byte0x0b (unkB), IDs0...467.
/// Source SHA256654d7edd0b0be66f6189ee87026dd701a2b8d98afa19a3991c8417803c50faea.
/// Battle controllerDD74 uses0x10 for MirrorMove; the same byte declares
/// Protect(0x02), MagicCoat(0x04), Snatch(0x08) applicability independently.
enum LocalBattleMoveFlags {
    private static let protect: [UInt64] = [0xffbfffffffffbffe,0xff2030ecfffffbef,0x77bebfae6f3eff5f,0xbee4e3fbf73ef5d3,0xfeff6f9c3f90a3fa,0x57fe2de5d3f6bffb,0xbffdfffdffffdcbf,0x000000000007de7f]
    private static let coat: [UInt64] = [0x0001a88010000000,0x000030809042e200,0x0504020000184a40,0x0000004000309000,0x8200020002000030,0x1000000000008003,0x2000000000000010,0x0000000000010000]
    private static let snatch: [UInt64] = [0x0040000000004000,0x001bcf0300000400,0x08000010908000a0,0x40101c0008810000,0x0100806080081001,0x0000c00828094004,0x0000000200002000,0x0000000000000180]
    private static let mirror: [UInt64] = [0xffbfffffffffbffe,0xff0030acfffffbef,0x77bebf8e6f3eff5f,0x3ee4e3fbf73ef5d3,0xfeff6f9c3f90a2fa,0x17ff2de5d3f6bffb,0xbffffffdffffdcbf,0x00000000000fde7e]
    private static func contains(_ id: Int, _ words: [UInt64]) -> Bool {
        (0...467).contains(id) && words[id / 64] & (UInt64(1) << (id % 64)) != 0
    }
    static func affectedByProtect(_ id: Int) -> Bool { contains(id,protect) }
    static func reflectable(_ id: Int) -> Bool { contains(id,coat) }
    static func snatchable(_ id: Int) -> Bool { contains(id,snatch) }
    static func mirrorable(_ id: Int) -> Bool { contains(id,mirror) }
}
