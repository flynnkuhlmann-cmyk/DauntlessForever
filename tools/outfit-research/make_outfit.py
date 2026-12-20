# SPDX-License-Identifier: AGPL-3.0-only
# make_outfit.py - first test outfit for 1.14.7 (feminine body): halter top, collar, belt, wrap skirt with front panel,
# bracers, ankle wraps. Original design. Body-hugging parts are shells cut from the body itself (so they keep its skin
# weights); the skirt is skinned to the game's skirt_* bones. Usage: python make_outfit.py <in.blend> <out.blend>
import bpy,bmesh,sys,math,mathutils
src,out=sys.argv[1],sys.argv[2]
bpy.ops.wm.open_mainfile(filepath=src)
arm=bpy.data.objects['player_skeleton'];body=bpy.data.objects['female_basic_skin_00']
for o in list(bpy.data.objects):
    if o.name.startswith('armour_'):bpy.data.objects.remove(o)
def mat(name,rgb,rough=0.6,metal=0.0):
    m=bpy.data.materials.get(name) or bpy.data.materials.new(name);m.use_nodes=True
    b=next(n for n in m.node_tree.nodes if n.type=='BSDF_PRINCIPLED')
    b.inputs['Base Color'].default_value=(*rgb,1);b.inputs['Roughness'].default_value=rough;b.inputs['Metallic'].default_value=metal
    m.diffuse_color=(*rgb,1);return m
CLOTH=mat('dw_cloth',(0.035,0.03,0.035),0.55);GOLD=mat('dw_gold',(0.75,0.55,0.22),0.3,1.0)
TEAL=mat('dw_teal',(0.05,0.55,0.5),0.25);LINEN=mat('dw_linen',(0.75,0.7,0.6),0.7);LEATHER=mat('dw_leather',(0.18,0.1,0.06),0.6)
vg_index={g.index:g.name for g in body.vertex_groups}
def wsum(v,prefixes):return sum(g.weight for g in v.groups if vg_index[g.group].startswith(prefixes))
def shell(name,keep,offset,thick,material):
    ob=body.copy();ob.data=body.data.copy();ob.name=name;ob.data.name=name;bpy.context.scene.collection.objects.link(ob)
    ob.data.materials.clear();ob.data.materials.append(material)
    bm=bmesh.new();bm.from_mesh(ob.data);dv=bm.verts.layers.deform.active
    keepv={v.index for v in bm.verts if keep(v.co,v,dv)}
    bmesh.ops.delete(bm,geom=[f for f in bm.faces if not all(v.index in keepv for v in f.verts)],context='FACES')
    bmesh.ops.delete(bm,geom=[v for v in bm.verts if not v.link_faces],context='VERTS')
    bm.normal_update()
    for v in bm.verts:v.co+=v.normal*offset
    bm.to_mesh(ob.data);bm.free()
    if hasattr(ob.data,'has_custom_normals') and ob.data.has_custom_normals:
        bpy.context.view_layer.objects.active=ob;bpy.ops.mesh.customdata_custom_splitnormals_clear()
    s=ob.modifiers.new('solid','SOLIDIFY');s.thickness=thick;s.offset=1;s.use_rim=True
    bpy.context.view_layer.objects.active=ob;bpy.ops.object.modifier_apply(modifier='solid')
    for p in ob.data.polygons:p.use_smooth=True
    return ob
def gw(v,dv,prefixes):
    d=v[dv];return sum(w for gi,w in d.items() if vg_index[gi].startswith(prefixes))
ARM=('upperarm','clavicle','lowerarm','hand','elbow')
# --- halter top: cups over the chest, a keyhole at the centre, a thin band round the back, two straps to the collar
def top(c,v,dv):
    x,y,z=c
    if gw(v,dv,ARM)>0.35:return False
    if y<0.0:
        if 1.455<=z<=1.605-0.35*max(0,0.045-abs(x)):return True
        sx=0.072-(z-1.615)*0.45
        return 1.60<=z<=1.70 and abs(abs(x)-sx)<0.022
    return 1.47<=z<=1.515
