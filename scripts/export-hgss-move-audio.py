#!/usr/bin/env python3
"""Render script-referenced original HGSS SSEQ effects and Kanto cries to PCM WAV.
Requires a pinned DualRip checkout and its numpy/ndspy dependencies. No MIDI
soundfont substitution, bank guessing, normalization, or invented silent clips.
"""
import argparse
from concurrent.futures import ProcessPoolExecutor
import hashlib
import inspect
import importlib.metadata
import json
import math
import os
from pathlib import Path
import struct
import subprocess
import sys
import textwrap

PIN = 'e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
RENDERER_PIN = 'f69e23c63a7d0985a474d0cbaeb2b364174748ac'
ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'build/hgss-original-animations'
RATE = 32768
SOUND_OPS = {5,22,24,25,26,35,36,44}


def archive(data):
    assert data[:4] == b'NARC'
    position = struct.unpack_from('<H',data,12)[0]
    table, image = [], b''
    for _ in range(struct.unpack_from('<H',data,14)[0]):
        kind, size = struct.unpack_from('<4sI',data,position)
        if kind == b'BTAF':
            table = [struct.unpack_from('<II',data,position+12+i*8) for i in range(struct.unpack_from('<H',data,position+8)[0])]
        if kind == b'GMIF': image = data[position+8:position+size]
        position += size
    return [image[a:b] for a,b in table]


def initialize(renderer, sdat, output):
    global SDAT, OUT, RAW_SDAT, PITCH
    sys.path.insert(0,renderer)
    from dualrip.formats.sdat import SdatFile
    from dualrip.engine.sdat import sequencer
    from dualrip.engine.sdat.channel import Channel
    # Upstream otherwise silently skips unsupported known commands or ends a
    # track on unknown commands. Strict export rejects that entire sound.
    source = textwrap.dedent(inspect.getsource(sequencer.Track.run))
    marker = 'nb = sseq_command_byte_count(cmd)'
    assert source.count(marker) == 1
    source = source.replace(marker,"if cmd != 0xFE: raise RuntimeError(f'Unsupported SSEQ opcode0x{cmd:02x} at0x{self.pos - 1:x}')\n            " + marker)
    namespace = dict(sequencer.__dict__)
    exec(compile(source,'<strict-original-SSEQ>','exec'),namespace)
    sequencer.Track.run = namespace['run']
    original_tune = Channel.update_tune
    PITCH = 0
    def tune(channel, track):
        original_tune(channel, track)
        channel.extTune += PITCH
    Channel.update_tune = tune
    SDAT, OUT, RAW_SDAT = SdatFile(sdat), Path(output), Path(sdat).read_bytes()


def render(job):
    global PITCH
    kind, identifier = job[:2]
    mode = job[2] if len(job) > 2 else 0
    volume = job[3] if len(job) > 3 else 127
    PITCH = 0
    from dualrip.engine.sdat.render import render_entry
    from dualrip.export import write_wav
    try:
        seq = SDAT.sequence(2 if kind in ('cry','cryVariant') else identifier)
        entry = seq.entries[0]
        bank_id = identifier if kind in ('cry','cryVariant') else entry.bank_id
        bank, waves = SDAT.bank(bank_id) # Null/missing banks are errors; no auto substitution.
        refusals = {}
        if kind == 'cryVariant':
            samples = render_cry_variant(identifier,mode,volume,seq,entry,bank,waves,refusals)
            looped, marks = False, None
        else:
            samples, looped, marks = render_entry(seq.blob,entry.offset,bank,waves,entry.volume,RATE,
                player_prio=entry.cpr or 0,loop_passes=2,refusals=refusals)
        unsupported = {k:v for k,v in refusals.items() if k != 'no free channel'}
        if unsupported: raise ValueError(f'Unrendered notes: {unsupported}')
        if len(samples) == 0 or not samples.any(): raise ValueError('Original sequence rendered empty; no silent fallback written')
        name = f'cry-{identifier:04d}-mode-{mode}.wav' if kind == 'cryVariant' else f'{kind}-{identifier:04d}.wav'
        write_wav(str(OUT / name),samples,RATE,loop=marks)
        return dict(kind=kind,id=identifier,mode=mode,volumeBaked=kind == 'cryVariant',name=seq.name,file=name,sampleRate=RATE,sampleCount=len(samples),
            duration=len(samples)/RATE,bankID=bank_id,loop=bool(looped),loopStart=marks[0] if marks else None,
            loopEnd=marks[1] if marks else None,refusedChannels=refusals.get('no free channel',0),
            sha256=hashlib.sha256((OUT/name).read_bytes()).hexdigest())
    except Exception as error:
        return dict(kind=kind,id=identifier,mode=mode,error=str(error))


