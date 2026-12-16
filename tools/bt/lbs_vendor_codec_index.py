import struct
d=bytearray(open('/tmp/lbs.so','rb').read())   # stock libbluetooth_qti.so
def b(frm,to): return 0x14000000|(((to-frm)>>2)&0x3ffffff)
def bcond(c,frm,to): return 0x54000000|c|((((to-frm)>>2)&0x7ffff)<<5)
NE=1
def adrp_x1(pc,page):
    imm=((page>>12)-(pc>>12))&0x1fffff
    return 0x90000001|((imm&3)<<29)|((imm>>2)<<5)
def cmpw(n,imm): return 0x7100001f|(n<<5)|(imm<<10)
def ldur_w9(rn):  return 0xb8403009|(rn<<5)
def ldurh_w10(rn):return 0x78407000|(rn<<5)|10
def build(CAVE,SITE,BACK,rn,ok_tail):
    """ok_tail: ('b',addr) -> after mov w0,idx jump here; or ('pre',insn,addr)"""
    orig=struct.unpack_from('<I',d,SITE)[0]
    assert orig==0x90ffeec1==adrp_x1(SITE,0x2f000)
    prog=[]; labels={}
    prog.append(('i',cmpw(4,0xff))); prog.append(('bne','FAIL'))
    prog.append(('i',ldur_w9(rn))); prog.append(('i',ldurh_w10(rn)))
    seq=[((0x12d,0xaa,5)),((0x4f,1,2)),((0xd7,0x24,3)),((0xd7,0xad,4)),((0xd7,0x25,6))]
    for k,(ven,cod,idx) in enumerate(seq):
        labels['L%d'%k]=len(prog)
        nxt='L%d'%(k+1) if k+1<len(seq) else 'FAIL'
        prog+= [('i',cmpw(9,ven)),('bne',nxt),('i',cmpw(10,cod)),('bne',nxt),('i',0x52800000|(idx<<5)),('ok',)]
    labels['FAIL']=len(prog); prog+=[('adrp',),('bback',)]
    labels['OK']=None
    # ok tail appended at end
    tail_start=len(prog)
    code=[]
    n=len(prog)+ (2 if ok_tail[0]=='pre' else 1)
    for k,x in enumerate(prog):
        pc=CAVE+4*k
        if x[0]=='i': code.append(x[1])
        elif x[0]=='bne': code.append(bcond(NE,pc,CAVE+4*labels[x[1]]))
        elif x[0]=='ok': code.append(b(pc,CAVE+4*tail_start))
        elif x[0]=='adrp': code.append(adrp_x1(pc,0x2f000))
        elif x[0]=='bback': code.append(b(pc,BACK))
    if ok_tail[0]=='pre':
        code.append(ok_tail[1]); code.append(b(CAVE+4*len(code),ok_tail[2]))
    else: code.append(b(CAVE+4*len(code),ok_tail[1]))
    assert not any(d[CAVE:CAVE+4*len(code)])
    d[CAVE:CAVE+4*len(code)]=b''.join(struct.pack('<I',i) for i in code)
    d[SITE:SITE+4]=struct.pack('<I',b(SITE,CAVE))
    return CAVE+4*len(code)
# copy A (member fn, info ptr in x20): resume at 0x257540 with w0=index
assert d[0x257528:0x25752c].hex()=='44030035'
e=build(0xf5120,0x257590,0x257594,20,('b',0x257540))
# copy B (plain fn, info ptr in x19): restore x19 then jump to epilogue 0x257764
assert d[0x257710:0x257714].hex()=='64010035'
LDR_X19=0xf9400bf3   # ldr x19,[sp,#0x10]
e2=build(0xf5200,0x25773c,0x257740,19,('pre',LDR_X19,0x257764))
open('lbs_ldacidx.so','wb').write(d); print(hex(e),hex(e2))
