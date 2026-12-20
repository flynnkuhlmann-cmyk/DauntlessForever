# SPDX-License-Identifier: AGPL-3.0-only
# patch_catalog.py - swap FName values inside one row of a cooked DataTable, keeping its size (same-length edits only).
# Usage: python patch_catalog.py <table path> <row> <out path> OLDNAME=NEWNAME ...   (names must be in the table's name map)
import struct,sys,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from names import names
from dt import R,props
src,row,out=sys.argv[1:4];swaps=[a.split('=',1) for a in sys.argv[4:]]   # NEW#k: only the k-th place (0 = first)
ua=open(src+'.uasset','rb').read();N,_=names(ua);ue=bytearray(open(src+'.uexp','rb').read());r=R(bytes(ue),N)
props(r);r.o+=4;n=r.i32();span=None
for _ in range(n):
    k=r.name();s=r.o;props(r)
    if k==row:span=(s,r.o)
assert span,'row not found'
for old,new in swaps:
    oi=N.index(old);ni=N.index(new.split('#')[0]);pat=struct.pack('<ii',oi,0);rep=struct.pack('<ii',ni,0)
    seg=bytes(ue[span[0]:span[1]]);hits=[];i=seg.find(pat)
    while i>=0:hits.append(i);i=seg.find(pat,i+1)
    only=None
    if '#' in new:new,only=new.split('#');only=int(only);ni=N.index(new);rep=struct.pack('<ii',ni,0)
    for k,h in enumerate(hits):
        if only is None or k==only:ue[span[0]+h:span[0]+h+8]=rep
    print(f'{old} -> {new}: {len(hits)} place(s)')
os.makedirs(os.path.dirname(out),exist_ok=True)
open(out+'.uasset','wb').write(ua);open(out+'.uexp','wb').write(ue)
