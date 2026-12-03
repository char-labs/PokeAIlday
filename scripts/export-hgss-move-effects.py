#!/usr/bin/env python3
"""Export script-verified HGSS move/SPA links and original RGBA textures.
This exports particle assets, not the complete Nitro battle animation VM.
"""
import hashlib,json,struct,zlib
from pathlib import Path
from urllib.request import urlopen
from hgss_move_script import decode
PIN='e1d5a4606640e31c44d36714ad0b5cdd9c8763fd'
ROOT=Path('build/hgss-original-animations')
OUT=Path('apps/macos/Projects/App/Resources/HGSSMoveEffects')

def archive(data):
    pos=16; table=[]; image=b''
    for _ in range(struct.unpack_from('<H',data,14)[0]):
        kind,size=struct.unpack_from('<4sI',data,pos)
        if kind==b'BTAF': table=[struct.unpack_from('<II',data,pos+12+i*8) for i in range(struct.unpack_from('<H',data,pos+8)[0])]
        if kind==b'GMIF': image=data[pos+8:pos+size]
        pos+=size
    return [image[a:b] for a,b in table]

def png(width,height,rgba):
    def chunk(tag,data):return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data)&0xffffffff)
    scan=b''.join(b'\0'+rgba[y*width*4:(y+1)*width*4] for y in range(height))
    return b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',width,height,8,6,0,0,0))+chunk(b'IDAT',zlib.compress(scan))+chunk(b'IEND',b'')

