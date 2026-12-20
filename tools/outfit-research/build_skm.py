# SPDX-License-Identifier: AGPL-3.0-only
# build_skm.py - write a cooked UE 4.26 SkeletalMesh for Dauntless 1.14.7 from a template mesh of the same skeleton and
# a mesh dumped by dump_mesh.py. Everything outside the LOD render data is copied from the template byte for byte
# (properties, materials, reference skeleton, tail); the bounds and the two size fields of the header are updated.
# Every LOD gets the new mesh (one section). Usage: python build_skm.py <template path> <mesh.npz> <material slot> <out path>
import struct,sys,os,numpy as np
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import skm_layout
tpl,npz,slot,out=sys.argv[1],sys.argv[2],int(sys.argv[3]),sys.argv[4]
L,r=skm_layout.layout(tpl);T=r.b;ua=bytearray(open(tpl+'.uasset','rb').read())
D=np.load(npz);pos=D['pos'].astype(np.float32);nrm=D['nrm'];uv=D['uv'];tris=D['tris'];W=D['W'];I=D['I']
nv=len(pos);nt=len(tris)
assert nv<65536
def i32(v):return struct.pack('<i',v)
def u32(v):return struct.pack('<I',v)
def arr16(a,fmt='h'):return i32(len(a))+struct.pack('<%d%s'%(len(a),fmt),*a)
def bulk(es,data):return i32(es)+i32(len(data)//es)+data
nb=len(L['props_parsed']) and None
# bone map: every skeleton bone the weights use
used=sorted(set(int(b) for b,w in zip(I.ravel(),W.ravel()) if w>0))
assert len(used)<=255
local={b:i for i,b in enumerate(used)}
# active bones: used + all their parents
parents=[]
o=L['refskel'];n=struct.unpack_from('<i',T,o)[0];o+=4
for k in range(n):parents.append(struct.unpack_from('<i',T,o+12*k+8)[0])
act=set()
for b in used:
    while b>=0 and b not in act:act.add(b);b=parents[b]
active=sorted(act);required=list(range(n))
# normals and a tangent perpendicular to each (flat UVs: any tangent works)
nrm=nrm/np.maximum(np.linalg.norm(nrm,axis=1,keepdims=True),1e-8)
ref=np.where(np.abs(nrm[:,2:3])<0.9,np.array([[0,0,1.0]]),np.array([[1.0,0,0]]))
tan=np.cross(ref,nrm);tan/=np.linalg.norm(tan,axis=1,keepdims=True)
def pack(v,w):return np.concatenate([np.clip(np.round(v*127),-127,127),np.full((len(v),1),w)],1).astype(np.int8).tobytes()
tx=np.frombuffer(pack(tan,0),dtype=np.int8).reshape(-1,4);tz=np.frombuffer(pack(nrm,127),dtype=np.int8).reshape(-1,4)
tangents=np.concatenate([tx,tz],1).astype(np.int8).tobytes()
uvs=np.array(uv,dtype=np.float16).tobytes()
idx=np.array(tris,dtype=np.uint16).ravel()   # same order as the template's (clockwise in UE space)
wbytes=bytearray()
for v in range(nv):
    bi=[local[int(b)] if w>0 else 0 for b,w in zip(I[v],W[v])];wbytes+=bytes(bi)+bytes(int(w) for w in W[v])
maxinf=int((W>0).sum(1).max())
# duplicated vertices: other vertices at the same position
key=[tuple(np.round(p,3)) for p in pos];groups={}
for i,k in enumerate(key):groups.setdefault(k,[]).append(i)
dupdata=[];dupidx=[]
for i,k in enumerate(key):
    others=[j for j in groups[k] if j!=i];dupidx.append((len(others),len(dupdata)));dupdata+=others
def lod_bytes(d):
    s0=d['sections'][0]
    b=bytearray(T[d['start']:d['start']+2])+i32(0)+i32(1)+arr16(required)
    b+=i32(1)   # one section
    b+=s0['strip']+struct.pack('<h',slot)+i32(0)+u32(nt)+i32(0)+bytes([s0['mask']])+i32(1)+i32(0)+i32(0)
    b+=arr16(used,'H')+i32(nv)+i32(maxinf)+struct.pack('<h',-1)+s0['clothdata']
    if not s0['strip'][1]&2:
        b+=i32(len(dupdata))+struct.pack('<%dI'%len(dupdata),*dupdata)+i32(nv)+b''.join(struct.pack('<2I',a,c) for a,c in dupidx)
    b+=i32(0)   # bDisabled
    b+=arr16(active)
    st=bytearray(d['sstrip'])+bytes([2])+bulk(2,idx.tobytes())
    st+=i32(12)+i32(nv)+bulk(12,pos.tobytes())
    st+=d['vstrip']+i32(1)+i32(nv)+i32(0)+i32(0)+bulk(8,tangents)+bulk(4,uvs)
    st+=d['wstrip']+i32(0)+i32(8)+i32(8*nv)+i32(nv)+i32(0)+bulk(1,bytes(wbytes))
    st+=d['lstrip']+i32(0)
    if not d['lstrip'][0]&2:st+=bulk(4,b'')
    if 'cstrip' in d:st+=d['cstrip']+i32(4)+i32(nv)+bulk(4,b'\xff'*4*nv)
    assert d['sstrip'][1]&1,'template has adjacency data'
    st+=i32(0)   # no skin weight profiles
    return bytes(b+u32(len(st))+st)
lods=L['lods'];first=lods[0]['start'];end=lods[-1]['end']
body=bytearray(T[:first])
# bounds: the box of the template and the new mesh together
o=L['bounds'];ox,oy,oz,ex,ey,ez,rad=struct.unpack_from('<7f',T,o)
lo=np.minimum(pos.min(0),[ox-ex,oy-ey,oz-ez]);hi=np.maximum(pos.max(0),[ox+ex,oy+ey,oz+ez]);c=(lo+hi)/2;e=(hi-lo)/2
body[o:o+28]=struct.pack('<7f',*c,*e,float(np.linalg.norm(e)))
for d in lods:body+=lod_bytes(d)
body+=T[end:]
ue=bytes(body)
total=len(ua)+len(ue)-4
assert struct.unpack_from('<q',ua,169)[0]==len(ua)+len(T)-4 and struct.unpack_from('<q',ua,7806 if len(ua)==7910 else -1)[0]==len(T)-4
struct.pack_into('<q',ua,169,total);struct.pack_into('<q',ua,7806,len(ue)-4)
os.makedirs(os.path.dirname(out),exist_ok=True)
open(out+'.uasset','wb').write(ua);open(out+'.uexp','wb').write(ue)
print('wrote',out,'verts',nv,'tris',nt,'bones',len(used),'active',len(active),'maxinf',maxinf,'uexp',len(ue),'bounds',np.round(c,1),np.round(e,1))
