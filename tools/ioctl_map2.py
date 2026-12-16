import struct, re
from capstone import *
p='/Users/davnozdu/Downloads/Oasis/audit/dev/'
img=open(p+'Image','rb').read()
kb=0xffffffaada280000
md=Cs(CS_ARCH_ARM64, CS_MODE_ARM); md.detail=True

def st(off, lim=96):
    b=img[off:off+lim]
    if not b: return ''
    e=b.find(b'\0'); t=b[:e if e>=0 else lim]
    if len(t)<4 or sum(32<=c<127 for c in t)<len(t)*0.85: return ''
    return t.decode('latin1')

def strings_in(off, n=260):
    regs={}; out=[]
    for i in md.disasm(img[off:off+n*4], kb+off):
        if i.mnemonic=='adrp':
            regs[i.op_str.split(',')[0]]=i.operands[1].imm & 0xfffffffffffff000
        elif i.mnemonic=='add':
            ops=[o.strip() for o in i.op_str.split(',')]
            if len(ops)==3 and ops[1] in regs and ops[2].startswith('#'):
                t=(regs[ops[1]]+int(ops[2][1:],16))-kb
                if 0<=t<len(img):
                    x=st(t)
                    if x and x not in out: out.append(x)
    return out

tbl=0x161a730; anchor=0x53ad08; base=0x7000; n=0x11e
groups={}
for i in range(n):
    off=struct.unpack_from('<H',img,tbl+i*2)[0]
    groups.setdefault(anchor+off*4,[]).append(base+i)
print('cmds',n,'unique handlers',len(groups))
rows=[]
for h,cmds in sorted(groups.items()):
    strs=strings_in(h)
    named=[x for x in strs if 'EBC' in x or 'ebc' in x or 'epd' in x.lower()]
    pick=(named[0] if named else (strs[0] if strs else ''))
    pick=pick.replace('\n',' ').replace('%s(): ','')
    rng=f'{min(cmds):#06x}' if len(cmds)==1 else f'{min(cmds):#06x}-{max(cmds):#06x}'
    rows.append((min(cmds),rng,h,pick[:90]))
for _,rng,h,pick in sorted(rows):
    print(f'{rng:16s} {h:08x}  {pick}')
