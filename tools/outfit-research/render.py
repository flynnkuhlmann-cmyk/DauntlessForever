# SPDX-License-Identifier: AGPL-3.0-only
# render.py - preview renders of a .blend from to_blend.py (Cycles, CPU). Usage: python render.py <file.blend> <out prefix> [pose]
import bpy,sys,math,mathutils
blend,out=sys.argv[1],sys.argv[2];pose=len(sys.argv)>3 and sys.argv[3]=='pose'
bpy.ops.wm.open_mainfile(filepath=blend)
sc=bpy.context.scene;sc.render.engine='CYCLES';sc.cycles.device='CPU';sc.cycles.samples=24;sc.cycles.use_denoising=False
sc.render.resolution_x=800;sc.render.resolution_y=1000;sc.render.film_transparent=False
sc.world=bpy.data.worlds.new('w');sc.world.use_nodes=True;sc.world.node_tree.nodes['Background'].inputs[0].default_value=(0.5,0.55,0.65,1);sc.world.node_tree.nodes['Background'].inputs[1].default_value=0.6
sun=bpy.data.objects.new('sun',bpy.data.lights.new('sun','SUN'));sun.data.energy=3.5;sun.rotation_euler=(math.radians(50),0,math.radians(-30));sc.collection.objects.link(sun)
cols={'p_female_body_mi':(0.85,0.65,0.55,1)}
for m in bpy.data.materials:
    c=cols.get(m.name,(0.25,0.45,0.35,1) if 'randall' in m.name else (0.55,0.5,0.4,1));m.use_nodes=True
    bsdf=next(n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED');bsdf.inputs['Base Color'].default_value=c;bsdf.inputs['Roughness'].default_value=0.6
arm=bpy.data.objects['player_skeleton'];arm.hide_render=True
if pose:
    pb=arm.pose.bones
    for n,ax,a in [('thigh_l','X',-50),('calf_l','X',60),('thigh_r','X',30),('upperarm_r','Z',-60)]:
        if n in pb:pb[n].rotation_mode='XYZ';setattr(pb[n].rotation_euler,ax.lower(),math.radians(a))
for i,(ang,name) in enumerate([(0,'front'),(90,'side')]):
    cam=bpy.data.objects.new('cam',bpy.data.cameras.new('cam'));sc.collection.objects.link(cam);sc.camera=cam
    r=3.4;t=math.radians(ang-90);cam.location=(r*math.cos(t),r*math.sin(t),1.0)
    cam.rotation_euler=(mathutils.Vector((0,0,0.95))-cam.location).to_track_quat('-Z','Y').to_euler()
    cam.data.lens=45;sc.render.filepath=f'{out}_{name}.png';bpy.ops.render.render(write_still=True)
