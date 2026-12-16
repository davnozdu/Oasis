import struct, sys
from capstone import *
p='/Users/davnozdu/Downloads/Oasis/audit/dev/'
img=open(p+'Image','rb').read(); kb=0xffffffaada280000
md=Cs(CS_ARCH_ARM64, CS_MODE_ARM); md.detail=True
def st(o,lim=96):
    b=img[o:o+lim]
    if not b: return ''
    e=b.find(b'\0'); t=b[:e if e>=0 else lim]
    if len(t)<4 or sum(32<=c<127 for c in t)<len(t)*.85: return ''
    return t.decode('latin1')
def strings_in(off,n=300):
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
def table(tbl,anchor,base,n,label):
    groups={}
    for i in range(n):
        off=struct.unpack_from('<H',img,tbl+i*2)[0]
        groups.setdefault(anchor+off*4,[]).append(base+i)
    print('###',label,'cmds',n,'handlers',len(groups))
    for h,cmds in sorted(groups.items(), key=lambda kv: min(kv[1])):
        ss=[x for x in strings_in(h) if 'EBC' in x or 'ebc' in x]
        pick=(ss[0] if ss else (strings_in(h)[0] if strings_in(h) else '')).replace('\n',' ').replace('%s(): ','')
        rng=f'{min(cmds):#06x}' if len(cmds)==1 else f'{min(cmds):#06x}-{max(cmds):#06x}'
        print(f'  {rng:16s} {h:08x}  {pick[:88]}')
table(0x161ba44,0x56f524,0x8FFE,0x27,'ebc_ioctl 0x8FFE..')
