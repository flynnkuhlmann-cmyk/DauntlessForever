# SPDX-License-Identifier: AGPL-3.0-only
# render2.py - preview renders that keep the outfit's own materials; optional test pose with world-space rotations.
# Usage: python render2.py <file.blend> <out.png> [pose]
import bpy,sys,math,mathutils
from PIL import Image
blend,out=sys.argv[1],sys.argv[2];pose=len(sys.argv)>3 and sys.argv[3]=='pose'
bpy.ops.wm.open_mainfile(filepath=blend)
sc=bpy.context.scene;sc.render.engine='CYCLES';sc.cycles.device='CPU';sc.cycles.samples=32;sc.cycles.use_denoising=False
sc.render.resolution_x=600;sc.render.resolution_y=900
sc.world=bpy.data.worlds.new('w');sc.world.use_nodes=True
bg=sc.world.node_tree.nodes['Background'];bg.inputs[0].default_value=(0.45,0.5,0.6,1);bg.inputs[1].default_value=0.7
sun=bpy.data.objects.new('sun',bpy.data.lights.new('sun','SUN'));sun.data.energy=3.5;sun.rotation_euler=(math.radians(50),0,math.radians(-30));sc.collection.objects.link(sun)
for m in bpy.data.materials:
    if m.name.startswith('dw_'):continue
    m.use_nodes=True;b=next(n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED')
    b.inputs['Base Color'].default_value=(0.8,0.6,0.5,1);b.inputs['Roughness'].default_value=0.55
arm=bpy.data.objects['player_skeleton'];arm.hide_render=True
if pose:
    def rot(n,axis,deg):
        pb=arm.pose.bones[n];R=mathutils.Matrix.Rotation(math.radians(deg),3,axis);L=pb.bone.matrix_local.to_3x3()
        pb.rotation_mode='QUATERNION';pb.rotation_quaternion=(L.inverted()@R@L).to_quaternion()
    rot('thigh_l','X',55);rot('calf_l','X',-70);rot('thigh_r','X',-25);rot('upperarm_r','Y',-50);rot('lowerarm_r','X',60);rot('spine_02','Z',15)
shots=[]
for ang in (0,35,90,180):
    cam=bpy.data.objects.new('cam',bpy.data.cameras.new('cam'));sc.collection.objects.link(cam);sc.camera=cam
    r=3.3;t=math.radians(ang-90);cam.location=(r*math.cos(t),r*math.sin(t),1.1)
    cam.rotation_euler=(mathutils.Vector((0,0,0.98))-cam.location).to_track_quat('-Z','Y').to_euler();cam.data.lens=50
    f=f'{out}_{ang}.png';sc.render.filepath=f;bpy.ops.render.render(write_still=True);shots.append(f)
ims=[Image.open(f).convert('RGB') for f in shots];w,h=ims[0].size;c=Image.new('RGB',(w*len(ims),h))
for i,im in enumerate(ims):c.paste(im,(i*w,0))
c.save(out)
