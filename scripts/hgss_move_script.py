"""Decode overlay_07 animation words at command boundaries, including inline callback data.
Widths are derived from the pinned ov07_02234DE8 command dispatch handlers.
This is a decoder, not a claim that every asynchronous task has been ported.
"""
import struct

ARGUMENTS = {
    0:1,1:0,2:1,3:0,4:0,5:1,6:0,7:0,8:2,9:0,10:1,11:0,12:2,
    13:2,14:2,15:1,16:2,17:2,18:2,19:0,20:0,21:1,22:2,23:1,24:5,25:4,
    26:3,27:0,28:0,29:0,30:3,31:2,32:1,33:1,34:3,35:5,36:5,37:0,
    38:0,39:0,40:0,41:0,42:0,43:0,44:1,46:3,47:4,48:8,49:6,50:0,
    51:2,52:3,53:1,54:0,56:0,57:1,58:4,59:0,60:1,61:1,62:2,63:2,
    64:3,65:3,66:1,67:0,68:1,69:1,70:5,71:1,72:1,73:8,74:2,75:3,
    76:2,77:2,79:8,80:1,81:2,82:3,83:1,84:0,85:1,86:3,87:1,
}


def decode(data):
    if len(data) % 4:
        raise ValueError('animation script is not word aligned')
    words = list(struct.unpack('<' + 'i' * (len(data)//4), data))
    commands=[]; diagnostics=[]; offset=0
    while offset < len(words):
        opcode=words[offset]
        if opcode==45:
            if offset+2>=len(words): diagnostics.append(f'truncated task at {offset}'); break
            count=words[offset+2]
            if not 0<=count<=10: diagnostics.append(f'invalid task argument count {count} at {offset}'); break
            count+=2
        elif opcode==78:
            if offset+9>=len(words): diagnostics.append(f'truncated sprite task at {offset}'); break
            count=words[offset+9]
            if not 0<=count<=10: diagnostics.append(f'invalid sprite task argument count {count} at {offset}'); break
            count+=9
        else:
            count=ARGUMENTS.get(opcode)
            if count is None:
                diagnostics.append(f'unknown opcode {opcode} at word {offset}'); break
        end=offset+count+1
        if end>len(words): diagnostics.append(f'truncated opcode {opcode} at {offset}'); break
        args=words[offset+1:end]; callback=[]
        if opcode in (46,47,48,49):
            while end<len(words) and words[end]==55:
                if end+1>=len(words) or not 0<=words[end+1]<=32 or end+2+words[end+1]>len(words):
                    diagnostics.append(f'truncated inline callback at {end}'); break
                n=words[end+1];callback.append(words[end+2:end+2+n]);end+=2+n
        commands.append(dict(offset=offset,opcode=opcode,arguments=args,callback=callback,nextOffset=end))
        offset=end
    return dict(words=words,commands=commands,diagnostics=diagnostics)
