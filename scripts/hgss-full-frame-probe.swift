import AppKit
import SwiftUI
import PetDomain
@testable import PetPresentation
precondition([3,4].contains(CommandLine.arguments.count), "Usage: render TEST_BUNDLE NEW_OUTPUT_DIRECTORY [MOVE:VARIANT|all]")
let contexts: [(Int, Int)]
switch CommandLine.arguments.dropFirst(3).first {
case nil:
    contexts = [19,24,42,48,51,53,93,126,307,331,463].map { ($0, 0) } + [(19, 1)]
case "all":
    contexts = (1...467).map { ($0, 0) }
case let selection?:
    let values = selection.split(separator: ":", omittingEmptySubsequences: false)
    guard values.count == 2, let move = Int(values[0]), let variant = Int(values[1]),
          (1...467).contains(move), (0...1).contains(variant) else {
        fatalError("Expected a move ID in 1...467 and a variant in 0...1")
    }
    contexts = [(move, variant)]
}
let root=URL(fileURLWithPath:CommandLine.arguments[2],isDirectory:true)
let bundle=Bundle(path:CommandLine.arguments[1])!
try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
precondition(!FileManager.default.fileExists(atPath:root.appendingPathComponent("manifest.json").path))
MainActor.assumeIsolated {
 let player=GamePokemon(species:"Charizard",level:42,id:UUID(uuidString:"00000000-0000-0000-0000-0000000000FF")!)
 let opponent=GamePokemon(species:"Venusaur",level:100,id:UUID(uuidString:"00000000-0000-0000-0000-0000000001FF")!)
 var manifest:[[String:Any]]=[]
 for (move, variant) in contexts {for side in [true,false] {
  let actor=side ? player:opponent,target=side ? opponent:player
  let receipt=HGSSOriginalMovePlayback.cached(moveID:move,actorIsPlayer:side,animationVariant:variant,
   actorFootDistanceDS:HGSSPokemonPictureMetadata.footDistance(pokemon:actor,back:side,bundle:bundle),
   targetFootDistanceDS:HGSSPokemonPictureMetadata.footDistance(pokemon:target,back:!side,bundle:bundle),
   actorPicturePoint:HGSSPokemonPictureMetadata.picturePoint(pokemon:actor,back:side,bundle:bundle),
   targetPicturePoint:HGSSPokemonPictureMetadata.picturePoint(pokemon:target,back:!side,bundle:bundle),
   actorShadowHeightDS:HGSSPokemonPictureMetadata.shadowHeight(pokemon:actor,back:side,bundle:bundle),
   targetShadowHeightDS:HGSSPokemonPictureMetadata.shadowHeight(pokemon:target,back:!side,bundle:bundle),actorDex:side ? 6:3,targetDex:side ? 3:6,bundle:bundle)!
  // The app plays Transform with the committed post-action appearance.
  var displayActor = actor
  if move == 144 {
   displayActor.beginTemporaryBattleForm(copyAllMoves: true)
   displayActor.battleSpeciesName = target.battleAppearanceName
   displayActor.battleGender = target.battleAppearanceGender
  }
  var samples:[[String:Any]]=[]
  for tick in 0...receipt.duration {
   autoreleasepool {
    var frame=BattleAnimationFrame(player:side ? displayActor : player,opponent:side ? opponent : displayActor)
    frame.originalAnimationVariant=variant;frame.originalMoveID=move;frame.originalPlayerActs=side;frame.originalFrame=tick
    let visual=receipt.visualFrame(at:tick);frame.originalVisuals=visual
    if side {frame.playerX=visual.actorOffset.x;frame.playerY=visual.actorOffset.y;frame.opponentX=visual.targetOffset.x;frame.opponentY=visual.targetOffset.y}
    else {frame.opponentX=visual.actorOffset.x;frame.opponentY=visual.actorOffset.y;frame.playerX=visual.targetOffset.x;frame.playerY=visual.targetOffset.y}
    let renderer=ImageRenderer(content:HGSSBattleScene(frame:frame,sprite:{_ in nil},bundle:bundle).environment(\.hgssAssetBundle,bundle));renderer.scale=0.5
    let bitmap=NSBitmapImageRep(cgImage:renderer.cgImage!)
    let name="move-\(move)-v\(variant)-\(side ? "player":"opponent")-\(tick).png"
    try! bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(name))
    samples.append(["tick":tick,"file":name])
   }
  }
  manifest.append(["move":move,"playerActs":side,"variant":variant,"sourceScriptID":receipt.sourceScriptID,"duration":receipt.duration,"particleSeed":1,"renderedFrames":samples,"commandFrames":Dictionary(uniqueKeysWithValues:receipt.script.commandFrames.map{(String($0.key),$0.value)})])
  try! JSONSerialization.data(withJSONObject:manifest,options:[.sortedKeys]).write(to:root.appendingPathComponent("manifest.json"),options:.atomic)
  print("FULL",move,side,samples.count);fflush(stdout)
 }}
}
