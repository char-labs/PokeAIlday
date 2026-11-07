import AVFoundation
import Foundation

/// Frame-driven playback of original SDAT sequences. The view owns lifetime and cancellation.
@MainActor final class HGSSMoveSoundPlayer {
    private struct Voice {
        let node: AVAudioPlayerNode
        let soundID: Int
        let cry: Bool
        let endFrame: Int?
    }
    private let bundle: Bundle
    private let catalog: HGSSMoveAudioCatalog?
    private let engine = AVAudioEngine()
    private var actions: [HGSSMoveSoundTimeline.Action] = []
    private var voices: [Voice] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var cursor = 0
    private var frame = 0
    private(set) var diagnostics: [String] = []
    private(set) var durationFrames = 0

    init(bundle: Bundle = .main) {
        self.bundle = bundle; catalog = HGSSMoveAudioCatalog.load(bundle:bundle)
    }
    func begin(playback: HGSSMoveScript.Playback, context: HGSSMoveScript.Context,
               actorDex: Int? = nil, targetDex: Int? = nil) {
        cancel()
        let timeline = HGSSMoveSoundTimeline.make(events:playback.sounds,context:context,actorDex:actorDex) { [catalog] id in
            catalog?.sounds[String(id)].map { Int(ceil($0.duration * 60)) }
        }
        actions = timeline.actions; diagnostics = timeline.diagnostics
        let waitsForCry = playback.sounds.contains { $0.opcode == 66 }
        let latest = actions.map { action -> Int in
            guard let id = action.soundID, action.kind == .play || (action.kind == .cry && waitsForCry) else { return action.frame }
            let clip = action.kind == .cry ? (action.cryMode == 0 ? catalog?.cries[String(id)] : catalog?.cryVariants?["\(id):\(action.cryMode)"]) : catalog?.sounds[String(id)]
            guard let clip else { return action.frame }
            let stop = actions.first { $0.kind == .stop && $0.soundID == id && $0.frame >= action.frame }?.frame
            return stop ?? (clip.loop ? playback.duration + 91 : action.frame + Int(ceil(clip.duration * 60)))
        }.max() ?? playback.duration
        //C9C0 waits for allSE after visual tasks, but gives up after90frames.
        durationFrames = playback.soundTimingResolved ? playback.duration : max(playback.duration,min(playback.duration + 91,latest))

        if catalog == nil { diagnostics.append("Original HGSS audio catalog unavailable") }
        advance(to:0)
    }
    func beginStatChange(increase: Bool, attackerIsPlayer: Bool) {
        var playback = HGSSMoveScript.Playback()
        playback.duration = 37
        playback.sounds = [.init(frame:0,opcode:22,arguments:[increase ? 2059 : 2058,-117])]
        var context = HGSSMoveScript.Context(); context.attackerIsPlayer = attackerIsPlayer; context.targetIsActor = true
        begin(playback:playback,context:context)
    }
    func advance(to nextFrame: Int) {
        frame = max(frame,nextFrame)
        while cursor < actions.count && actions[cursor].frame <= frame {
            let action = actions[cursor]; cursor += 1
            switch action.kind {
            case .play, .cry: play(action)
            case .pan:
                for voice in voices where !voice.cry { voice.node.pan = pan(action.pan ?? 0) }
            case .stop:
                removeVoices { !$0.cry && $0.soundID == action.soundID }
            }
        }
        removeVoices { $0.endFrame.map { $0 <= frame } ?? false }
    }
    func cancel() {
        for voice in voices { voice.node.stop(); engine.detach(voice.node) }
        voices = []; actions = []; cursor = 0; frame = 0; durationFrames = 0
        engine.stop()
    }
    private func pan(_ value: Int) -> Float {
        let clamped = min(63,max(-64,value))
        return Float(clamped) / (clamped < 0 ? 64 : 63)
    }
    private func removeVoices(where predicate: (Voice) -> Bool) {
        var kept: [Voice] = []
        for voice in voices {
            if predicate(voice) { voice.node.stop(); engine.detach(voice.node) }
            else { kept.append(voice) }
        }
        voices = kept
    }
    private func play(_ action: HGSSMoveSoundTimeline.Action) {
        guard let id = action.soundID else { return }
        let cry = action.kind == .cry
        let clip = cry ? (action.cryMode == 0 ? catalog?.cries[String(id)] : catalog?.cryVariants?["\(id):\(action.cryMode)"]) : catalog?.sounds[String(id)]
        guard let clip, let url = HGSSMoveAudioCatalog.url(file:clip.file,bundle:bundle) else {
            diagnostics.append("Original \(cry ? "cry" : "sound")\(id) unavailable"); return
        }
        do {
            let buffer: AVAudioPCMBuffer
            if let cached = buffers[clip.file] { buffer = cached }
            else {
                let file = try AVAudioFile(forReading:url)
                guard let loaded = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length)) else { return }
                try file.read(into:loaded)
                if buffers.count >= 32 { buffers.removeAll() }
                buffers[clip.file] = loaded; buffer = loaded
            }
            if cry { removeVoices { $0.cry } }
            let node = AVAudioPlayerNode(); engine.attach(node)
            engine.connect(node,to:engine.mainMixerNode,format:buffer.format)
            node.pan = action.pan.map { pan(cry && (action.cryMode == 4 || action.cryMode == 9) ? $0 / 2 : $0) } ?? 0
            node.volume = clip.volumeBaked == true ? 1 : Float(min(127,max(0,action.volume))) / 127
            if !engine.isRunning { try engine.start() }
            if clip.loop, let start = clip.loopStart, let end = clip.loopEnd,
               let loop = range(buffer,start:start,end:end) {
                if start > 0, let intro = range(buffer,start:0,end:start) { node.scheduleBuffer(intro) }
                node.scheduleBuffer(loop,at:nil,options:.loops,completionHandler:nil)
            } else { node.scheduleBuffer(buffer) }
            node.play()
            voices.append(Voice(node:node,soundID:id,cry:cry,
                endFrame:clip.loop ? nil : action.frame + Int(ceil(clip.duration * 60))))
        } catch { diagnostics.append("Original sound\(id) playback failed: \(error.localizedDescription)") }
    }
    private func range(_ source: AVAudioPCMBuffer, start: Int, end: Int) -> AVAudioPCMBuffer? {
        guard start >= 0, start < end, end <= source.frameLength,
              let result = AVAudioPCMBuffer(pcmFormat:source.format,frameCapacity:AVAudioFrameCount(end - start)),
              let src = source.floatChannelData, let dst = result.floatChannelData else { return nil }
        result.frameLength = AVAudioFrameCount(end - start)
        for channel in 0..<Int(source.format.channelCount) {
            dst[channel].update(from:src[channel].advanced(by:start),count:end - start)
        }
        return result
    }
}
