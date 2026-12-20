# SPDX-License-Identifier: AGPL-3.0-only
# export_fbx.py - one FBX per piece (with the skeleton) for import into a UE 4.26 project. Usage: python export_fbx.py <in.blend> <out dir>
import bpy,sys,os
src,out=sys.argv[1],sys.argv[2];bpy.ops.wm.open_mainfile(filepath=src)
arm=bpy.data.objects['player_skeleton']
for name in ['female_basic_skin_00','dw_chest','dw_arms','dw_legs']:
    ob=bpy.data.objects[name];bpy.ops.object.select_all(action='DESELECT');arm.select_set(True);ob.select_set(True)
    bpy.context.view_layer.objects.active=arm
    bpy.ops.export_scene.fbx(filepath=os.path.join(out,name+'.fbx'),use_selection=True,object_types={'ARMATURE','MESH'},
        add_leaf_bones=False,bake_anim=False,apply_scale_options='FBX_SCALE_ALL',mesh_smooth_type='FACE',use_armature_deform_only=False)
    print('exported',name)
