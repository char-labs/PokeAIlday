import AppKit
import PetDomain
import Testing
@testable import PetPresentation

private final class SubstituteAppearanceResources: NSObject {}
@MainActor
struct HGSSSubstituteAppearanceTests {
    @Test func substitutePersistsAtIdleAndAsAttackTargetWhileAttackerTemporarilyUsesItsOwnArt() throws {
        let bundle = Bundle(for: SubstituteAppearanceResources.self)
        var player = GamePokemon(species:"Charizard",level:42), opponent = GamePokemon(species:"Venusaur",level:100)
        player.battleSubstitute = true; opponent.battleSubstitute = true
        let backDoll = try #require(HGSSBattleSpriteStore.picture(named:"substitute-back",bundle:bundle))
        let frontDoll = try #require(HGSSBattleSpriteStore.picture(named:"substitute-front",bundle:bundle))
        let idle = HGSSBattleScene(frame:.init(player:player,opponent:opponent),sprite:{ _ in nil },bundle:bundle)
        #expect(idle.displayImage(player,back:true,tick:0,bundle:bundle)?.tiffRepresentation == backDoll.tiffRepresentation)
        #expect(idle.displayImage(opponent,back:false,tick:0,bundle:bundle)?.tiffRepresentation == frontDoll.tiffRepresentation)
        var frame = BattleAnimationFrame(player:player,opponent:opponent)
        frame.originalMoveID = 33; frame.originalPlayerActs = true; frame.originalFrame = 1
        let attacking = HGSSBattleScene(frame:frame,sprite:{ _ in nil },bundle:bundle)
        let actorArt = try #require(HGSSBattleSpriteStore.image(name:player.name,back:true,tick:0,bundle:bundle))
        #expect(attacking.displayImage(player,back:true,tick:0,bundle:bundle)?.tiffRepresentation == actorArt.tiffRepresentation)
        #expect(attacking.displayImage(opponent,back:false,tick:0,bundle:bundle)?.tiffRepresentation == frontDoll.tiffRepresentation)
    }
    @Test func substituteCreationUsesItsSourcePicturePushInsteadOfCommittedFinalFlag() throws {
        let bundle = Bundle(for: SubstituteAppearanceResources.self)
        var player = GamePokemon(species:"Charizard",level:42)
        let opponent = GamePokemon(species:"Venusaur",level:100)
        player.battleSubstitute = true
        let receipt = try #require(HGSSOriginalMovePlayback.cached(moveID:164,bundle:bundle))
        let push = try #require(receipt.script.pictures.first { $0.opcode == 68 && $0.arguments == [2] })
        var frame = BattleAnimationFrame(player:player,opponent:opponent)
        frame.originalMoveID = 164; frame.originalPlayerActs = true; frame.originalFrame = 0
        let beginning = HGSSBattleScene(frame:frame,sprite:{ _ in nil },bundle:bundle)
        let original = try #require(HGSSBattleSpriteStore.image(name:player.name,back:true,tick:0,bundle:bundle))
        #expect(beginning.displayImage(player,back:true,tick:0,bundle:bundle)?.tiffRepresentation == original.tiffRepresentation)
        frame.originalFrame = push.frame + 1
        let afterPush = HGSSBattleScene(frame:frame,sprite:{ _ in nil },bundle:bundle)
        let doll = try #require(HGSSBattleSpriteStore.picture(named:"substitute-back",bundle:bundle))
        #expect(afterPush.displayImage(player,back:true,tick:0,bundle:bundle)?.tiffRepresentation == doll.tiffRepresentation)
    }
}
