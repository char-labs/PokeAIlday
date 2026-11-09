#!/usr/bin/env python3
"""Offline original battle-controller probes; never linked to the app.
Uses published fixture pointers; symbol/control address must match its pinned ELF.
"""
from pathlib import Path
import argparse
import subprocess,json,shutil,hashlib,csv
parser=argparse.ArgumentParser(description=__doc__)
for name in ['frontend','core','rom','base_state','output']:
 parser.add_argument('--'+name.replace('_','-'),type=Path,required=True)
parser.add_argument('--control',type=lambda x:int(x,0),required=True)
args=parser.parse_args()
assert 0x02000000 <= args.control < 0x02400000-0x78
for p in [args.frontend,args.core,args.rom,args.base_state]:assert p.is_file(),p
out=args.output;out.mkdir(parents=True,exist_ok=True)
assert not (out/'manifest.json').exists(), 'Preserve previous evidence; choose a new output directory'
shutil.copy2(args.base_state,out/'reference-base.state')
p=subprocess.Popen([str(args.frontend),str(args.core),str(args.rom),str(out)],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,bufsize=1)
log=(out/'frontend.log').open('w')
def read(prefix):
 while True:
  l=p.stdout.readline();assert l,'frontend ended';log.write(l);log.flush()
  if 'Undefined instruction' in l:raise RuntimeError(l)
  if l.startswith(prefix):return l
read('READY ')
def cmd(s):
 p.stdin.write(s+'\n');p.stdin.flush();return read('FRAME ')
def write(a,v,n=4):cmd(f'write {a:x} {v:x} {n}')
control=args.control
manifest={'kind':'original battle-controller outcome capture; scenario RAM setup only','romSHA1':hashlib.sha1(args.rom.read_bytes()).hexdigest(),'coreSHA256':hashlib.sha256(args.core.read_bytes()).hexdigest(),'baseStateSHA256':hashlib.sha256(args.base_state.read_bytes()).hexdigest(),'control':hex(control),'cases':[]}
for tag,pm,om,accuracy in [('miss-tackle',33,150,True),('immune-earthquake',150,89,False),('double-kick',24,150,False),('bullet-seed',331,150,False)]:
 cmd('load reference-base')
 # Resolve actual pointer fields from memory via a short peek response.
 def peek(a):
  p.stdin.write(f'peek {a:x} 0 4\n');p.stdin.flush();vals=[]
  while True:
   l=p.stdout.readline();log.write(l);log.flush()
   if l.startswith('VALUE '):v=int(l.split()[1],16)
   if l.startswith('FRAME '):return v
 player=peek(control+0x30);opponent=peek(control+0x34);mp=peek(control+0x38);mo=peek(control+0x3c)
 root=peek(control+0x60)
 # Only scenario moves and accuracy stages are changed; outcomes stay engine-owned.
 write(mp,pm,2);write(mo,om,2)
 if accuracy:write(player+0x1e,0,1);write(opponent+0x1f,12,1)
 cmd(f'save {tag}-setup');cmd('run 10 256 0 input');cmd('run 20 0 0 input');cmd('run 10 256 0 input');cmd('run 30 0 0 input');cmd('run 10 256 0 input')
 cmd(f'battle 2200 {root:x} {control:x} {tag}')
 rows=list(csv.DictReader((out/(tag+'.csv')).open()));changes=[];prev=None
 for r in rows:
  state=tuple(r[k] for k in ['move','attacker','moveStatus','multiRemaining','active','playerHP','opponentHP','playerPP'])
  if state!=prev:changes.append(r);prev=state
 case={'tag':tag,'playerMove':pm,'opponentMove':om,'accuracyStages':[-6,6] if accuracy else None,'playerBattleMon':hex(player),'opponentBattleMon':hex(opponent),'traceSHA256':hashlib.sha256((out/(tag+'.csv')).read_bytes()).hexdigest(),'transitions':changes}
 manifest['cases'].append(case);(out/'manifest.json').write_text(json.dumps(manifest,indent=2));print(tag,len(changes),flush=True)
p.stdin.write('quit\n');p.stdin.flush();p.wait(timeout=10);log.close()
