import AppKit
@testable import PetPresentation
// Compile against a completed Debug PetPresentation build; see the frame-parity QA note.
precondition(CommandLine.arguments.count == 4, "Usage: probe TEST_BUNDLE OUTPUT_JSON VARIANT(0|1)")
let bundle = Bundle(path: CommandLine.arguments[1])!
precondition(!FileManager.default.fileExists(atPath: CommandLine.arguments[2]), "Preserve prior evidence: use a new output file")
let variant = Int(CommandLine.arguments[3])!
precondition([0, 1].contains(variant))
MainActor.assumeIsolated {
 var cases:[[String:Any]]=[]
 for move in [19,24,42,48,51,53,93,126,307,331,463] {for side in [true,false] {
  let r=HGSSOriginalMovePlayback.cached(moveID:move,actorIsPlayer:side,animationVariant:variant,bundle:bundle)!
  let frames=r.motion.frames.map{samples in samples.map{ s -> [String:Any] in
   let p=s.particle
   return ["slot":s.managerSlot,"generation":s.managerGeneration,"resource":s.emitter,"program":s.programIndex,"instance":s.instanceIndex,"child":p.isChild ? 1:0,"age":p.age,"life":p.life,
   "x":Int(p.position.x),"y":Int(p.position.y),"z":Int(p.position.z),"vx":Int(p.velocity.x),"vy":Int(p.velocity.y),"vz":Int(p.velocity.z),
   "scale":Int(p.scale*4096),"rotation":Int(p.rotation),"texture":p.texture,"color":p.color,
   "emitterX":Int(p.emitterPosition.x),"emitterY":Int(p.emitterPosition.y),"emitterZ":Int(p.emitterPosition.z)]
  }}
  cases.append(["variant":variant,"move":move,"actor":side ? 0:1,"duration":r.duration,"scriptDuration":r.script.duration,"commandFrames":Dictionary(uniqueKeysWithValues:r.script.commandFrames.map{(String($0.key),$0.value)}),"frames":frames,"randomStates":r.motion.randomStates,"bindings":r.script.emitters.map{["frame":$0.frame,"slot":$0.slot,"program":$0.resourceIndex] as [String:Any]}])
 }}
 try! JSONSerialization.data(withJSONObject:cases).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
 print(cases.map{($0["move"]!,$0["actor"]!,$0["duration"]!)})
}
