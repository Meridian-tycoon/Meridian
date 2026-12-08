import bpy, bmesh, sys
import os; D=os.path.dirname(os.path.abspath(__file__))+"/"
sc=bpy.context.scene
for o in list(bpy.data.objects): bpy.data.objects.remove(o)
me=bpy.data.meshes.new("EarthMesh")
me.from_pydata([(-2,-1,0),(2,-1,0),(2,1,0),(-2,1,0)],[],[(0,1,2,3)]); uvl=me.uv_layers.new(name="UV")
for i,c in enumerate([(0,0),(1,0),(1,1),(0,1)]): uvl.data[i].uv=c
ob=bpy.data.objects.new("Earth",me); sc.collection.objects.link(ob)
mat=bpy.data.materials.new("EarthMat"); mat.use_nodes=True; ob.data.materials.append(mat)
nt=mat.node_tree; N=nt.nodes; Lk=nt.links; N.clear()
def n(t,**k):
    x=N.new(t)
    for a,b in k.items(): setattr(x,a,b)
    return x
uv=n("ShaderNodeTexCoord")
def img(name):
    i=bpy.data.images.load(D+name,check_existing=True); i.colorspace_settings.name="Non-Color"
    t=n("ShaderNodeTexImage"); t.image=i; t.interpolation="Cubic"; Lk.new(uv.outputs["UV"],t.inputs[0]); return t
mask,coast,inland=img("mask.png"),img("coast.png"),img("inland.png")
sep=n("ShaderNodeSeparateXYZ"); Lk.new(uv.outputs["UV"],sep.inputs[0])
def M(op,a,b=0.0,clamp=False):
    m=n("ShaderNodeMath",operation=op); m.use_clamp=clamp
    for i,v in enumerate((a,b)):
        if isinstance(v,(int,float)): m.inputs[i].default_value=v
        else: Lk.new(v,m.inputs[i])
    return m.outputs[0]
lat=M("SUBTRACT",M("MULTIPLY",sep.outputs[1],180),90)
alat=M("ABSOLUTE",lat)
lon=M("MULTIPLY",M("SUBTRACT",sep.outputs[0],0.5),6.2831853)
la=M("MULTIPLY",lat,0.0174533)
cz=n("ShaderNodeCombineXYZ")
Lk.new(M("MULTIPLY",M("COSINE",la),M("COSINE",lon)),cz.inputs[0]);Lk.new(M("MULTIPLY",M("COSINE",la),M("SINE",lon)),cz.inputs[1]);Lk.new(M("SINE",la),cz.inputs[2])
P=cz.outputs[0]
def noise(scale,detail,rough):
    t=n("ShaderNodeTexNoise"); t.inputs["Scale"].default_value=scale; t.inputs["Detail"].default_value=detail; t.inputs["Roughness"].default_value=rough
    Lk.new(P,t.inputs["Vector"]); return t.outputs[0]
n1=noise(2.2,12,0.62); n2=noise(7,10,0.55); n3=noise(28,8,0.5)
def ramp(fac,stops):
    r=n("ShaderNodeValToRGB"); cr=r.color_ramp
    cr.elements[0].position=stops[0][0]; cr.elements[0].color=(*stops[0][1],1)
    cr.elements[1].position=stops[-1][0]; cr.elements[1].color=(*stops[-1][1],1)
    for p,c in stops[1:-1]:
        e=cr.elements.new(p); e.color=(*c,1)
    Lk.new(fac,r.inputs[0]); return r.outputs[0]
def rgb(c):
    r=n("ShaderNodeRGB"); r.outputs[0].default_value=(*c,1); return r.outputs[0]
def mix(f,a,b):
    m=n("ShaderNodeMix",data_type="RGBA"); Lk.new(f,m.inputs[0]); Lk.new(a,m.inputs[6]); Lk.new(b,m.inputs[7]); return m.outputs[2]
band=M("SUBTRACT",1.0,M("ABSOLUTE",M("DIVIDE",M("SUBTRACT",alat,24),13)),clamp=True)
dry=M("ADD",M("MULTIPLY",band,0.75),M("MULTIPLY",M("SUBTRACT",inland.outputs[0],0.75),0.9))
dry=M("ADD",M("ADD",dry,0.05),M("MULTIPLY",M("SUBTRACT",n1,0.5),1.0),clamp=True)
veg=ramp(dry,[(0.0,(0.03,0.12,0.03)),(0.4,(0.09,0.21,0.05)),(0.55,(0.40,0.40,0.20)),(0.72,(0.70,0.55,0.32)),(1.0,(0.86,0.72,0.50))])
cold=M("DIVIDE",M("SUBTRACT",M("ADD",alat,M("MULTIPLY",n2,8)),54),12,clamp=False)
coldc=M("MINIMUM",M("MAXIMUM",cold,0),1)
landc=mix(coldc,veg,rgb((0.36,0.35,0.30)))
mnt=M("MULTIPLY",M("ABSOLUTE",M("SUBTRACT",n2,0.5)),0.9)
landc=mix(mnt,landc,ramp(n3,[(0,(0.20,0.17,0.14)),(1,(0.52,0.47,0.40))]))
ice=M("GREATER_THAN",M("ADD",alat,M("MULTIPLY",n2,6)),73)
landc=mix(ice,landc,ramp(n3,[(0,(0.84,0.89,0.94)),(1,(0.98,0.99,1.0))]))
depth=ramp(M("ADD",coast.outputs[0],M("MULTIPLY",n1,0.12)),[(0.0,(0.008,0.03,0.09)),(0.55,(0.015,0.07,0.17)),(0.9,(0.03,0.20,0.30)),(1.0,(0.07,0.33,0.40))])
icesea=M("GREATER_THAN",alat,M("ADD",79,M("MULTIPLY",n2,6)))
ocean=mix(icesea,depth,ramp(n3,[(0,(0.78,0.85,0.91)),(1,(0.92,0.95,0.98))]))
col=mix(M("GREATER_THAN",mask.outputs[0],0.5),ocean,landc)
em=n("ShaderNodeEmission"); Lk.new(col,em.inputs[0])
out=n("ShaderNodeOutputMaterial"); Lk.new(em.outputs[0],out.inputs[0])
bi=bpy.data.images.new("EarthBake",4096,2048)
bt=n("ShaderNodeTexImage"); bt.image=bi; N.active=bt
sc.view_settings.view_transform="Standard"; sc.render.engine="CYCLES"; sc.cycles.samples=4
ob.select_set(True); bpy.context.view_layer.objects.active=ob
bpy.ops.object.bake(type="EMIT",margin=4)
bi.filepath_raw=D+"earth_albedo.png"; bi.file_format="PNG"; bi.save()
bpy.ops.wm.save_as_mainfile(filepath=D+"meridian_earth.blend")
print("BAKED")
