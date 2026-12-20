# SPDX-License-Identifier: AGPL-3.0-only
# skm_layout.py - walk every byte of a cooked UE 4.26 SkeletalMesh export (all LODs) and record where each part is.
import struct,sys,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from names import names
from dt import R,props
def bulk(r):
    es,n=struct.unpack_from('<ii',r.b,r.o);r.o+=8;s=r.o;r.o+=es*n;return es,n,s
def layout(base):
    ua=open(base+'.uasset','rb').read();N,_=names(ua);r=R(open(base+'.uexp','rb').read(),N);L={}
    L['props']=(0,None);P=props(r);L['props']=(0,r.o);L['props_parsed']=P
    r.o+=4;L['strip']=r.o;r.o+=2;L['bounds']=r.o;r.o+=28
    L['materials']=r.o;nm=r.i32()
    for _ in range(nm):
        r.o+=4;r.name();has=r.i32()
        if has:r.name()
        r.o+=24
    L['refskel']=r.o;nb=r.i32();r.o+=12*nb;nt=r.i32();r.o+=40*nt;nmap=r.i32();r.o+=12*nmap
    L['cooked']=r.o;cooked=r.i32();nlod=r.i32();L['lods']=[]
    for li in range(nlod):
        d={'start':r.o};r.o+=2;d['cookedOut']=r.i32();d['inlined']=r.i32()
        n=r.i32();d['required']=list(struct.unpack_from('<%dh'%n,r.b,r.o));r.o+=2*n
        ns=r.i32();d['sections']=[]
        for _ in range(ns):
            s={'start':r.o};s['strip']=r.b[r.o:r.o+2];r.o+=2
            s['mat'],=struct.unpack_from('<h',r.b,r.o);r.o+=2
            s['base'],s['ntri']=struct.unpack_from('<iI',r.b,r.o);r.o+=8
            s['recompute']=r.i32();s['mask']=r.b[r.o];r.o+=1;s['shadow']=r.i32();s['basev']=r.i32()
            ncl=r.i32();s['ncloth']=ncl;r.o+=ncl*64
            n=r.i32();s['bonemap']=list(struct.unpack_from('<%dH'%n,r.b,r.o));r.o+=2*n
            s['nv']=r.i32();s['maxinf']=r.i32();s['clothidx'],=struct.unpack_from('<h',r.b,r.o);r.o+=2
            s['clothdata']=r.b[r.o:r.o+20];r.o+=20
            if not s['strip'][1]&2:
                n=r.i32();s['dupdata']=list(struct.unpack_from('<%dI'%n,r.b,r.o));r.o+=4*n
                n=r.i32();s['dupidx']=[struct.unpack_from('<2I',r.b,r.o+8*k) for k in range(n)];r.o+=8*n
            s['disabled']=r.i32();s['end']=r.o;d['sections'].append(s)
        n=r.i32();d['active']=list(struct.unpack_from('<%dh'%n,r.b,r.o));r.o+=2*n
        d['buffersSize']=r.i32()
        d['stream']=r.o;d['sstrip']=r.b[r.o:r.o+2];r.o+=2
        d['idx_size']=r.b[r.o];r.o+=1;d['idx']=bulk(r)
        d['pos_stride']=r.i32();d['pos_n']=r.i32();d['pos']=bulk(r)
        d['vstrip']=r.b[r.o:r.o+2];r.o+=2;d['ntc']=r.i32();d['nv']=r.i32();d['fulluv']=r.i32();d['hitan']=r.i32()
        d['tan']=bulk(r);d['uv']=bulk(r)
        d['wstrip']=r.b[r.o:r.o+2];r.o+=2;d['wvar']=r.i32();d['wmax']=r.i32();d['wnb']=r.i32();d['wnv']=r.i32();d['w16']=r.i32()
        d['w']=bulk(r)
        d['lstrip']=r.b[r.o:r.o+2];r.o+=2;d['nlookup']=r.i32()
        if not d['lstrip'][0]&2:d['lookup']=bulk(r)
        d['after_weights']=r.o
        if L['props_parsed'].get('bHasVertexColors'):
            d['cstrip']=r.b[r.o:r.o+2];r.o+=2;d['cstride']=r.i32();d['cnv']=r.i32()
            if d['cnv']:d['colors']=bulk(r)
        if not d['sstrip'][1]&1:d['adjacency']=(r.b[r.o],);r.o+=1;d['adj']=bulk(r)
        d['profiles']=r.i32();assert d['profiles']==0,'skin weight profiles present'
        d['end']=r.o
        L['lods'].append(d)
    L['tail']=r.o
    return L,r
if __name__=='__main__':
    L,r=layout(sys.argv[1])
    print('props end',L['props'][1],'bounds at',L['bounds'],'materials',L['materials'],'refskel',L['refskel'],'cooked at',L['cooked'])
    print('bHasVertexColors' ,L['props_parsed'].get('bHasVertexColors'),'props keys',list(L['props_parsed'])[:30])
    for i,d in enumerate(L['lods']):print('LOD',i,'start',d['start'],'end',d['end'],'verts',d['nv'],'tris',d['idx'][1]//3,'sections',len(d['sections']),'colors',d.get('cnv'),'buffersSize',d['buffersSize'])
    print('tail at',L['tail'],'of',len(r.b),'tail bytes:',r.b[L['tail']:].hex())
    d=L['lods'][0]
    for k,v in d.items():
        if k=='sections':
            for s in v:print('  section',{kk:(vv if not isinstance(vv,list) or len(vv)<6 else f'list[{len(vv)}] {vv[:4]}') for kk,vv in s.items()})
        elif isinstance(v,list) and len(v)>6:print(' ',k,f'list[{len(v)}]',v[:6])
        else:print(' ',k,v)
