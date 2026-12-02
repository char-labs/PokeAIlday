import Foundation

/// Pinned HGSS waza_tbl.narc move-record byte0x0b (unkB), IDs0...467.
/// Source SHA256654d7edd0b0be66f6189ee87026dd701a2b8d98afa19a3991c8417803c50faea.
/// Battle controllerDD74 uses0x10 for MirrorMove; the same byte declares
/// Protect(0x02), MagicCoat(0x04), Snatch(0x08) applicability independently.
public extension GameMove {
    /// The charge hides its user until the strike (Fly, Dig, Dive, Bounce, Shadow Force).
    var isSemiInvulnerableCharge: Bool { LocalBattleMoveFlags.semiInvulnerableCharges.contains(moveId ?? 0) }
    /// When it works, the user leaves the field with its own animation and is not shown again: Teleport's animation
    /// hides it (subscript_0122_Teleport), Baton Pass deletes it (subscript_0114_BatonPass).
    var takesUserOffField: Bool { [100, 226].contains(moveId ?? 0) }
    /// When it works, the target is deleted right after the animation (subscript_0091_ForceSwitchOrFlee: Roar, Whirlwind).
    var takesTargetOffField: Bool { [18, 46].contains(moveId ?? 0) }
}

enum LocalBattleMoveFlags {
    /// The charge turn's own line, buffered by each move_script (msg_0197) and printed after the charge animation.
    static func chargeMessage(moveID: Int, name: String) -> String {
        switch moveID {
        case 13: L10n.t("{name}의 주위에서 공기가 소용돌이친다!", ["name": name])
        case 19: L10n.t("{name|은/는} 하늘 높이 날아올랐다!", ["name": name])
        case 76: L10n.t("{name|은/는} 빛을 흡수했다!", ["name": name])
        case 91: L10n.t("{name|은/는} 땅속으로 파고들었다!", ["name": name])
        case 130: L10n.t("{name|은/는} 목을 움츠렸다!", ["name": name])
        case 143: L10n.t("{name|을/를} 격렬한 빛이 감쌌다!", ["name": name])
        case 291: L10n.t("{name|은/는} 물속에 몸을 숨겼다!", ["name": name])
        case 340: L10n.t("{name|은/는} 높이 뛰어올랐다!", ["name": name])
        case 467: L10n.t("{name}의 모습이 순식간에 사라졌다!", ["name": name])
        default: L10n.t("{name|은/는} 다음 공격을 준비하고 있다!", ["name": name])
        }
    }

    /// Fly, Dig, Dive, Bounce, Shadow Force: the effect scripts that set MOVE_EFFECT_FLAG_SEMI_INVULNERABLE.
    static let semiInvulnerableCharges: Set<Int> = [19, 91, 291, 340, 467]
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
