import Testing
@testable import PetPresentation

struct HGSSMoveFlyEmitterTracksTests {
    @Test func originalFiveArgumentFlyPacketUsesZeroForOmittedPackedRange() throws {
        let actor = HGSSParticleSimulation.Vector(x:0,y:0,z:64)
        let target = HGSSParticleSimulation.Vector(x:11008,y:8256,z:-640)
        let args = [0,1,0,10,4]
        #expect(HGSSMoveScript.taskDuration(id:73,arguments:args) == 16)
        #expect(try #require(HGSSMoveFlyEmitterTracks.position(args:args,at:4,actor:actor,target:target)).y > target.y)
    }
    @Test func flyEmitterUsesSameBattlerVerticalEndpointAndConstructorPreadvance() throws {
        let actor = HGSSParticleSimulation.Vector(x:11008,y:19264,z:-512)
        let target = HGSSParticleSimulation.Vector(x:33024,y:8256,z:-640)
        let args = [0,0,1,4,2,0]
        let delayed = try #require(HGSSMoveFlyEmitterTracks.position(args:args,at:1,actor:actor,target:target))
        #expect(delayed.x == actor.x && delayed.y == actor.y)
        let first = try #require(HGSSMoveFlyEmitterTracks.position(args:args,at:2,actor:actor,target:target))
        #expect(first.y == 123 * 172)
        let end = try #require(HGSSMoveFlyEmitterTracks.position(args:args,at:5,actor:actor,target:target))
        #expect(end.y == 156 * 172 && end.z == actor.z)
        let down = try #require(HGSSMoveFlyEmitterTracks.position(args:[0,1,0,4,0,2 << 16],at:0,actor:actor,target:target))
        #expect(down.x == target.x && down.y == 75 * 172)
    }
}
