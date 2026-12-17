import Foundation
import Testing
@testable import PetPresentation

struct HGSSMoveSoundTimelineTests {
    @Test func repeatAndDelayedCommandsFollowOriginalHelperByteCounters() {
        let events = [HGSSMoveScript.SoundEvent(frame:10,opcode:25,arguments:[2059,-117,2,3]),
                      .init(frame:10,opcode:26,arguments:[2058,117,4])]
        let result = HGSSMoveSoundTimeline.make(events:events,context:.init())
        #expect(result.actions.filter { $0.soundID == 2059 }.map(\.frame) == [10,13,16])
        #expect(result.actions.first { $0.soundID == 2058 }?.frame == 14)
        #expect(result.actions.first?.pan == -117 && result.diagnostics.isEmpty)
    }
    @Test func panMirroringFollowsActorTargetAndContestSourceCases() {
        var context = HGSSMoveScript.Context()
        #expect(HGSSMoveSoundTimeline.mirroredPan(-117,context:context) == -117)
        context.attackerIsPlayer = false
        #expect(HGSSMoveSoundTimeline.mirroredPan(-117,context:context) == 117)
        context.targetIsActor = true
        #expect(HGSSMoveSoundTimeline.mirroredPan(-117,context:context) == 117)
        context.attackerIsPlayer = true
        #expect(HGSSMoveSoundTimeline.mirroredPan(63,context:context) == -63)
        context.contest = true
        #expect(HGSSMoveSoundTimeline.mirroredPan(63,context:context) == 63)
    }
    @Test func rampStartsItsCurrentCounterAtZeroAndRunsAfterSameFrameScriptCommands() {
        let events = [HGSSMoveScript.SoundEvent(frame:0,opcode:24,arguments:[2059,-10,10,5,1]),
                      .init(frame:1,opcode:22,arguments:[2058,0]),
                      .init(frame:5,opcode:44,arguments:[2059])]
        let result = HGSSMoveSoundTimeline.make(events:events,context:.init(),durationFrames:{ _ in 100 })
        let pans = result.actions.filter { $0.kind == .pan }
        #expect(pans.map(\.frame) == [1,3] && pans.map(\.pan) == [5,10])
        let atOne = result.actions.filter { $0.frame == 1 }
        #expect(atOne[0].kind == .play && atOne[1].kind == .pan)
        #expect(result.actions.last?.kind == .stop)
    }
    @Test func lightweightTimingRetainsProvenanceWithoutShippingAudio() throws {
        final class Anchor {}
        let bundle = Bundle(for: Anchor.self)
        let timing = try #require(HGSSMoveTimingCatalog.load(bundle: bundle))
        #expect(timing.sourceCommit == "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd")
        #expect(timing.soundFrames.count == 266)
        #expect(timing.cryFrames.count == 251)
        #expect(timing.cryVariantFrames.count == 1757)
        #expect(timing.soundDuration(id: 1936) == 29)
        #expect(timing.soundDuration(id: 1938) == 97)
        #expect(timing.soundDuration(id: 2058) == 36)
        #expect(timing.soundDuration(id: 2059) == 36)
        #expect(timing.cryDuration(dex: 1, mode: 7) == 12)
        #expect(timing.cryDuration(dex: 16, mode: 7) == 8)
        #expect(timing.cryDuration(dex: 124, mode: 8) == 61)
        // Johto spans measured with PlayCryEx/IsCryFinished; mode 4 is cut by its 15-tick timer.
        #expect(timing.cryDuration(dex: 200, mode: 0) == 18)
        #expect(timing.cryDuration(dex: 251, mode: 8) == 22)
        #expect(timing.cryDuration(dex: 249, mode: 4) == 16)
        #expect(timing.soundFrames.values.allSatisfy { $0 == -1 || $0 > 0 })
        #expect(bundle.url(forResource: "HGSSMoveAudio", withExtension: "json") == nil)
        #expect(bundle.url(forResource: "sound-2059", withExtension: "wav", subdirectory: "HGSSMoveAudio") == nil)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["POKEAILDAY_AUDIO_QA_ASSETS"] != nil))
    func optionalDeferredAudioCacheHasOriginalProvenanceAndWaveFiles() throws {
        let path = try #require(ProcessInfo.processInfo.environment["POKEAILDAY_AUDIO_QA_ASSETS"])
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let catalog = try JSONDecoder().decode(HGSSMoveAudioCatalog.self,
            from: Data(contentsOf: directory.appendingPathComponent("HGSSMoveAudio.json")))
        #expect(catalog.sourceCommit == "e1d5a4606640e31c44d36714ad0b5cdd9c8763fd")
        #expect(catalog.rendererCommit == "f69e23c63a7d0985a474d0cbaeb2b364174748ac")
        #expect(catalog.sounds.count == 266 && catalog.cries.count == 251 && catalog.cryVariants?.count == 1757)
        #expect(catalog.diagnostics.isEmpty && catalog.rendererLicense == "MIT")
        #expect(catalog.sourceSHA256 == "3b63b5b7aa7714a1906320be106beecebae89f8daf3988be699d41d4309454e6")
        for clip in Array(catalog.sounds.values) + Array(catalog.cries.values) + Array((catalog.cryVariants ?? [:]).values) {
            let url = directory.appendingPathComponent(clip.file)
            let file = try FileHandle(forReadingFrom:url)
            let header = file.readData(ofLength:12); try file.close()
            #expect(header.prefix(4) == Data("RIFF".utf8) && header.suffix(4) == Data("WAVE".utf8))
            #expect(clip.sampleCount > 0 && clip.duration > 0 && clip.sampleRate == 32768)
        }
        #expect(catalog.sounds["2058"] != nil && catalog.sounds["2059"] != nil)
        #expect(catalog.cryVariants?["1:7"]?.volumeBaked == true)
        #expect((catalog.cryVariants?["1:7"]?.duration ?? 1) <= 11.0 / 60)
        #expect((catalog.cryVariants?["1:9"]?.duration ?? 1) <= 13.0 / 60)
    }
    @Test func sourceSoundWaitIncludesFutureRepeatPlaysBeforeFollowingCommand() {
        let script = HGSSMoveScript(words:[],commands:[
            .init(offset:0,opcode:25,arguments:[2000,0,2,3],callback:[],nextOffset:5),
            .init(offset:5,opcode:29,arguments:[],callback:[],nextOffset:6),
            .init(offset:6,opcode:22,arguments:[2001,0],callback:[],nextOffset:9),
            .init(offset:9,opcode:4,arguments:[],callback:[],nextOffset:10)
        ],diagnostics:[],targetRange:nil)
        let result = script.playback(programs:[:],soundDuration:{ $0 == 2000 ? 10 : 5 })
        #expect(result.sounds.last?.frame == 16 && result.duration == 21)
        #expect(result.completed && result.soundTimingResolved)
    }
    @Test func cryWaitUsesActorVariantLengthAndEndCapsOnlyTheFinalSeTail() {
        let script = HGSSMoveScript(words:[],commands:[
            .init(offset:0,opcode:65,arguments:[7,0,100],callback:[],nextOffset:4),
            .init(offset:4,opcode:66,arguments:[0],callback:[],nextOffset:6),
            .init(offset:6,opcode:5,arguments:[2000],callback:[],nextOffset:8),
            .init(offset:8,opcode:4,arguments:[],callback:[],nextOffset:9)
        ],diagnostics:[],targetRange:nil)
        let result = script.playback(programs:[:],soundDuration:{ _ in 1 },cryDuration:{ $0 == 7 ? 11 : nil })
        #expect(result.sounds.last?.frame == 11 && result.duration == 12)
        let long = HGSSMoveScript(words:[],commands:[
            .init(offset:0,opcode:5,arguments:[2000],callback:[],nextOffset:2),
            .init(offset:2,opcode:4,arguments:[],callback:[],nextOffset:3)
        ],diagnostics:[],targetRange:nil)
        #expect(long.playback(programs:[:],soundDuration:{ _ in 200 }).duration == 91)
    }
    @Test func explicitStopClosesOriginalLoopRatherThanTreatingOneRenderedIterationAsEnd() {
        let script = HGSSMoveScript(words:[],commands:[
            .init(offset:0,opcode:22,arguments:[1914,0],callback:[],nextOffset:3),
            .init(offset:3,opcode:0,arguments:[3],callback:[],nextOffset:5),
            .init(offset:5,opcode:44,arguments:[1914],callback:[],nextOffset:7),
            .init(offset:7,opcode:29,arguments:[],callback:[],nextOffset:8),
            .init(offset:8,opcode:4,arguments:[],callback:[],nextOffset:9)
        ],diagnostics:[],targetRange:nil)
        let result = script.playback(programs:[:],soundDuration:{ _ in Int.max })
        #expect(result.duration == 5 && result.completed)
        #expect(result.diagnostics.isEmpty)
    }

    @Test func everyOriginalMoveResolvesTimingAcrossSidesAndTwoTurnBranches() throws {
        final class Anchor {}
        let bundle = Bundle(for:Anchor.self)
        let timing = try #require(HGSSMoveTimingCatalog.load(bundle:bundle))
        struct Catalog: Decodable {
            let scripts: [String:HGSSMoveScript]
            let programs: [String:HGSSOriginalMoveEffects.Program]
        }
        let url = try #require(bundle.url(forResource:"HGSSOriginalMoveEffects",withExtension:"json"))
        let catalog = try JSONDecoder().decode(Catalog.self,from:Data(contentsOf:url))
        for (id,script) in catalog.scripts {
            for player in [true,false] {
                for phase in [0,1] {
                    let result = script.playback(programs:catalog.programs,
                        context:.init(attackerIsPlayer:player,animationFlags:phase),
                        soundDuration:{ timing.soundDuration(id: $0) },
                        soundPlayer:{ timing.soundPlayer(id: $0) },
                        cryDuration:{ timing.cryDuration(dex: 6, mode: $0) })
                    if id == "45" {
                        // Growl starts its second cry at tick 18 and exits the wait at tick 48.
                        #expect(result.commandFrames[60] == [18])
                        #expect(result.commandFrames[87] == [48])
                    }
                    let errors = result.diagnostics.filter {
                        $0.hasPrefix("Original sound duration missing") || $0.hasPrefix("Original cry duration missing") || $0.hasPrefix("Source sound wait requires")
                    }
                    #expect(errors.isEmpty,"Move\(id),player\(player),phase\(phase):\(errors)")
                }
            }
        }
    }

    @Test func aNewSequenceReplacesTheLoopOnItsOwnSEPlayer() {
        let script = HGSSMoveScript(words: [], commands: [
            .init(offset:0,opcode:22,arguments:[2122,0],callback:[],nextOffset:3),
            .init(offset:3,opcode:0,arguments:[3],callback:[],nextOffset:5),
            .init(offset:5,opcode:22,arguments:[2119,0],callback:[],nextOffset:8),
            .init(offset:8,opcode:4,arguments:[],callback:[],nextOffset:9),
        ], diagnostics: [], targetRange: nil)
        let duration: (Int) -> Int? = { $0 == 2122 ? Int.max : 7 }
        #expect(script.playback(programs:[:],soundDuration:duration,soundPlayer:{ _ in 3 }).duration == 12)
        #expect(script.playback(programs:[:],soundDuration:duration,soundPlayer:{ $0 == 2122 ? 3 : 4 }).duration == 96)
    }

}