def raw_wave_archive(dex):
    # SDAT INFO wave-archive record3 -> original FAT file bytes. Wave-out
    # intentionally reads the whole archive as signedPCM8, including headers.
    info, fat = struct.unpack_from('<I',RAW_SDAT,0x18)[0], struct.unpack_from('<I',RAW_SDAT,0x20)[0]
    table = info + struct.unpack_from('<I',RAW_SDAT,info + 20)[0]
    record = info + struct.unpack_from('<I',RAW_SDAT,table + 4 + dex * 4)[0]
    file_id = struct.unpack_from('<H',RAW_SDAT,record)[0]
    start, length = struct.unpack_from('<II',RAW_SDAT,fat + 12 + file_id * 16)
    return RAW_SDAT[start:start + length]


def render_cry_variant(dex,mode,volume,seq,entry,bank,waves,refusals):
    global PITCH
    import numpy as np
    from dualrip.engine.sdat.render import render_entry
    if mode in (4,9):
        raw = raw_wave_archive(dex)
        if mode == 4: raw = raw[::-1] # Shared wave-out buffer is reversed for channel15.
        wave = np.frombuffer(raw,dtype=np.int8).astype(np.int32) << 8
        speed = 0x8600 if mode == 4 else 0x6800
        frequency = 0x3443 * speed / 32768
        count = int(len(wave) * RATE / frequency)
        indices = np.minimum(len(wave)-1,(np.arange(count) * frequency / RATE).astype(np.int64))
        gain = volume / 127 + (max(1,volume - 30) / 127 if mode == 4 else 0)
        mono = np.clip(wave[indices] * gain,-32768,32767).astype(np.int16)
        output = np.column_stack((mono,mono))
        deadline = 15 if mode == 4 else 13
        return output[:int(deadline * RATE / 60)]
    pitch = {3:192,6:44,7:-128,8:60,10:-44}[mode]
    PITCH = pitch
    output,_,_ = render_entry(seq.blob,entry.offset,bank,waves,volume,RATE,player_prio=entry.cpr or 0,refusals=refusals)
    if mode in (3,6):
        PITCH = 16 if mode == 3 else -64
        second,_,_ = render_entry(seq.blob,entry.offset,bank,waves,max(1,volume - 30),RATE,player_prio=entry.cpr or 0,refusals=refusals)
        mixed = np.zeros((max(len(output),len(second)),2),dtype=np.int32)
        mixed[:len(output)] += output.astype(np.int32)
        mixed[:len(second)] += second.astype(np.int32)
        output = np.clip(mixed,-32768,32767).astype(np.int16)
    deadline = {3:30,7:11,8:60,10:100}.get(mode)
    if deadline:
        output = output[:int(deadline * RATE / 60)]
        #06884 starts the source ten-frame handle-volume fade when its
        #remaining counter reaches10, then stops both handles atzero.
        samples = np.arange(len(output),dtype=np.float64) / RATE * 60
        fade = np.minimum(1,np.maximum(0,(deadline - samples) / 10))
        output = (output.astype(np.float64) * fade[:,None]).astype(np.int16)
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-dir',type=Path,required=True)
    parser.add_argument('--renderer-dir',type=Path,required=True)
    parser.add_argument('--output',type=Path,default=ROOT/'build/hgss-deferred-audio')
    parser.add_argument('--workers',type=int,default=min(4,os.cpu_count() or 1))
    args = parser.parse_args()
    commit = subprocess.check_output(['git','-C',str(args.renderer_dir),'rev-parse','HEAD'],text=True).strip()
    assert commit == RENDERER_PIN, 'Renderer revision mismatch'
    subprocess.run(['git','-C',str(args.renderer_dir),'diff','--quiet','HEAD','--','dualrip/engine/sdat','dualrip/formats/sdat'],check=True)
    args.output.mkdir(parents=True,exist_ok=True)
    CACHE.mkdir(parents=True,exist_ok=True)
    sdat = subprocess.check_output(['git','-C',str(args.source_dir),'show',f'{PIN}:files/data/sound/gs_sound_data.sdat'])
    sdat_path = CACHE/'gs-sound-original.sdat'; sdat_path.write_bytes(sdat)
    sys.path.insert(0,str(ROOT/'scripts'))
    from hgss_move_script import decode
    ids = {2058,2059}
    for name in ['move-scripts.narc','common-scripts-61.narc']:
        for member in archive((CACHE/name).read_bytes()):
            for command in decode(member)['commands']:
                if command['opcode'] in SOUND_OPS: ids.add(command['arguments'][0] & 65535)
    jobs = [('sound',identifier) for identifier in sorted(ids)] + [('cry',dex) for dex in range(1,152)]
    jobs += [('cryVariant',dex,mode,volume) for dex in range(1,152) for mode,volume in [(3,127),(4,100),(6,127),(7,100),(8,127),(9,100),(10,127)]]
    results = []
    with ProcessPoolExecutor(max_workers=args.workers,initializer=initialize,
        initargs=(str(args.renderer_dir.resolve()),str(sdat_path.resolve()),str(args.output.resolve()))) as pool:
        for index,result in enumerate(pool.map(render,jobs),1):
            results.append(result)
            if index % 25 == 0 or 'error' in result: print(index,len(jobs),result.get('error','rendered'),flush=True)
    failures = [r for r in results if 'error' in r]
    definition = dict(sourceRepository='https://github.com/pret/pokeheartgold',sourceCommit=PIN,
        sourcePath='files/data/sound/gs_sound_data.sdat',sourceSHA256=hashlib.sha256(sdat).hexdigest(),
        rendererRepository='https://github.com/TetraSsky/DualRip',rendererCommit=RENDERER_PIN,rendererLicense='MIT',
        rendererLicenseText=(args.renderer_dir/'LICENSE').read_text(),sampleRate=RATE,
        rendererRNGSeed='0x12345678', runtimeDependencies={name:importlib.metadata.version(name) for name in ['numpy','ndspy','pyctr']},
        limitations=['DS sequencer/channel synthesis, not a hardware recording or bit-exact console mixer.',
            'Per-sequence WAVs do not reproduce cross-sequence16-channel priority arbitration.',
            'SSEQ procedural random choices use the renderer fixed0x12345678 driver seed rather than a live console RNG.',
            'FE track-allocation hints are skipped; actual opened tracks drive the sequencer.',
            'Cry wave-out4 renders after both commands share the reversed buffer; ARM7 subframe DMA races are not emulated.',
            'Cry timed handle-volume fade is rendered on the original ten-frame clock as a linear gain ramp.',
            'Live AVAudioEngine stereo balance approximates NNS track-pan changes on pre-rendered multi-track audio.',
            'Strict rendering rejects unsupported commands, unavailable bank/wave data, and empty output.'],
        sounds={str(r['id']):r for r in results if r['kind']=='sound' and 'error' not in r},
        cries={str(r['id']):r for r in results if r['kind']=='cry' and 'error' not in r},
        cryVariants={f"{r['id']}:{r['mode']}":r for r in results if r['kind']=='cryVariant' and 'error' not in r},diagnostics=failures)
    (args.output/'HGSSMoveAudio.json').write_text(json.dumps(definition,ensure_ascii=False,indent=2)+'\n')
    timing = {'sourceCommit': PIN}
    for clips, frames in [('sounds','soundFrames'),('cries','cryFrames'),('cryVariants','cryVariantFrames')]:
        timing[frames] = {key: -1 if clip['loop'] else math.ceil(clip['duration'] * 60)
                          for key, clip in definition[clips].items()}
    measured = json.loads(Path(__file__).with_name('hgss-measured-move-timing.json').read_text())
    for frames in ('soundFrames', 'cryFrames', 'cryVariantFrames'):
        timing[frames].update(measured[frames])
    timing['soundPlayers'] = measured['soundPlayers']
    (ROOT/'apps/macos/Projects/App/Resources/HGSSMoveTiming.json').write_text(json.dumps(timing,separators=(',',':'))+'\n')
    print(f'Rendered {len(results)-len(failures)}/{len(results)}; failures {len(failures)}',flush=True)
    if failures: raise SystemExit(1)


if __name__ == '__main__': main()
