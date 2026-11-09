#!/usr/bin/env python3
"""Read-only original/app state comparison; hidden parent filtering follows source bit22."""
import json,csv,collections
from pathlib import Path
import argparse, hashlib
parser=argparse.ArgumentParser(description="Compare every captured particle-state tick without adaptive alignment; not pixel parity.")
parser.add_argument('--reference',type=Path,required=True)
parser.add_argument('--app',type=Path,required=True)
parser.add_argument('--catalog',type=Path,required=True)
parser.add_argument('--output',type=Path,required=True)
args=parser.parse_args()
root=args.reference
catalog=json.loads(args.catalog.read_text())
apps=json.loads(args.app.read_text())
manifest=json.loads((root/'manifest.json').read_text())
report=[]
manifest_cases={c['tag']:c for c in manifest['cases']}

fields=['resource','child','age','life','x','y','z','vx','vy','vz','scale','rotation','texture','color','emitterX','emitterY','emitterZ']
for app in apps:
 tag=f"move-{app['move']:03}-{app['actor']}-v{app.get('variant',0)}";p=root/(tag+'-particles.csv')
 if not p.exists():continue
 case=manifest_cases[tag]
 assert case['started'] and case['completed'], 'Original capture did not complete'
 assert hashlib.sha256(p.read_bytes()).hexdigest()==case['particleTraceSHA256']
 assert hashlib.sha256((root/(tag+'.csv')).read_bytes()).hexdigest()==case['traceSHA256']
 trace=list(csv.DictReader((root/(tag+'.csv')).open()));epoch=next(int(r['mainTick']) for r in trace if int(r['active']) and int(r['scriptWord'])>0);by={int(r['mainTick']):r for r in trace}
 frames=collections.defaultdict(list)
 for r in csv.DictReader(p.open()):frames[int(r['frame'])].append({k:int(v) for k,v in r.items()})
 cases=[];differences=collections.Counter();equal=0;particles=0;incomplete_queue_ticks=[]
 for tick in range(app['duration']+1):
  row=by.get(epoch+tick)
  if row is None:cases.append({'tick':tick,'gap':'native tick not captured'});continue
  queue_value=row.get('mainQueueRunning')
  queue_running=bool(int(queue_value)) if queue_value in ('0','1') else None
  if queue_running:incomplete_queue_ticks.append(tick)
  native=frames[int(row['frame'])]
  def drawn(r):
   if r['child']:return True
   bindings=[b for b in app['bindings'] if b['slot']==r['slot'] and b['frame']<=tick]
   assert bindings, 'Original live emitter has no app resource binding'
   program=max(enumerate(bindings),key=lambda x:(x[1]['frame'],x[0]))[1]['program']
   return not catalog['programs'][str(program)]['emitters'][r['resource']]['flags'] & (1<<22)
  native=[r for r in native if drawn(r)];current=app['frames'][tick] if tick<len(app['frames']) else []
  # Trace is parents-then-children; normalize only that draw-list interleave.
  current=sorted(enumerate(current),key=lambda x:(x[1]['slot'],x[1]['generation'],-x[1]['instance'],x[1]['child'],x[0]));current=[x for _,x in current]
  issues=[]
  if len(native)!=len(current):issues.append(['count',len(native),len(current)]);differences['count']+=1
  for index,(n,a) in enumerate(zip(native,current)):
   particles+=1
   ds=[(k,n[k],a[k]) for k in fields if n[k]!=(a[k]%65536 if k=='rotation' else a[k])]
   if ds:
    differences.update(k for k,_,_ in ds)
    if len(issues)<3:issues.append([index,ds])
  if issues:cases.append({'tick':tick,'issues':issues,'nativeQueueRunning':queue_running})
  else:equal+=1
 report.append(dict(move=app['move'],actor=app['actor'],variant=app.get('variant',0),epoch=epoch,comparedTicks=app['duration']+1,equalTicks=equal,comparedParticles=particles,fieldDifferences=dict(differences),mismatchTicks=cases,incompleteOriginalQueueTicks=incomplete_queue_ticks))
 print(app['move'],app['actor'],'equal',equal,'/',app['duration']+1,dict(differences),'first',cases[:1])
assert report, 'No matching captured contexts'
assert len(report)==len(manifest_cases), 'Some captured contexts lack app evidence'
assert not args.output.exists(), 'Preserve prior evidence: use a new output file'
args.output.parent.mkdir(parents=True,exist_ok=True)
args.output.write_text(json.dumps(dict(kind='17 observed particle fields, no display lag; not pixel parity',
 referenceROM=manifest['romSHA1'],referenceCore=manifest['coreSHA256'],
 appSHA256=hashlib.sha256(args.app.read_bytes()).hexdigest(),
 catalogSHA256=hashlib.sha256(args.catalog.read_bytes()).hexdigest(),cases=report),indent=2))
