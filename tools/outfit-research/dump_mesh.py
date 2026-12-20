# SPDX-License-Identifier: AGPL-3.0-only
# dump_mesh.py - write one skinned mesh object of a .blend as game-space arrays (.npz): UE cm, Y mirrored back.
# Each material gets one UV point (a flat spot of the template's textures), given as JSON {material: [u, v]}.
# Usage: python dump_mesh.py <file.blend> <object> <uvmap.json> <out.npz>
import bpy,sys,json,numpy as np
blend,obname,uvjson,out=sys.argv[1:5];UVS=json.load(open(uvjson))
bpy.ops.wm.open_mainfile(filepath=blend)
arm=bpy.data.objects['player_skeleton'];bones=[b.name for b in arm.data.bones]
ob=bpy.data.objects[obname];me=ob.data
# triangulate a copy
import bmesh
bm=bmesh.new();bm.from_mesh(me);bmesh.ops.triangulate(bm,faces=bm.faces);bm.to_mesh(me);bm.free();me.update()
gname={g.index:g.name for g in ob.vertex_groups}
nv=len(me.vertices);pos=np.zeros((nv,3));nrm=np.zeros((nv,3));uv=np.zeros((nv,2));mat=np.full(nv,-1)
for v in me.vertices:pos[v.index]=(v.co.x*100,-v.co.y*100,v.co.z*100);nrm[v.index]=(v.normal.x,-v.normal.y,v.normal.z)
tris=[]
for p in me.polygons:
    m=me.materials[p.material_index].name
    for vi in p.vertices:
        if mat[vi]>=0 and mat[vi]!=p.material_index:raise SystemExit('vertex shared between materials')
        mat[vi]=p.material_index;uv[vi]=UVS[m]
    tris.append(tuple(p.vertices))
W=np.zeros((nv,8),dtype=np.int32);I=np.zeros((nv,8),dtype=np.int32)
for v in me.vertices:
    gs=sorted(((g.weight,bones.index(gname[g.group])) for g in v.groups if g.weight>0 and gname[g.group] in bones),reverse=True)[:8]
    if not gs:gs=[(1.0,bones.index('pelvis'))]
    t=sum(w for w,_ in gs);q=[int(round(w/t*255)) for w,_ in gs];q[0]+=255-sum(q)
    for k,((w,b),qq) in enumerate(zip(gs,q)):W[v.index,k]=qq;I[v.index,k]=b
np.savez(out,pos=pos,nrm=nrm,uv=uv,tris=np.array(tris,dtype=np.int64),W=W,I=I,mat=mat)
print('dumped',obname,'verts',nv,'tris',len(tris),'max influences',int((W>0).sum(1).max()),'materials',[m.name for m in me.materials])
