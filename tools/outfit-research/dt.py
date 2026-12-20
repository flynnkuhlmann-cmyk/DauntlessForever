# SPDX-License-Identifier: AGPL-3.0-only
# dt.py - decode a cooked UE 4.26 DataTable (tagged properties) to JSON. Usage: python dt.py <path without extension> <out.json>
import struct,sys,json
sys.path.insert(0,__import__('os').path.dirname(__file__))
from names import names,fstr
class R:
    def __init__(s,b,N):s.b=b;s.o=0;s.N=N
    def i32(s):v=struct.unpack_from('<i',s.b,s.o)[0];s.o+=4;return v
    def u8(s):v=s.b[s.o];s.o+=1;return v
    def name(s):i,n=struct.unpack_from('<ii',s.b,s.o);s.o+=8;x=s.N[i];return x if n==0 else f'{x}_{n-1}'
    def fstr(s):v,s.o=fstr(s.b,s.o);return v
def tag(r):
    nm=r.name()
    if nm=='None':return None
    t=dict(name=nm,type=r.name());t['size']=r.i32();t['idx']=r.i32()
    ty=t['type']
    if ty=='StructProperty':t['struct']=r.name();r.o+=16
    elif ty=='BoolProperty':t['bool']=r.u8()
    elif ty in('ByteProperty','EnumProperty'):t['enum']=r.name()
    elif ty in('ArrayProperty','SetProperty'):t['inner']=r.name()
    elif ty=='MapProperty':t['key']=r.name();t['val']=r.name()
    if r.u8():r.o+=16
    return t
SIMPLE={'IntProperty':'<i','FloatProperty':'<f','UInt32Property':'<I','Int64Property':'<q'}
def value(r,ty,size,t=None,inner=False):
    start=r.o
    if ty=='BoolProperty':
        if inner:return bool(r.u8())
        return bool(t['bool'])
    if ty in SIMPLE:v=struct.unpack_from(SIMPLE[ty],r.b,r.o)[0];r.o+=struct.calcsize(SIMPLE[ty]);return v
    if ty in('NameProperty','EnumProperty'):return r.name()
    if ty=='ByteProperty':
        if t and t.get('enum')!='None' or (inner and size==8):return r.name()
        return r.u8()
    if ty=='StrProperty':return r.fstr()
    if ty=='SoftObjectProperty':p=r.name();sub=r.fstr();return p+(':'+sub if sub else '')
    if ty=='ObjectProperty':return ('obj',r.i32())
    if ty=='TextProperty':
        flags=r.i32();ht=struct.unpack_from('<b',r.b,r.o)[0];r.o+=1
        if ht==0:ns=r.fstr();key=r.fstr();src=r.fstr();return src
        if ht==-1:
            if r.i32():return r.fstr()
            return ''
        r.o=start+size;return '(text)'
    if ty=='StructProperty':
        st=t['struct'] if t else None
        if st in('Guid',):r.o+=16;return '(guid)'
        if st in('LinearColor',):v=struct.unpack_from('<4f',r.b,r.o);r.o+=16;return v
        if st in('Vector',):v=struct.unpack_from('<3f',r.b,r.o);r.o+=12;return v
        if st=='SoftClassPath' or st=='SoftObjectPath':p=r.name();sub=r.fstr();return p
        return props(r)
    if ty in('ArrayProperty','SetProperty'):
        if ty=='SetProperty':r.i32()
        n=r.i32();it=t['inner']
        if it=='StructProperty':
            it2=tag(r);out=[]
            for _ in range(n):out.append(value(r,'StructProperty',0,it2))
            return out
        return [value(r,it,0,None,True) for _ in range(n)]
    if ty=='MapProperty':
        r.i32();n=r.i32();out={}
        for _ in range(n):
            k=value(r,t['key'],0,None,True)
            if t['val']=='StructProperty':v=props(r)
            else:v=value(r,t['val'],0,None,True)
            out[str(k)]=v
        return out
    r.o=start+size;return f'({ty} {size}b)'
def props(r):
    out={}
    while True:
        t=tag(r)
        if t is None:return out
        s=r.o
        try:v=value(r,t['type'],t['size'],t)
        except Exception as e:v=f'(err {e})'
        if t['type']!='BoolProperty' and r.o!=s+t['size']:
            v=(v,f'(size mismatch {r.o-s}/{t["size"]})');r.o=s+t['size']
        out[t['name']+(f'[{t["idx"]}]' if t['idx'] else '')]=v
def datatable(uasset,uexp):
    N,_=names(open(uasset,'rb').read());r=R(open(uexp,'rb').read(),N)
    top=props(r);r.o+=4  # guid flag
    n=r.i32();rows={}
    for _ in range(n):k=r.name();rows[k]=props(r)
    return top,rows
if __name__=='__main__':
    top,rows=datatable(sys.argv[1]+'.uasset',sys.argv[1]+'.uexp')
    json.dump(rows,open(sys.argv[2],'w'),indent=1,default=str);print(len(rows),'rows')
