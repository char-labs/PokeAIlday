import CoreGraphics

/// Native56:022251CC installs an OBJ window;0222519C removes it on its first callback.
struct HGSSMoveSuperpowerTracks {
    static let duration = 2
    struct Frame: Equatable {
        let objectWindowSlot: Int
        let cloneScale: CGSize
        let windowEnabled: Bool
        let outsidePlanes: Int
        let insideObjectPlanes: Int
        let backgroundPriority: Int
    }
    static func frame(at age: Int) -> Frame? {
        guard age >= 0, age < duration else { return nil }
        return Frame(objectWindowSlot: 0, cloneScale: CGSize(width: Double(Float(bitPattern: 0x3f99999a)), height: Double(Float(bitPattern: 0x3f99999a))),
                     windowEnabled: age == 0, outsidePlanes: 0x1b, insideObjectPlanes: 0x07,
                     backgroundPriority: age == 0 ? 3 : 1)
    }
}
