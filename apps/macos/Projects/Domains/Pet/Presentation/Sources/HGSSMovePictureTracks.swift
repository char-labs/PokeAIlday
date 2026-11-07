import Foundation

/// Original Pokepic push/pop and BG2 copies, overlay07 C7B8/C8CC/C910/D5B0/D718.
struct HGSSMovePictureTracks {
    struct Event { let frame: Int; let opcode: Int; let arguments: [Int] }
    enum Source: Equatable { case actor, target, substitute }
    struct Choice: Equatable { let source: Source; let back: Bool }
    struct Copy: Equatable {
        let choice: Choice
        let actor: Bool
        let snapshotFrame: Int
        var follows: Bool
        var positionFrame: Int
    }
    struct Frame {
        var actor: Choice
        var copy: Copy?
        var diagnostics: [String] = []
    }
    static func frame(events: [Event], at tick: Int, actorIsPlayer: Bool, targetIsActor: Bool = false) -> Frame {
        let initial = Choice(source: .actor, back: actorIsPlayer)
        var result = Frame(actor: initial), stack: [Choice] = []
        for event in events where event.frame <= tick {
            if result.copy?.follows == true { result.copy?.positionFrame = event.frame }
            switch event.opcode {
            case 68:
                guard let mode = event.arguments.first, (0...3).contains(mode) else {
                    result.diagnostics.append("Invalid Pokepic replacement mode"); continue
                }
                stack.append(result.actor)
                switch mode {
                case 0: result.actor = Choice(source: targetIsActor ? .actor : .target, back: actorIsPlayer)
                case 1: result.actor = initial
                case 2: result.actor = Choice(source: .substitute, back: actorIsPlayer)
                default: result.actor = Choice(source: .actor, back: !actorIsPlayer)
                }
            case 69:
                if let previous = stack.popLast() { result.actor = previous }
                else { result.diagnostics.append("Pokepic restore without push") }
            case 31:
                guard event.arguments.count == 2, [0, 1].contains(event.arguments[0]) else {
                    result.diagnostics.append("Unimplemented partner BG2 picture copy"); continue
                }
                let actor = event.arguments[0] == 0 || targetIsActor
                result.copy = Copy(choice: actor ? result.actor : Choice(source: .target, back: !actorIsPlayer),
                    actor: actor, snapshotFrame: event.frame, follows: event.arguments[1] == 1, positionFrame: event.frame)
            case 32: result.copy = nil
            case 61:
                if event.arguments.first == 4 { result.copy?.follows = false }
            default: break
            }
        }
        if result.copy?.follows == true { result.copy?.positionFrame = tick }
        return result
    }
}