# --- collar: a band round the base of the neck
def collar(c,v,dv):return 1.675<=c.z<=1.75 and math.hypot(c.x,c.y-0.015)<0.085
# --- belt: a band round the hips
def belt(c,v,dv):return 1.20<=c.z<=1.25 and abs(c.x)<0.22 and gw(v,dv,('thigh',))<0.6
# --- bracers: forearm, a little above the wrist to below the elbow
def bracer(c,v,dv):
    return gw(v,dv,('lowerarm',))>0.5 and gw(v,dv,('hand',))<0.2 and gw(v,dv,('elbow','upperarm'))<0.3
def ankle(c,v,dv):return 0.10<=c.z<=0.20 and gw(v,dv,('calf','foot'))>0.5
parts=[shell('dw_top',top,0.004,0.003,CLOTH),shell('dw_collar',collar,0.009,0.006,TEAL),
       shell('dw_belt',belt,0.024,0.007,GOLD),shell('dw_bracers',bracer,0.007,0.005,LEATHER),
       shell('dw_ankles',ankle,0.006,0.004,LEATHER)]
# --- skirt and front panel, skinned to the skirt chains
B=arm.data.bones
chains={(s,c):[B[f'skirt_{s}_0{c}_0{i}'].head_local.copy() for i in range(6)] for s in 'lr' for c in range(1,5)}
def chain_angle(k):h=chains[k][0];return math.atan2(h.y,h.x)
keys=sorted(chains,key=chain_angle);angs=[chain_angle(k) for k in keys]
def skirt_weights(p):
    a=math.atan2(p.y,p.x);out={}
    # the two neighbouring chains by angle
    for i in range(len(keys)):
        a0,a1=angs[i],angs[(i+1)%len(keys)]
        span=(a1-a0)%(2*math.pi);t=((a-a0)%(2*math.pi))
        if t<=span:
            for k,w in ((keys[i],1-t/span),(keys[(i+1)%len(keys)],t/span)):
                zs=[h.z for h in chains[k]]
                # along the chain by height
                if p.z>=zs[0]:out['pelvis']=out.get('pelvis',0)+w;continue
                for j in range(5):
                    if zs[j]>=p.z>=zs[j+1]:
                        u=(zs[j]-p.z)/(zs[j]-zs[j+1])
                        for jj,ww in ((j,1-u),(j+1,u)):
                            n=f'skirt_{k[0]}_0{k[1]}_0{jj}';out[n]=out.get(n,0)+w*ww
                        break
                else:
                    n=f'skirt_{k[0]}_0{k[1]}_05';out[n]=out.get(n,0)+w
            break
    # the waistband stays on the pelvis
    top=1.215;blend=max(0,min(1,(top-p.z)/0.06))
    out={k:v*blend for k,v in out.items()};out['pelvis']=out.get('pelvis',0)+(1-blend)
    return out
def body_radius(z,ang):
    best=0.05
    for v in body.data.vertices:
        if abs(v.co.z-z)<0.02 and gw_obj(v,('thigh','pelvis','spine'))>0.3:
            a=math.atan2(v.co.y,v.co.x)
            if abs((a-ang+math.pi)%(2*math.pi)-math.pi)<0.25:best=max(best,math.hypot(v.co.x,v.co.y))
    return best
def gw_obj(v,prefixes):return sum(g.weight for g in v.groups if vg_index[g.group].startswith(prefixes))
SEG,RINGS=56,12;z0,z1=1.205,0.93
me=bpy.data.meshes.new('dw_skirt');bm=bmesh.new()
rad={}
for j in range(RINGS+1):
    z=z0+(z1-z0)*j/RINGS
    for i in range(SEG):rad[j,i]=body_radius(min(z,1.19),2*math.pi*i/SEG)
# smooth the body radius round the waist so the skirt hangs cleanly
for j in range(RINGS+1):
    row=[rad[j,i] for i in range(SEG)]
    for _ in range(3):row=[max(row[i],sum(row[(i+k)%SEG] for k in range(-3,4))/7) for i in range(SEG)]
    for i in range(SEG):rad[j,i]=row[i]
