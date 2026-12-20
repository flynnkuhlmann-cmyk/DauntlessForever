# SPDX-License-Identifier: AGPL-3.0-only
# skm.py - read a cooked UE 4.26 SkeletalMesh (.uasset/.uexp, LOD0 inlined) for Dauntless 1.14.7.
# Layout follows CUE4Parse (USkeletalMesh, FStaticLODModel.SerializeRenderItem). Usage: python skm.py <path without extension>
import struct,sys,os
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from names import names,imports
from dt import R,props
def half(h):return struct.unpack('<e',struct.pack('<H',h))[0]
class M:pass
def bulk(r):
    es,n=struct.unpack_from('<ii',r.b,r.o);r.o+=8;d=r.b[r.o:r.o+es*n];r.o+=es*n;return es,n,d
def arr(r,fmt):
    n=r.i32();sz=struct.calcsize(fmt);v=list(struct.unpack_from('<'+fmt[0]*n,r.b,r.o)) if len(fmt)==1 else None;r.o+=n*sz;return v
def read(base,debug=False):
    ua=open(base+'.uasset','rb').read();N,_=names(ua);imp=imports(ua)
    r=R(open(base+'.uexp','rb').read(),N);m=M()
    m.props=props(r);r.o+=4
    g,c=r.b[r.o],r.b[r.o+1];r.o+=2
    m.bounds=struct.unpack_from('<7f',r.b,r.o);r.o+=28
    nm=r.i32();m.materials=[]
    for _ in range(nm):
        idx=r.i32();slot=r.name();has=r.i32()
        if has:r.name()
        r.o+=24  # FMeshUVChannelInfo
        m.materials.append((slot,imp[-idx-1][1] if idx<0 else idx))
    nb=r.i32();m.bones=[]
    for _ in range(nb):m.bones.append([r.name(),r.i32()])
    nt=r.i32();m.pose=[struct.unpack_from('<10f',r.b,r.o+i*40) for i in range(nt)];r.o+=40*nt
    nmap=r.i32();r.o+=12*nmap
    assert nb==nt==nmap,(nb,nt,nmap)
    cooked=r.i32();nlod=r.i32()
    if debug:print('bones',nb,'materials',m.materials,'cooked',cooked,'lods',nlod)
    # LOD0
    r.o+=2;cookedOut=r.i32();inl=r.i32();req=arr(r,'h')
    ns=r.i32();m.sections=[]
    for _ in range(ns):
        sg,sc=r.b[r.o],r.b[r.o+1];r.o+=2
        mat,=struct.unpack_from('<h',r.b,r.o);r.o+=2
        base_i,ntri=struct.unpack_from('<iI',r.b,r.o);r.o+=8
        r.o+=4;r.o+=1;r.o+=4   # bRecomputeTangent, mask channel, bCastShadow
        basev=r.i32();ncl=r.i32();r.o+=ncl*64
        bmap=arr(r,'H');nv=r.i32();maxinf=r.i32();r.o+=2+20
        if not sc&2:
            n=r.i32();r.o+=4*n;n=r.i32();r.o+=8*n
        dis=r.i32()
        assert dis in(0,1),('section misread',dis)
        m.sections.append(dict(mat=mat,base=base_i,ntri=ntri,basev=basev,bonemap=bmap,nv=nv,maxinf=maxinf))
    if debug:print('lod0 inlined',inl,'cookedOut',cookedOut,'sections',[(s['mat'],s['ntri'],s['nv'],s['maxinf'],len(s['bonemap'])) for s in m.sections])
    arr(r,'h');r.o+=4
    assert inl==1,'LOD0 not inlined'
    r.o+=2
    ds=r.b[r.o];r.o+=1;es,n,d=bulk(r);m.indices=struct.unpack('<'+('H' if es==2 else 'I')*n,d)
    stride=r.i32();nv=r.i32();es,n,d=bulk(r);m.pos=[struct.unpack_from('<3f',d,i*12) for i in range(n)]
    r.o+=2;ntc=r.i32();nv2=r.i32();full=r.i32();hi=r.i32()
    es,n,d=bulk(r);m.normals=[]
    for i in range(n):
        z=d[i*es+es//2:i*es+es]
        if hi:m.normals.append(tuple(v/32767.5-1 if False else v/32767 for v in struct.unpack_from('<3h',z)))
        else:m.normals.append(tuple(v/127 for v in struct.unpack_from('<3b',z)))   # UE 4.20+: signed bytes
    es,n,d=bulk(r);m.uvs=[]
    for i in range(nv2):
        if full:u,v=struct.unpack_from('<2f',d,i*ntc*8)
        else:u,v=(half(x) for x in struct.unpack_from('<2H',d,i*ntc*4))
        m.uvs.append((u,v))
    r.o+=2;var=r.i32();maxinf=r.i32();nbones=r.i32();nvw=r.i32();b16=r.i32()
    es,n,d=bulk(r)
    if debug:print('verts',nv,nv2,nvw,'uvsets',ntc,'fullUV',full,'hiTangent',hi,'weights variable',var,'maxinf',maxinf,'16bit',b16,'weightbytes',n*es)
    assert nv==nv2==nvw and not var
    per=maxinf*(2 if b16 else 1)+maxinf;m.weights=[]
    for i in range(nvw):
        o=i*per;bi=struct.unpack_from('<'+('H' if b16 else 'B')*maxinf,d,o);o+=maxinf*(2 if b16 else 1)
        w=d[o:o+maxinf];m.weights.append([(bi[k],w[k]) for k in range(maxinf) if w[k]])
    # local bone index -> skeleton bone index via each section's bone map
    m.vbone=[None]*nvw
    for s in m.sections:
        for v in range(s['basev'],s['basev']+s['nv']):
            m.vbone[v]=[(s['bonemap'][b],w/255) for b,w in m.weights[v]]
    return m
if __name__=='__main__':
    m=read(sys.argv[1],True)
    print('tris',len(m.indices)//3,'bounds',[round(x,1) for x in m.bounds])
    print('first bones',[b[0] for b in m.bones[:8]],'skirt bones',sum(1 for b in m.bones if b[0].startswith('skirt')))
    used=set(b for vb in m.vbone if vb for b,_ in vb);print('bones used',sorted(m.bones[i][0] for i in used)[:60])
