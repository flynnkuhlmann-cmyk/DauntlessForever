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
       shell('dw_underband',lambda c,v,dv:1.452<=c.z<=1.478 and gw(v,dv,ARM)<0.35,0.0075,0.004,GOLD),shell('dw_bracers',bracer,0.007,0.005,LEATHER),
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

# --- v2 skirt: hugs the hips (offset from the 2D convex hull of the body at each height), flares only near the hem
import numpy as np
def gw_obj(v,prefixes):return sum(g.weight for g in v.groups if vg_index[g.group].startswith(prefixes))
BV=[(v.co.copy(),v) for v in body.data.vertices if gw_obj(v,ARM+('index','middle','ring','pinky','thumb'))<0.05]
def hull2d(pts):
    pts=sorted(set(pts))
    if len(pts)<3:return pts
    def cross(o,a,b):return (a[0]-o[0])*(b[1]-o[1])-(a[1]-o[1])*(b[0]-o[0])
    lo=[];up=[]
    for p in pts:
        while len(lo)>=2 and cross(lo[-2],lo[-1],p)<=0:lo.pop()
        lo.append(p)
    for p in reversed(pts):
        while len(up)>=2 and cross(up[-2],up[-1],p)<=0:up.pop()
        up.append(p)
    return lo[:-1]+up[:-1]
CX,CY=0.0,0.008
def ray_radius(hull,a):
    d=(math.cos(a),math.sin(a));best=0
    for i in range(len(hull)):
        p,q=hull[i],hull[(i+1)%len(hull)]
        ex,ey=q[0]-p[0],q[1]-p[1];den=d[0]*ey-d[1]*ex
        if abs(den)<1e-9:continue
        t=((p[0]-CX)*ey-(p[1]-CY)*ex)/den;u=((p[0]-CX)*d[1]-(p[1]-CY)*d[0])/den
        if t>0 and -1e-6<=u<=1+1e-6:best=max(best,t)
    return best
def section(z):
    pts=[(round(c.x,4),round(c.y,4)) for c,v in BV if abs(c.z-z)<0.012]
    return hull2d(pts)
SEG,RINGS=64,14;z0,z1=1.165,0.925
hulls=[section(z0+(z1-z0)*j/RINGS) for j in range(RINGS+1)]
prof=[]
for j in range(RINGS+1):
    t=j/RINGS
    prof.append([ray_radius(hulls[j],2*math.pi*i/SEG) for i in range(SEG)])
# never narrower than the ring above (the skirt can't tuck between the legs), light smoothing round the ring
for j in range(1,RINGS+1):prof[j]=[max(prof[j][i],prof[j-1][i]) for i in range(SEG)]
for j in range(RINGS+1):
    row=prof[j]
    for _ in range(2):row=[max(row[i],(row[i-1]+row[i]+row[(i+1)%SEG])/3) for i in range(SEG)]
    prof[j]=row
def skirt_r(j,i):
    t=j/RINGS;flare=0.045*max(0,(t-0.45)/0.55)**1.6
    return prof[j][i]+0.007+flare
bm=bmesh.new();grid={}
for j in range(RINGS+1):
    t=j/RINGS;z=z0+(z1-z0)*t
    for i in range(SEG):
        a=2*math.pi*i/SEG;r=skirt_r(j,i)
        zz=z-(0.012*math.sin(5*a+0.7) if j==RINGS else 0)   # uneven, cut hem
        grid[j,i]=bm.verts.new((CX+r*math.cos(a),CY+r*math.sin(a),zz))
for j in range(RINGS):
    for i in range(SEG):bm.faces.new((grid[j,i],grid[j,(i+1)%SEG],grid[j+1,(i+1)%SEG],grid[j+1,i]))
me=bpy.data.meshes.new('dw_skirt');bm.normal_update();bm.to_mesh(me);bm.free()
sk=bpy.data.objects.new('dw_skirt',me);bpy.context.scene.collection.objects.link(sk);me.materials.append(CLOTH)
# gold bands: hip band at the top, trim just above the hem
def ring(name,j0,j1,out,material,zoff=0.0):
    bm=bmesh.new();g={}
    for jj,(j,dz) in enumerate(((j0,0.004),(j1,-0.004))):
        for i in range(SEG):
            a=2*math.pi*i/SEG;r=skirt_r(j,i)+out;z=z0+(z1-z0)*j/RINGS+dz+zoff
            if j==RINGS:z-=0.012*math.sin(5*a+0.7)
            g[jj,i]=bm.verts.new((CX+r*math.cos(a),CY+r*math.sin(a),z))
    for i in range(SEG):bm.faces.new((g[0,i],g[0,(i+1)%SEG],g[1,(i+1)%SEG],g[1,i]))
    m=bpy.data.meshes.new(name);bm.normal_update();bm.to_mesh(m);bm.free()
    o=bpy.data.objects.new(name,m);bpy.context.scene.collection.objects.link(o);m.materials.append(material);return o
