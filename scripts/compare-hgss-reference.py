#!/usr/bin/env python3
"""Compare original renderer captures with app samples using logical main-loop ticks.

Reports measurements and missing evidence; it does not certify visual parity.
Run with uv --with pillow. HUD/dialogue are excluded from pixel measurements.
"""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import sys
from PIL import Image, ImageChops, ImageDraw, ImageStat


def stage_mask():
    mask = Image.new('L', (256, 144), 255)
    draw = ImageDraw.Draw(mask)
    draw.rectangle((0, 0, 128, 53), fill=0)
    draw.rectangle((128, 80, 255, 143), fill=0)
    return mask


def measure(original, app):
    a = original.convert('RGB').crop((0, 0, 256, 144))
    b = app.convert('RGB').crop((0, 0, 256, 144))
    assert original.size == (256, 384) and app.size == (256, 192)
    mask = stage_mask()
    diff = ImageChops.difference(a, b)
    channels = diff.split()
    maximum = ImageChops.lighter(ImageChops.lighter(channels[0], channels[1]), channels[2])
    mismatch = ImageChops.multiply(maximum.point(lambda v: 255 if v > 2 else 0), mask)
    stats = ImageStat.Stat(diff, mask=mask)
    return dict(comparedPixels=mask.histogram()[255], pixelsBeyondTwoUnits=mismatch.histogram()[255],
                meanAbsoluteChannelDifference=sum(stats.mean) / 3,
                rmsChannelDifference=(sum(x * x for x in stats.rms) / 3) ** 0.5)


def align(rows):
    active = [row for row in rows if int(row['active'])]
    started = next((row for row in active if int(row['scriptWord']) > 0), None)
    by_tick = {}
    # The last displayed frame of a main-loop tick avoids mid-callback resource loads.
    for row in rows:
        by_tick[int(row['mainTick'])] = row
    return (int(started['mainTick']) if started else None), by_tick


def self_test():
    a = Image.new('RGB', (256, 384), (10, 20, 30))
    b = Image.new('RGB', (256, 192), (10, 20, 30))
    assert measure(a, b)['pixelsBeyondTwoUnits'] == 0
    b.putpixel((8, 8), (255, 0, 0))  # Masked HUD must not affect measurements.
    b.putpixel((120, 53), (255, 0, 0))  # App foe HUD extends below the original one.
    b.putpixel((200, 88), (255, 0, 0))  # Original player HUD starts above the app one.
    b.putpixel((132, 60), (10, 23, 30))
    assert measure(a, b)['pixelsBeyondTwoUnits'] == 1
    rows = [dict(mainTick='10', active='1', scriptWord='0', frame='100'),
            dict(mainTick='11', active='1', scriptWord='8', frame='102'),
            dict(mainTick='12', active='1', scriptWord='8', frame='104'),
            dict(mainTick='12', active='1', scriptWord='8', frame='105')]
    epoch, grouped = align(rows)
    assert epoch == 11 and grouped[12]['frame'] == '105' and grouped.get(13) is None
    assert align([dict(mainTick='10', active='1', scriptWord='0', frame='100'), dict(mainTick='11', active='0', scriptWord='-1', frame='102')])[0] is None
    print('Reference alignment/mask measurement self-test PASS')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference', type=Path, required=True)
    parser.add_argument('--app', type=Path, required=True, help='App manifest.json and PNG directory')
    parser.add_argument('--scripts', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--main-tick-lag', type=int, choices=range(0, 5), default=1, help='Explicit display alignment hypothesis; never an automatic parity pass')
    args = parser.parse_args()
    reference = json.loads((args.reference / 'manifest.json').read_text())
    app_manifest = json.loads((args.app / 'manifest.json').read_text())
    apps = {(x['move'], 0 if x['playerActs'] else 1, x['variant']): x for x in app_manifest}
    scripts = json.loads(args.scripts.read_text())['scripts']
    args.output.mkdir(parents=True, exist_ok=True)
    report = dict(kind='logical-tick-aligned pixel measurements; not parity certification',
                  referenceROM=reference['romSHA1'], referenceCore=reference['coreSHA256'],
                  appManifestSHA256=hashlib.sha256((args.app / 'manifest.json').read_bytes()).hexdigest(),
                  imageMainTickLag=args.main_tick_lag, mask='256x144 excluding fixed union of native/app HUD rectangles(0,0,128,53) and(128,80,255,143)', cases=[])
    for case in reference['cases']:
        key = (case['move'], case['actor'], case['variant'])
        record = dict(move=key[0], actor=key[1], variant=key[2],
                      referenceCompleted=bool(case['started'] and case['completed']), samples=[])
        app = apps.get(key)
        if not app:
            record['gap'] = 'app sample missing'; report['cases'].append(record); continue
        rows = list(csv.DictReader((args.reference / (case['tag'] + '.csv')).open()))
        epoch, by_tick = align(rows)
        record['referenceEpochMainTick'] = epoch
        record['sourceScriptID'] = app.get('sourceScriptID', key[0])
        words = scripts[str(record['sourceScriptID'])]['words']
        mismatches = sorted({int(row['scriptWord']) for row in rows if int(row['active']) and
                             (not 0 <= int(row['scriptWord']) < len(words) or words[int(row['scriptWord'])] != int(row['opcode']))})
        record['scriptOpcodeMismatchOffsets'] = mismatches
        record['appDurationTicks'] = app['duration']
        static_script = words == [4]
        if static_script:
            record['sampleMode'] = 'static no-animation script; observed post-end image'
        if (epoch is None and not static_script) or mismatches:
            record['gap'] = 'no script epoch' if epoch is None else 'original script differs in this context'
            report['cases'].append(record); continue
        for sample in app['renderedFrames']:
            tick = sample['tick']; wanted = epoch + tick + args.main_tick_lag if epoch is not None else None
            row = rows[-1] if static_script else by_tick.get(wanted)
            data = dict(appTick=tick, referenceMainTick=wanted, appFile=sample['file'])
            if row is None:
                data['gap'] = 'native capture ended before app sample'
            else:
                name = f"{case['tag']}-{int(row['frame']):010}.png"
                original_path, app_path = args.reference / name, args.app / sample['file']
                if not original_path.exists():
                    data['gap'] = 'native frame missing'
                else:
                    with Image.open(original_path) as original, Image.open(app_path) as current:
                        data.update(measure(original, current))
                    data.update(referenceFile=name, referenceDisplayFrame=int(row['frame']),
                                referenceScriptWord=int(row['scriptWord']))
            record['samples'].append(data)
        report['cases'].append(record)
    samples = [x for c in report['cases'] for x in c['samples'] if 'rmsChannelDifference' in x]
    report['summary'] = dict(referenceCases=len(reference['cases']), completedReferenceCases=sum(c['referenceCompleted'] for c in report['cases']),
                             measuredSamples=len(samples), casesWithGaps=sum(bool(c.get('gap')) or any(s.get('gap') for s in c['samples']) for c in report['cases']))
    (args.output / 'comparison.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report['summary']))


if __name__ == '__main__':
    if sys.argv[1:] == ['--self-test']:
        self_test()
    else:
        main()