grid={}
for j in range(RINGS+1):
    t=j/RINGS;z=z0+(z1-z0)*t
    for i in range(SEG):
        a=2*math.pi*i/SEG
        r=max(rad[j,i],rad[min(j,3),i])+0.012+0.07*t*t   # clear the thighs, flare towards the hem
        # wrap: the left front panel overlaps the right a little
        if -0.5*math.pi-0.35<a-2*math.pi<-0.5*math.pi+0.05 or -0.5*math.pi-0.35<a<-0.5*math.pi+0.05:r+=0.006
        grid[j,i]=bm.verts.new((r*math.cos(a),r*math.sin(a),z-0.015*t*math.sin(3*a)))
for j in range(RINGS):
    for i in range(SEG):
        # an open slit at the front left, above the knee
        a=2*math.pi*(i+0.5)/SEG;ad=math.degrees(a)
        bm.faces.new((grid[j,i],grid[j,(i+1)%SEG],grid[j+1,(i+1)%SEG],grid[j+1,i]))
bm.normal_update();bm.to_mesh(me);bm.free()
sk=bpy.data.objects.new('dw_skirt',me);bpy.context.scene.collection.objects.link(sk);me.materials.append(CLOTH)
# front panel: hangs from the belt in front, below the hem
me2=bpy.data.meshes.new('dw_panel');bm=bmesh.new();rows=[]
for j in range(15):
    t=j/14;z=1.20-(1.20-0.76)*t;w=0.055-0.01*t
    y=-(max(body_radius(min(z,1.19),-0.5*math.pi),body_radius(1.06,-0.5*math.pi))+0.012+0.07*min(t*1.6,1)**2+0.012)
    rows.append([bm.verts.new((x,y,z)) for x in (-w,-w/2,0,w/2,w)])
for j in range(14):
    for i in range(4):bm.faces.new((rows[j][i],rows[j][i+1],rows[j+1][i+1],rows[j+1][i]))
bm.normal_update();bm.to_mesh(me2);bm.free()
pn=bpy.data.objects.new('dw_panel',me2);bpy.context.scene.collection.objects.link(pn);me2.materials.append(LINEN)
for ob in (sk,pn):
    for v in ob.data.vertices:
        for n,w in skirt_weights(v.co).items():
            if w>0.001:(ob.vertex_groups.get(n) or ob.vertex_groups.new(name=n)).add([v.index],w,'REPLACE')
    s=ob.modifiers.new('solid','SOLIDIFY');s.thickness=0.004;s.offset=0
    bpy.context.view_layer.objects.active=ob;bpy.ops.object.modifier_apply(modifier='solid')
    for p in ob.data.polygons:p.use_smooth=True
    parts.append(ob)
# gold hem trim on the skirt: a thin ring just above the hem
for ob in parts:
    ob.parent=arm
    if not ob.modifiers.get('Armature'):
        m=ob.modifiers.get('Armature') or ob.modifiers.new('Armature','ARMATURE');m.object=arm
# chest piece = top, collar, belt, skirt, panel (Dauntless puts the skirt on the chest); arms = bracers; legs = ankles
def join(name,obs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs:o.select_set(True)
    bpy.context.view_layer.objects.active=obs[0];bpy.ops.object.join();obs[0].name=name;obs[0].data.name=name;return obs[0]
get=lambda n:bpy.data.objects[n]
chest=join('dw_chest',[get('dw_top'),get('dw_collar'),get('dw_belt'),get('dw_skirt'),get('dw_panel')])
get('dw_bracers').name='dw_arms';get('dw_ankles').name='dw_legs'
for o in (chest,get('dw_arms'),get('dw_legs')):
    print(o.name,'verts',len(o.data.vertices),'tris',sum(len(p.vertices)-2 for p in o.data.polygons),'groups',len(o.vertex_groups),'materials',[m.name for m in o.data.materials])
bpy.ops.wm.save_as_mainfile(filepath=out)
