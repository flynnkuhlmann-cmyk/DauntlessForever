# SPDX-License-Identifier: AGPL-3.0-only
# to_blend.py - build a .blend from cooked 1.14.7 skeletal meshes: the player skeleton as an armature, each mesh skinned to it.
# UE is left-handed, Z up, centimetres: Blender gets (x, -y, z) in metres. The exact UE bind pose of every bone is kept in
# the bone's custom property "ue_local" (quat xyzw, translation, scale) for the trip back to the game.
import sys,os,math,json
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import bpy,mathutils
import skm
root,out=sys.argv[1],sys.argv[2];paths=sys.argv[3:]
bpy.ops.wm.read_factory_settings(use_empty=True)
meshes=[(p,skm.read(os.path.join(root,p))) for p in paths]
ref=meshes[0][1]
for p,m in meshes: assert [b[0] for b in m.bones]==[b[0] for b in ref.bones],'different skeleton: '+p
S=mathutils.Matrix.Diagonal((1,-1,1,1))
def ue_mat(t):
    qx,qy,qz,qw,tx,ty,tz,sx,sy,sz=t
    M=mathutils.Quaternion((qw,qx,qy,qz)).to_matrix().to_4x4()
    M=M@mathutils.Matrix.Diagonal((sx,sy,sz,1));M.translation=(tx,ty,tz);return M
G=[]
for i,(n,par) in enumerate(ref.bones):
    L=ue_mat(ref.pose[i]);G.append(L if par<0 else G[par]@L)
arm_data=bpy.data.armatures.new('player_skeleton');arm=bpy.data.objects.new('player_skeleton',arm_data)
bpy.context.scene.collection.objects.link(arm);bpy.context.view_layer.objects.active=arm
bpy.ops.object.mode_set(mode='EDIT')
eb=[]
for i,(n,par) in enumerate(ref.bones):
    W=S@G[i]@S;W.translation*=0.01
    b=arm_data.edit_bones.new(n);head=W.translation;b.head=head
    b.tail=head+W.to_3x3()@mathutils.Vector((0,0.03,0))   # short bone along local +Y (mirrored X axis)
    b.matrix=W
    if par>=0:b.parent=eb[par]
    eb.append(b)
bpy.ops.object.mode_set(mode='OBJECT')
for i,(n,par) in enumerate(ref.bones):arm_data.bones[n]['ue_local']=list(ref.pose[i])
for p,m in meshes:
    name=os.path.basename(p)
    verts=[(x*0.01,-y*0.01,z*0.01) for x,y,z in m.pos]
    # UE front faces are clockwise; the Y mirror turns them counter-clockwise, which is Blender's front: keep the order
    faces=[(m.indices[i],m.indices[i+1],m.indices[i+2]) for i in range(0,len(m.indices),3)]
    me=bpy.data.meshes.new(name);me.from_pydata(verts,[],faces);me.update()
    uv=me.uv_layers.new(name='UVMap')
    for poly in me.polygons:
        for li in poly.loop_indices:
            u,v=m.uvs[me.loops[li].vertex_index];uv.data[li].uv=(u,1-v)
    me.normals_split_custom_set_from_vertices([(x,-y,z) for x,y,z in m.normals])
    ob=bpy.data.objects.new(name,me);bpy.context.scene.collection.objects.link(ob)
    for slot,mat in m.materials:
        mt=bpy.data.materials.get(mat) or bpy.data.materials.new(mat);me.materials.append(mt)
    for s in m.sections:
        for f in range(s['base']//3,s['base']//3+s['ntri']):me.polygons[f].material_index=s['mat']
    groups={}
    for v,vb in enumerate(m.vbone):
        for bi,w in vb:
            bn=ref.bones[bi][0]
            g=groups.get(bn) or ob.vertex_groups.new(name=bn);groups[bn]=g;g.add([v],w,'ADD')
    mod=ob.modifiers.new('Armature','ARMATURE');mod.object=arm;ob.parent=arm
    ob['ue_source']=p;ob['ue_materials']=json.dumps(m.materials)
bpy.ops.wm.save_as_mainfile(filepath=out)
print('saved',out,[os.path.basename(p) for p,_ in meshes])