def textures(data,index):
    pos=struct.unpack_from('<I',data,24)[0];result=[]
    for number in range(struct.unpack_from('<H',data,10)[0]):
        _,param,size,palette_offset,palette_size,_,_,length=struct.unpack_from('<8I',data,pos)
        fmt=param&15;w=8<<((param>>4)&15);h=8<<((param>>8)&15)
        assert fmt in [1,6] and w*h==size and pos+length<=len(data)
        palette=struct.unpack_from('<'+'H'*(palette_size//2),data,pos+palette_offset)
        pixels=bytearray()
        for value in data[pos+32:pos+32+size]:
            color=palette[value&(31 if fmt==1 else 7)]
            alpha=value>>(5 if fmt==1 else 3);maximum=7 if fmt==1 else 31
            pixels.extend([((color&31)*255+15)//31,(((color>>5)&31)*255+15)//31,(((color>>10)&31)*255+15)//31,(alpha*255+maximum//2)//maximum])
        name=f'hgss-spa-{index:03}-{number:02}'
        (OUT/(name+'.png')).write_bytes(png(w,h,bytes(pixels)))
        result.append(name);pos+=length
    return result

def texture_parameters(data):
    pos=struct.unpack_from('<I',data,24)[0];result=[]
    for _ in range(struct.unpack_from('<H',data,10)[0]):
        result.append(struct.unpack_from('<I',data,pos+4)[0])
        pos+=struct.unpack_from('<I',data,pos+28)[0]
    return result

def emitters(data):
    pos=32;items=[]
    for _ in range(struct.unpack_from('<H',data,8)[0]):
        flags=struct.unpack_from('<I',data,pos)[0]
        delay,life,particle=struct.unpack_from('<H',data,pos+50)[0],*struct.unpack_from('<HH',data,pos+60)
        scale=struct.unpack_from('<i',data,pos+44)[0]/4096
        tex=data[pos+71];interval=max(1,data[pos+68]);alpha=min(31,data[pos+69])/31
        item=dict(texture=tex,delay=delay,life=life,particleLife=particle,scale=scale,alpha=alpha,interval=interval,flags=flags,color=struct.unpack_from("<H",data,pos+34)[0],emissionCount=struct.unpack_from("<i",data,pos+16)[0]/4096)
        item.update(
            basePosition=list(struct.unpack_from('<iii',data,pos+4)),
            radius=struct.unpack_from('<i',data,pos+20)[0],
            length=struct.unpack_from('<i',data,pos+24)[0],
            axis=list(struct.unpack_from('<hhh',data,pos+28)),
            velocityPosition=struct.unpack_from('<i',data,pos+36)[0],
            velocityAxis=struct.unpack_from('<i',data,pos+40)[0],
            aspectRatio=struct.unpack_from('<h',data,pos+48)[0],
            rotation=list(struct.unpack_from('<hhH',data,pos+52)),
            attenuation=list(data[pos+64:pos+67]),
            airResistance=data[pos+70],loopFrames=data[pos+72],
            scaleFlags=0,textureFlags=0,alphaFlags=0,
            polygonOffset=list(struct.unpack_from('<hh',data,pos+80)),
            behaviors=[])
        # Remaining misc bits: scale direction and texture mirroring.
        packed=int.from_bytes(data[pos+72:pos+80],'little')
        item['dbbScale']=(packed>>8)&65535
        item['tileS']=(packed>>24)&3
        item['tileT']=(packed>>26)&3
        item['faceEmitter']=bool((packed>>31)&1)
        item['scaleDirection']=(packed>>28)&7
        item['flipS']=bool((packed>>32)&1)
        item['flipT']=bool((packed>>33)&1)
        pos+=88
        for bit,size in [(8,12),(9,12),(10,8),(11,12),(16,20),(24,8),(25,8),(26,16),(27,4),(28,8),(29,16)]:
            if flags&(1<<bit):
                if bit==8:
                    item['scaleCurve']=list(struct.unpack_from('<hhhBB',data,pos))
                    item['scaleFlags']=struct.unpack_from('<H',data,pos+8)[0]
                if bit==9:
                    start,end,curve,color_flags=struct.unpack_from('<HHIH',data,pos)
                    item['colorCurve']=[start,end,curve&255,(curve>>8)&255,(curve>>16)&255,color_flags]
                if bit==10:
                    values,alpha_flags,curve=struct.unpack_from('<HHH',data,pos)
                    item['alphaFlags']=alpha_flags
                    item['alphaCurve']=[values&31,(values>>5)&31,(values>>10)&31,curve&255,curve>>8]
                if bit==11:
                    params=struct.unpack_from('<I',data,pos+8)[0];item['textureFrames']=list(data[pos:pos+8])[:params&255];item['textureStep']=max(1,(params>>8)&255);item['textureFlags']=params>>16
                if bit==16:
                    child_flags,random_vel,end_scale,child_life,velocity_ratio,scale_ratio,child_color=struct.unpack_from('<HhhHBBH',data,pos)
                    child_misc=struct.unpack_from('<I',data,pos+12)[0]
                    item['child']=[child_flags,random_vel,end_scale,child_life,velocity_ratio,scale_ratio,child_color,
                        child_misc&255,(child_misc>>8)&255,(child_misc>>16)&255,child_misc>>24]
                    child_extra=struct.unpack_from('<I',data,pos+16)[0]
                    item['childTexture']=[child_extra&3,(child_extra>>2)&3,(child_extra>>4)&1,(child_extra>>5)&1,(child_extra>>6)&1]
                if bit in (24,25):
                    item['behaviors'].append([bit,*struct.unpack_from('<hhhH',data,pos)])
                if bit in (26,29):
                    item['behaviors'].append([bit,*struct.unpack_from('<iiihH',data,pos)])
                if bit==27:
                    item['behaviors'].append([bit,*struct.unpack_from('<HH',data,pos)])
                if bit==28:
                    item['behaviors'].append([bit,*struct.unpack_from('<ihH',data,pos)])
                pos+=size
        items.append(item)
    assert pos==struct.unpack_from('<I',data,24)[0],(pos,struct.unpack_from('<I',data,24)[0])
    return items

OUT.mkdir(parents=True,exist_ok=True)
scripts_path=ROOT/'move-scripts.narc'
if not scripts_path.exists(): scripts_path.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/a/0/1/0',timeout=60).read())
scripts=archive(scripts_path.read_bytes())
move_data_path=ROOT/'move-data.narc'
if not move_data_path.exists(): move_data_path.write_bytes(urlopen(f'https://raw.githubusercontent.com/pret/pokeheartgold/{PIN}/files/poketool/waza/waza_tbl.narc',timeout=60).read())
move_data=archive(move_data_path.read_bytes())
# Controller61D30 reads attribute9 (byte0b): bit0x40 retains HP bars.
presentation_flags = dict(version=1, sourceCommit=PIN,
    sourceSHA256=hashlib.sha256(move_data_path.read_bytes()).hexdigest(),
    flags=[record[11] for record in move_data[:468]])
(OUT.parent / 'HGSSMovePresentationFlags.json').write_text(json.dumps(presentation_flags, indent=2) + '\n')
# Standard prologue in overlay_07's VM; opcode 51 is ov07_0221CF54
# which reads slot + SPA index and calls ov07_0221FE88 (NARC 29).
prologue=[56,57,0,57,1,57,2,57,3,58,4,0,0,0,58,5,0,1,1,58,6,0,2,2,58,7,0,3,3,45,78,1,0]
links={};programs={};decoded_scripts={}
for move,data in enumerate(scripts[:468]):
    if move == 0: continue  # Reserved script, not a usable move.
    decoded_scripts[str(move)]=decode(data)
    assert len(move_data[move])==16
    decoded_scripts[str(move)]['targetRange']=struct.unpack_from('<H',move_data[move],8)[0]
    words=list(struct.unpack('<'+'I'*(len(data)//4),data))
    if words[:33]==prologue and words[33:35]==[51,0] and words[36:39]==[1,59,60]:
        index=words[35];links[str(move)]=index
        if str(index) not in programs:
            spa=(ROOT/f'particle-{index:04}.spa').read_bytes()
            programs[str(index)]=dict(textures=textures(spa,index),textureParameters=texture_parameters(spa),emitters=emitters(spa))
# Branching and multi-slot scripts may load SPA programs outside the standard prologue.
# Export their resources without pretending there is a single move->SPA mapping.
for script in decoded_scripts.values():
    for command in script['commands']:
        if command['opcode']==51:
            index=command['arguments'][1]
            if str(index) not in programs:
                spa=(ROOT/f'particle-{index:04}.spa').read_bytes()
                programs[str(index)]=dict(textures=textures(spa,index),textureParameters=texture_parameters(spa),emitters=emitters(spa))
# Common battle animations (status, shiny, weather) load SPA programs no move script loads.
common=json.loads((OUT/'HGSSCommonBattleAnimations.json').read_text())['scripts']
for script in common.values():
    for command in script['commands']:
        if command['opcode']==51:
            index=command['arguments'][1]
            if str(index) not in programs:
                spa=(ROOT/f'particle-{index:04}.spa').read_bytes()
                programs[str(index)]=dict(textures=textures(spa,index),textureParameters=texture_parameters(spa),emitters=emitters(spa))
used={name+'.png' for program in programs.values() for name in program['textures']}
for path in OUT.glob('hgss-spa-*.png'):
    if path.name not in used: path.unlink()
manifest=dict(version=1,sourceCommit=PIN,moves=links,programs=programs,scripts=decoded_scripts,scope='Original particle textures and emitter timing; full battle-script VM not implemented')
(OUT/'HGSSOriginalMoveEffects.json').write_text(json.dumps(manifest,separators=(',',':'))+'\n')
print(f'{len(links)} verified move links, {len(programs)} particle programs, {len(list(OUT.glob("*.png")))} PNG textures')

report={move: script['diagnostics'] for move,script in decoded_scripts.items() if script['diagnostics']}
(ROOT/'script-decode-diagnostics.json').write_text(json.dumps(report,indent=2)+'\n')
print(f'{len(decoded_scripts)-len(report)}/{len(decoded_scripts)} scripts fully decoded; diagnostics: {ROOT}/script-decode-diagnostics.json')
