# SPDX-License-Identifier: AGPL-3.0-only
# names.py - name map and imports of a cooked UE 4.26 package (.uasset). Usage: python names.py <file.uasset> [imports]
import struct,sys
def fstr(b,o):
    n=struct.unpack_from('<i',b,o)[0];o+=4
    if n<0: s=b[o:o-n*2].decode('utf-16le')[:-1];return s,o-n*2
    return b[o:o+n-1].decode('latin1'),o+n
def summary(b):
    o=0;tag,lv,l3,ue4,lic=struct.unpack_from('<IiiiI',b,o);o+=20
    cc=struct.unpack_from('<i',b,o)[0];o+=4+cc*20
    total=struct.unpack_from('<i',b,o)[0];o+=4
    folder,o=fstr(b,o);flags,ncount,noff=struct.unpack_from('<Iii',b,o);o+=12
    if not flags&0x80000000: pass
    # localization id present for ue4>=516 unless filter-editor-only
    if ue4>=516 and not (flags&0x80000000): _,o=fstr(b,o)
    gtc,gto,ecount,eoff,icount,ioff=struct.unpack_from('<iiiiii',b,o)
    return dict(ue4=ue4,names=(ncount,noff),exports=(ecount,eoff),imports=(icount,ioff))
def names(b):
    s=summary(b);n,o=s['names'];out=[]
    for _ in range(n):
        x,o=fstr(b,o);o+=4;out.append(x)
    return out,s
def imports(b):
    N,s=names(b);n,o=s['imports'];out=[]
    for _ in range(n):
        cp,cpn,cl,cln,outer,on,onn=struct.unpack_from('<iiiiiii',b,o);o+=28
        out.append((N[cl],N[on],outer))
    return out
if __name__=='__main__':
    b=open(sys.argv[1],'rb').read();N,s=names(b);print(s,len(N))
    mode=sys.argv[2] if len(sys.argv)>2 else 'names'
    if mode=='names':
        for x in N:print(x)
    else:
        for i in imports(b):print(i)