band=ring('dw_hipband',0,1,0.004,GOLD)
hem=ring('dw_hemtrim',RINGS-1,RINGS,0.003,GOLD,0.0)
# teal bead fringe along the hem
bm=bmesh.new()
for i in range(0,SEG*2):
    a=2*math.pi*i/(SEG*2);j=RINGS;r=(skirt_r(j,i//2)+skirt_r(j,(i//2+i%2)%SEG))/2+0.004
    z=z1-0.012*math.sin(5*a+0.7)-0.016
    bmesh.ops.create_icosphere(bm,subdivisions=1,radius=0.0055,matrix=mathutils.Matrix.Translation((CX+r*math.cos(a),CY+r*math.sin(a),z)))
m=bpy.data.meshes.new('dw_beads');bm.to_mesh(m);bm.free()
beads=bpy.data.objects.new('dw_beads',m);bpy.context.scene.collection.objects.link(beads);m.materials.append(TEAL)
# front panel: lies on the skirt front, hangs below the hem
bm=bmesh.new();rows=[];iF=SEG*3//4   # angle -90 deg = front
for j in range(19):
    t=j/18;z=z0-0.01-(z0-0.01-0.76)*t
    jj=min(RINGS,int(round((z0-z)/(z0-z1)*RINGS))) if z>=z1 else RINGS
    base=skirt_r(jj,iF)+0.006+(0.02*((z1-z)/(z1-0.76)) if z<z1 else 0)
    w=0.05-0.008*t
    rows.append([bm.verts.new((x,CY-base-0.0*abs(x),z)) for x in (-w,-w/2,0,w/2,w)])
for j in range(18):
    for i in range(4):bm.faces.new((rows[j][i],rows[j][i+1],rows[j+1][i+1],rows[j+1][i]))
m=bpy.data.meshes.new('dw_panel');bm.normal_update();bm.to_mesh(m);bm.free()
pn=bpy.data.objects.new('dw_panel',m);bpy.context.scene.collection.objects.link(pn);m.materials.append(LINEN)
# weights: near the hips copy the body's own weights (nearest body vertex), lower down blend into the skirt bones
kd=mathutils.kdtree.KDTree(len(body.data.vertices))
for v in body.data.vertices:kd.insert(v.co,v.index)
kd.balance()
def body_w(p):
    co,idx,d=kd.find(p);v=body.data.vertices[idx]
    return {vg_index[g.group]:g.weight for g in v.groups if g.weight>0.001}
for ob in (sk,band,hem,beads,pn):
    for v in ob.data.vertices:
        p=v.co;s=max(0,min(1,(1.13-p.z)/0.09))      # 0 at the hips, 1 from just below the crotch
        w={}
        if s<1:
            for n,x in body_w(p).items():w[n]=w.get(n,0)+x*(1-s)
        if s>0:
            for n,x in skirt_weights(p).items():w[n]=w.get(n,0)+x*s
        tot=sum(w.values()) or 1
        for n,x in w.items():
            if x/tot>0.002:(ob.vertex_groups.get(n) or ob.vertex_groups.new(name=n)).add([v.index],x/tot,'REPLACE')
for ob,th in ((sk,0.0035),(band,0.006),(hem,0.004),(pn,0.003)):
    s=ob.modifiers.new('solid','SOLIDIFY');s.thickness=th;s.offset=0 if ob is not sk else -1
    bpy.context.view_layer.objects.active=ob;bpy.ops.object.modifier_apply(modifier='solid')
for ob in (sk,band,hem,beads,pn):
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
chest=join('dw_chest',[get('dw_top'),get('dw_collar'),get('dw_skirt'),get('dw_hipband'),get('dw_hemtrim'),get('dw_beads'),get('dw_panel'),get('dw_underband')])
get('dw_bracers').name='dw_arms';get('dw_ankles').name='dw_legs'
for o in (chest,get('dw_arms'),get('dw_legs')):
    print(o.name,'verts',len(o.data.vertices),'tris',sum(len(p.vertices)-2 for p in o.data.polygons),'groups',len(o.vertex_groups),'materials',[m.name for m in o.data.materials])
bpy.ops.wm.save_as_mainfile(filepath=out)
