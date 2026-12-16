import struct, sys
from capstone import *
p='/Users/davnozdu/Downloads/Oasis/audit/dev/'
img=open(p+'Image','rb').read()
kb=0xffffffaada280000
md=Cs(CS_ARCH_ARM64, CS_MODE_ARM); md.detail=True

def s(off, lim=80):
    b=img[off:off+lim]
    if not b: return ''
    e=b.find(b'\0')
    t=b[:e if e>=0 else lim]
    if len(t)<4: return ''
    if sum(32<=c<127 for c in t) < len(t)*0.9: return ''
    return t.decode('latin1')

def strings_in(off, n=200):
    regs={}; out=[]
    for i in md.disasm(img[off:off+n*4], kb+off):
        if i.mnemonic=='adrp':
            regs[i.op_str.split(',')[0]]=i.operands[1].imm & 0xfffffffffffff000
        elif i.mnemonic=='add':
            ops=[o.strip() for o in i.op_str.split(',')]
            if len(ops)==3 and ops[1] in regs and ops[2].startswith('#'):
                t=(regs[ops[1]]+int(ops[2][1:],16))-kb
                if 0<=t<len(img):
                    t2=s(t)
                    if t2 and t2 not in out: out.append(t2)
    return out

# dispatcher found at epdc_ioctl
tbl=0x161a730; anchor=0x53ad08; base_cmd=0x7000; n=0x11e
groups={}
for i in range(n):
    off=struct.unpack_from('<H',img,tbl+i*2)[0]
    h=anchor+off*4
    groups.setdefault(h,[]).append(base_cmd+i)
print('unique handlers',len(groups))
for h,cmds in sorted(groups.items()):
    strs=strings_in(h)
    key=' | '.join(strs[:3])[:110]
    rng=f'{cmds[0]:#06x}' if len(cmds)==1 else f'{min(cmds):#06x}-{max(cmds):#06x}({len(cmds)})'
    print(f'{rng:22s} -> {h-kb:#08x} {key}')
