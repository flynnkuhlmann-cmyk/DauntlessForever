# SPDX-License-Identifier: AGPL-3.0-only
# render_game.py - preview a game mesh read back from its cooked file, coloured like the armour material roughly does:
# base texture shade x the dye of the dye-mask channel at each vertex UV. Usage: python render_game.py <blend> <tex dir> <dyes json> <out.blend>  (then render it with render2.py)
import bpy,sys,math,json,mathutils,numpy as np
from PIL import Image
blend,texdir,dyes,out=sys.argv[1:5];DY=json.loads(dyes)
bpy.ops.wm.open_mainfile(filepath=blend)
C=np.array(Image.open(texdir+'/elven_chest_c.png').convert('L')).astype(float)/255;D=np.array(Image.open(texdir+'/elven_chest_dmk.png').convert('RGB')).astype(float)/255
ob=bpy.data.objects['armour_female_elven_chest_00'];me=ob.data;uvl=me.uv_layers[0].data
ca=me.color_attributes.new('col','FLOAT_COLOR','CORNER')
for l in me.loops:
    u,v=uvl[l.index].uv;x=int(u*511)%512;y=int((1-v)*511)%512
    m=D[y,x];col=sum(m[i]*np.array(DY[i]) for i in range(3))/max(m.sum(),1e-3)*(0.35+0.65*C[y,x])
    ca.data[l.index].color=(*col,1)
mat=bpy.data.materials.new('game');mat.use_nodes=True;nt=mat.node_tree
bsdf=next(n for n in nt.nodes if n.type=='BSDF_PRINCIPLED');a=nt.nodes.new('ShaderNodeVertexColor');a.layer_name='col'
nt.links.new(a.outputs['Color'],bsdf.inputs['Base Color']);bsdf.inputs['Roughness'].default_value=0.5
me.materials.clear();me.materials.append(mat)
mat.name='dw_game'
bpy.ops.wm.save_as_mainfile(filepath=out)
