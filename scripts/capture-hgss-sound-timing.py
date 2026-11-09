#!/usr/bin/env python3
"""Measure pinned original NNS SE-player active spans with RAM-only [22,id,117,4] probes.
No PCM files, ROM modifications, runtime app logging, or original-move parity claim.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ['frontend', 'core', 'rom', 'timing', 'output']:
        parser.add_argument('--' + name, type=Path, required=True)
    for name in ['control', 'sound-count-address']:
        parser.add_argument('--' + name, type=lambda x: int(x, 0), required=True)
    parser.add_argument('--ids', help='Optional comma-separated subset of catalog sound IDs')
    args = parser.parse_args()
    timing = json.loads(args.timing.read_text())
    ids = sorted(int(x) for x in args.ids.split(',')) if args.ids else sorted(int(k) for k, v in timing['soundFrames'].items() if v >= 0)
    assert ids and all(str(i) in timing['soundFrames'] and timing['soundFrames'][str(i)] >= 0 for i in ids)
    assert not args.output.exists(), 'Use a new output directory; preserve prior evidence'
    args.output.mkdir(parents=True)
    manifest = dict(kind='original NNS player3..6 active timing; adapted RAM script, not move capture',
        romSHA1=hashlib.sha1(args.rom.read_bytes()).hexdigest(),
        coreSHA256=hashlib.sha256(args.core.read_bytes()).hexdigest(),
        frontendSHA256=hashlib.sha256(args.frontend.read_bytes()).hexdigest(),
        playerCountAddress=hex(args.sound_count_address), playerStride=36,
        retainedPrefixWords=37, scriptWords=[22, 'soundID', 117, 4], cases=[])
    env = dict(os.environ, HGSS_REFERENCE_SOUND_COUNTS=hex(args.sound_count_address))
    with (args.output / 'frontend.log').open('w') as log:
        process = subprocess.Popen([str(args.frontend), str(args.core), str(args.rom), str(args.output)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1, env=env)
        def read_until(prefix):
            lines = []
            while True:
                line = process.stdout.readline()
                if not line: raise RuntimeError('Frontend ended: ' + ''.join(lines[-6:]))
                log.write(line); log.flush(); lines.append(line)
                if 'Undefined instruction' in line: raise RuntimeError(line.strip())
                if line.startswith(prefix): return lines
        def command(value):
            process.stdin.write(value + '\n'); process.stdin.flush()
            return read_until('FRAME ')
        def peek(address):
            lines = command(f'peek {address:x} 0 4')
            return int(next(x.split()[1] for x in lines if x.startswith('VALUE ')), 16)
        def write(offset, value): command(f'write {args.control + offset:x} {value:x} 4')
        try:
            read_until('READY ')
            command('run 420 0 0 boot')
            assert peek(args.control) == 0x48524731 and peek(args.control + 4) == 1
            write(8, 1); command('run 900 0 0 battle')
            assert peek(args.control + 0x28) == 9
            root = peek(args.control + 0x60)
            assert all(peek(args.sound_count_address + i * 36) & 65535 == 0 for i in range(3, 7))
            command('save reference-base')
            for identifier in ids:
                command('load reference-base')
                write(0x68, 1); write(0x6c, 0); write(0x70, 0); write(0x74, 0); write(8, 2)
                tag = f'sound-{identifier:04}'
                lines = command(f'soundprobe 1800 {root:x} {args.control:x} {identifier} {tag}')
                receipt = next(x for x in lines if x.startswith('CAPTURE '))
                values = {k: int(v) for k, v in re.findall(r'(\w+)=(\d+)', receipt)}
                record = dict(id=identifier, **values,
                    traceSHA256=hashlib.sha256((args.output / (tag + '.csv')).read_bytes()).hexdigest())
                if values['completed'] and values['soundStarted']:
                    record['activeMainTicks'] = values['endTick'] - values['startTick']
                    record['activeDisplayFrames'] = values['endFrame'] - values['startFrame']
                manifest['cases'].append(record)
                (args.output / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
                print(json.dumps(record), flush=True)
        finally:
            if process.poll() is None:
                process.stdin.write('quit\n'); process.stdin.flush()
                process.communicate(timeout=30)
            assert process.returncode == 0, process.returncode
    assert all(c['completed'] and c['soundStarted'] and c['patched'] for c in manifest['cases']), 'Incomplete native timing probes retained for diagnosis'


if __name__ == '__main__':
    main()
