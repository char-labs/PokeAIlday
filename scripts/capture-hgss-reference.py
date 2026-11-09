#!/usr/bin/env python3
"""Capture original renderer commands in a fresh, instrumented HGSS battle fixture.

This is offline QA tooling, never an app runtime or a combat-outcome verifier.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess


def selected_moves(value):
    moves = []
    for part in value.split(','):
        limits = [int(x) for x in part.split('-')]
        if len(limits) == 1:
            moves.append(limits[0])
        elif len(limits) == 2 and limits[0] <= limits[1]:
            moves.extend(range(limits[0], limits[1] + 1))
        else:
            raise argparse.ArgumentTypeError('Expected move IDs or inclusive ranges')
    if not moves or any(not 1 <= move <= 467 for move in moves):
        raise argparse.ArgumentTypeError('Move IDs must be1…467')
    return sorted(set(moves))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ['frontend', 'core', 'rom', 'scripts']:
        parser.add_argument('--' + name, required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--control', required=True, type=lambda s: int(s, 0))
    parser.add_argument('--moves', type=selected_moves, default=list(range(1, 468)))
    parser.add_argument('--side', choices=['both', 'player', 'opponent'], default='both')
    parser.add_argument('--variant', type=int, choices=[0, 1], default=0)
    parser.add_argument('--max-frames', type=int, default=1600)
    parser.add_argument('--tail-frames', type=int, default=4)
    parser.add_argument('--particle-seed-address', type=lambda s: int(s, 0))
    parser.add_argument('--particle-seed', type=lambda s: int(s, 0))
    args = parser.parse_args()
    assert (args.particle_seed_address is None) == (args.particle_seed is None)
    if args.particle_seed is not None:
        assert 0 <= args.particle_seed <= 0xffffffff and 0x02000000 <= args.particle_seed_address < 0x02400000 - 4
    assert 8 <= args.max_frames <= 10000 and 0x02000000 <= args.control < 0x02400000 - 0x78
    assert 1 <= args.tail_frames <= 500
    for path in [args.frontend, args.core, args.rom, args.scripts]:
        assert path.is_file(), path
    args.output.mkdir(parents=True, exist_ok=True)
    manifest_path = args.output / 'manifest.json'
    assert not manifest_path.exists(), 'Use a new output directory; preserve previous evidence'
    scripts = json.loads(args.scripts.read_text())['scripts']
    manifest = dict(kind='instrumented-original-renderer-command; not combat outcome evidence',
                    romSHA1=hashlib.sha1(args.rom.read_bytes()).hexdigest(),
                    coreSHA256=hashlib.sha256(args.core.read_bytes()).hexdigest(),
                    fixtureControl=hex(args.control), cpu=os.environ.get('HGSS_REFERENCE_CPU', 'interpreter'),
                    player=dict(species=6, level=42, personality=255, gender='male'),
                    opponent=dict(species=3, level=100, personality=255, gender='male'), cases=[])
    manifest['frontendSHA256'] = hashlib.sha256(args.frontend.read_bytes()).hexdigest()
    env = os.environ.copy()
    if args.particle_seed_address is not None:
        env['HGSS_REFERENCE_PARTICLE_RNG'] = hex(args.particle_seed_address)
    manifest['observation'] = {key: env[key] for key in [
        'HGSS_REFERENCE_PARTICLE_TRACE', 'HGSS_REFERENCE_BACKGROUND_TRACE',
        'HGSS_REFERENCE_MAIN_QUEUE_POINTER', 'HGSS_REFERENCE_SOUND_COUNTS',
        'HGSS_REFERENCE_PARTICLE_RNG'] if key in env}
    if args.particle_seed is not None:
        manifest['particleSeedSetup'] = dict(address=hex(args.particle_seed_address), value=args.particle_seed, scope='SPL presentation RNG only; symbol must match fixture ELF')
    with (args.output / 'frontend.log').open('w') as log:
        process = subprocess.Popen([str(args.frontend.resolve()), str(args.core.resolve()), str(args.rom.resolve()), str(args.output.resolve())],
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, env=env)
        def read_until(prefix):
            lines = []
            while True:
                line = process.stdout.readline()
                if not line:
                    raise RuntimeError('Frontend ended before completion: ' + ''.join(lines[-8:]))
                log.write(line); log.flush(); lines.append(line)
                if 'Undefined instruction' in line:
                    raise RuntimeError(line.strip())
                if line.startswith(prefix):
                    return lines
        def command(value):
            process.stdin.write(value + '\n'); process.stdin.flush()
            return read_until('FRAME ')
        def write(offset, value):
            command(f'write {args.control + offset:x} {value:x} 4')
        def peek(offset):
            lines = command(f'peek {args.control + offset:x} 0 4')
            return int(next(line.split()[1] for line in lines if line.startswith('VALUE ')), 16)
        def persist():
            manifest_path.write_text(json.dumps(manifest, indent=2) + '\n')
        try:
            manifest['frontend'] = read_until('READY ')[-1].strip()
            command('run 420 0 0 boot')
            assert peek(0) == 0x48524731 and peek(4) == 1, 'Fixture did not reach ready state'
            write(8, 1); command('run 900 0 0 battle')
            assert peek(0x28) == 9, 'Original battle main is not ready'
            root = peek(0x60); manifest['animationRoot'] = hex(root)
            command('shot baseline'); command('save reference-base'); persist()
            actors = [0, 1] if args.side == 'both' else [0 if args.side == 'player' else 1]
            for move in args.moves:
                for actor in actors:
                    tag = f'move-{move:03}-{actor}-v{args.variant}'
                    command('load reference-base')
                    if args.particle_seed is not None:
                        command(f'write {args.particle_seed_address:x} {args.particle_seed:x} 4')
                    write(0x68, move); write(0x6c, actor); write(0x70, args.variant)
                    target_self = scripts[str(move)].get('targetRange') in [16, 32]
                    write(0x74, int(target_self)); write(8, 2)
                    lines = command(f'capture {args.max_frames} {root:x} {args.control:x} {args.tail_frames} {tag}')
                    result = next(line.strip() for line in lines if line.startswith('CAPTURE '))
                    values = {key: int(value) for key, value in re.findall(r'(started|completed|images)=(\d+)', result)}
                    record = dict(move=move, actor=actor, variant=args.variant, targetSelf=target_self, tag=tag, postEndFrames=args.tail_frames, **values)
                    trace = args.output / (tag + '.csv')
                    record['traceSHA256'] = hashlib.sha256(trace.read_bytes()).hexdigest()
                    particle_trace = args.output / (tag + '-particles.csv')
                    if particle_trace.exists():
                        record['particleTraceSHA256'] = hashlib.sha256(particle_trace.read_bytes()).hexdigest()
                    background_trace = args.output / (tag + '-background.csv')
                    if background_trace.exists():
                        record['backgroundTraceSHA256'] = hashlib.sha256(background_trace.read_bytes()).hexdigest()
                    frames = sorted(args.output.glob(tag + '-??????????.png'))
                    assert len(frames) == values['images'], 'Capture count differs from frame files'
                    digest = hashlib.sha256()
                    for frame in frames:
                        digest.update(frame.name.encode())
                        digest.update(hashlib.sha256(frame.read_bytes()).digest())
                    record['frameSetSHA256'] = digest.hexdigest()
                    manifest['cases'].append(record); persist()
                    print(json.dumps(record), flush=True)
        finally:
            if process.poll() is None:
                process.stdin.write('quit\n'); process.stdin.flush()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.terminate(); process.wait(timeout=10)
            manifest['frontendExit'] = process.returncode
            persist()
        assert all(case['started'] and case['completed'] for case in manifest['cases']), 'Incomplete cases recorded in manifest'


if __name__ == '__main__':
    main()
