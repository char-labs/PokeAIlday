import AppKit
import Foundation
import Testing
@testable import PetPresentation

private final class MoveScriptResources: NSObject {}

@MainActor
struct HGSSMoveScriptTests {
    private struct Catalog: Decodable {
        let scripts: [String: HGSSMoveScript]
        let programs: [String: HGSSOriginalMoveEffects.Program]
    }
    private func catalog() throws -> Catalog {
        let url = try #require(Bundle(for: MoveScriptResources.self).url(forResource: "HGSSOriginalMoveEffects", withExtension: "json"))
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    @Test func backgroundChoiceUsesDefenderSideAndContestBranch() throws {
        let script = HGSSMoveScript(words: [34, 3, 4, 5, 1], commands: [
            .init(offset: 0, opcode: 34, arguments: [3, 4, 5], callback: [], nextOffset: 4),
            .init(offset: 4, opcode: 1, arguments: [], callback: [], nextOffset: 5)
        ], diagnostics: [], targetRange: nil)
        #expect(script.playback(programs: [:]).backgrounds.first?.id == 3)
        #expect(script.playback(programs: [:], context: .init(attackerIsPlayer: false)).backgrounds.first?.id == 4)
        #expect(script.playback(programs: [:], context: .init(contest: true)).backgrounds.first?.id == 5)
    }

    @Test func zeroDelayPaletteFadeStillWaitsForEveryRepeatAndOnlyFirstHold() {
        #expect(HGSSMoveScript.taskDuration(id: 34, arguments: [2, 0, 2, 13311, 10, 0]) == 49)
        #expect(HGSSMoveScript.taskDuration(id: 34, arguments: [2, 0, 2, 13311, 10, 5]) == 54)
    }

    @Test func backgroundShakeKeepsWaitAliveThroughFinalRepeat() throws {
        let args = [2, 4, 1, 3, 1]
        let duration = try #require(HGSSMoveScript.taskDuration(id: 68, arguments: args))
        #expect(duration == 27)
        let task = HGSSMoveScript.TaskEvent(frame: 0, id: 68, arguments: args, duration: duration)
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: 13).backgroundOffset == CGPoint(x: 4, y: 8))
        #expect(HGSSMoveTaskVisuals.frame(tasks: [task], at: duration).backgroundOffset == .zero)
    }

    @Test func explicitEmitterCommandsRegisterTheActualResourceEmitter() throws {
        let bundle = Bundle(for: MoveScriptResources.self)
        let catalog = try #require(HGSSOriginalMoveEffects.load(bundle: bundle))
        let script = try #require(catalog.scripts?["48"])
        let playback = script.playback(programs: catalog.programs)
        let command = try #require(script.commands.first { $0.opcode == 47 })
        let event = try #require(playback.emitters.first)
        #expect(event.emitterIndex == command.arguments[2])
        let moving = try #require(playback.tasks.first { $0.id == 65 })
        #expect(moving.emitterEventIndex == 0)
        #expect(moving.emitterPosition(at: moving.frame + 3, actor: .init(x: -4096), target: .init(x: 4096)) != nil)
    }

    @Test func all467ScriptsDecodeAtValidatedWordBoundaries() throws {
        let catalog = try catalog()
        #expect(catalog.scripts.count == 467)
        for script in catalog.scripts.values {
            #expect(script.diagnostics.isEmpty)
            #expect(script.commands.first?.offset == 0)
            #expect(script.commands.last?.nextOffset == script.words.count)
            let offsets = Set(script.commands.map(\.offset))
            for command in script.commands {
                var targets: [Int] = []
                let o = command.offset, a = command.arguments
                switch command.opcode {
                case 13: targets = [o + 1 + a[0], o + 2 + a[1]]
                case 14: targets = [o + 2 + a[1]]
                case 15, 71, 72, 87: targets = [o + 1 + a[0]]
                case 64: targets = [o + 2 + a[1], o + 3 + a[2]]
                case 70: targets = a.enumerated().map { o + 1 + $0.offset + $0.element }
                default: break
                }
                #expect(targets.allSatisfy { offsets.contains($0) })
            }
        }
    }

    @Test func normalWildContextsTerminateWithoutInventedTargets() throws {
        let catalog = try catalog()
        for script in catalog.scripts.values {
            let playback = script.playback(programs: catalog.programs)
            #expect(playback.completed)
            #expect(!playback.diagnostics.contains { $0.contains("Invalid script target") || $0.contains("limit exceeded") })
            #expect(playback.emitters.allSatisfy { event in
                catalog.programs[String(event.resourceIndex)]?.emitters.indices.contains(event.emitterIndex) == true
            })
        }
    }

    @Test func flamethrowerUsesScriptSelectedEmittersAndFiftyFrameWait() throws {
        let catalog = try catalog()
        let script = try #require(catalog.scripts["53"])
        let playback = script.playback(programs: catalog.programs)
        #expect(playback.emitters.map(\.emitterIndex) == [1, 0])
        #expect(playback.emitters.map(\.positionMode) == [17, 4])
        #expect(playback.emitters[0].callback.first == [0, 2, 6, 1, 0, 0])
        #expect(playback.emitters[1].frame - playback.emitters[0].frame == 52)
        #expect(playback.tasks.contains { $0.id == 33 && $0.arguments == [0, 1, 0, 12, 2124] })
    }

    @Test func waterGunSelectsOnlyItsContextBranchInsteadOfAllElevenEmitters() throws {
        let catalog = try catalog()
        let script = try #require(catalog.scripts["55"])
        let playback = script.playback(programs: catalog.programs)
        #expect(playback.emitters.map(\.emitterIndex) == [2, 0, 1])
        #expect(playback.emitters.map(\.positionMode) == [18, 4, 4])
    }

    @Test func intentionallyEmptyOriginalScriptsDoNotInventParticleEffects() throws {
        let catalog = try catalog()
        for id in [119, 267] {
            let script = try #require(catalog.scripts[String(id)])
            let playback = script.playback(programs: catalog.programs)
            #expect(playback.completed && playback.duration == 0)
            #expect(playback.emitters.isEmpty && playback.tasks.isEmpty)
        }
    }

    @Test func loopsAndInlineCallbacksDoNotBecomeSpuriousWaits() throws {
        let catalog = try catalog()
        let script = try #require(catalog.scripts["333"])
        let sprite = try #require(script.commands.first { $0.opcode == 78 })
        #expect(sprite.arguments.count == 13)
        #expect(Array(sprite.arguments.suffix(4)) == [-15, -5, 10, 32])
        #expect(script.commands.first { $0.offset == sprite.nextOffset }?.opcode == 22)
        let screech = try #require(catalog.scripts["103"])
        let playback = screech.playback(programs: catalog.programs)
        #expect(playback.emitters.map(\.positionMode) == [3, 3])
        #expect(playback.tasks.filter { $0.id == 52 }.map(\.arguments) == [[8, 8, 264], [16, -16, 264], [8, 8, 264]])
    }
    @Test func movingEmitterTasksBindOriginalHandleAndUseSourceCoordinates() throws {
        let catalog = try catalog()
        let scripts = catalog.scripts.values.map { $0.playback(programs: catalog.programs) }
        let bound = scripts.flatMap(\.tasks).filter { [65, 66, 72].contains($0.id) && $0.arguments.first == 0 }
        #expect(!bound.isEmpty)
        #expect(bound.allSatisfy { $0.emitterEventIndex != nil })
        let task = HGSSMoveScript.TaskEvent(frame: 10, id: 65,
            arguments: [0, 0, 0, 0, 10, 0, 0, 0, 0], duration: 11)
        let start = HGSSParticleSimulation.Vector(x: 0, y: 0)
        let end = HGSSParticleSimulation.Vector(x: 17200, y: 8600)
        #expect(task.emitterPosition(at: 10, actor: start, target: end)?.x == 0)
        #expect(task.emitterPosition(at: 15, actor: start, target: end)?.x == 8600)
        #expect(task.emitterPosition(at: 20, actor: start, target: end)?.x == 17200)
        let arc = HGSSMoveScript.TaskEvent(frame: 0, id: 66,
            arguments: [0, 0, 0, 0, 10, 20, 0, 0, 0], duration: 11)
        #expect((arc.emitterPosition(at: 5, actor: start, target: end)?.y ?? 0) > 4300)
    }

}
