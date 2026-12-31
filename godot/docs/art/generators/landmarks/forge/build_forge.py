import bpy,sys,math,random,json,struct
from mathutils import Vector
from pathlib import Path
from collections import defaultdict
R=Path(__file__).resolve().parent
BASE=Path(sys.argv[-1]) if '--' in sys.argv else R.parent/'base'
TEX=BASE/'assets/architecture/textures'
rng=random.Random(92173)
bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
for d in list(bpy.data.materials):bpy.data.materials.remove(d)
def extract(path,key,relative):
 b=path.read_bytes(); j=json.loads(b[20:20+struct.unpack_from('<I',b,12)[0]])
 out={}
 for m in j['materials']:
  p=m.get('pbrMetallicRoughness',{})
  maps={}
  for k,o in [('base',p.get('baseColorTexture')),('orm',p.get('metallicRoughnessTexture')),('normal',m.get('normalTexture'))]:
   if o:maps[k]=Path(j['images'][j['textures'][o['index']]['source']]['uri']).name
  if len(maps)==3:out[m['name']]=maps
 return out
maps=extract(BASE/'assets/architecture/Cottage.glb','',None)|extract(BASE/'assets/fortifications/FortWall.glb','',None)
maps['Full clay roof']={'base':'aac0f4e742a2cce21afb.jpg','normal':'e6b364661f6c3045bf52.jpg','orm':'dc86408a71ded3d94b1f.jpg'}
def pbr(name,source,rough=.8):
 m=bpy.data.materials.new(name);m.use_nodes=True
 n=m.node_tree.nodes;l=m.node_tree.links;p=n.get('Principled BSDF');p.inputs['Roughness'].default_value=rough
 for key,fn in maps[source].items():
  im=bpy.data.images.load(str(TEX/fn),check_existing=True);im.name=fn
  im.colorspace_settings.name='sRGB' if key=='base' else 'Non-Color'
  t=n.new('ShaderNodeTexImage');t.image=im
  if key=='base':l.new(t.outputs['Color'],p.inputs['Base Color'])
  elif key=='normal':
   norm=n.new('ShaderNodeNormalMap');norm.inputs['Strength'].default_value=.55;l.new(t.outputs['Color'],norm.inputs['Color']);l.new(norm.outputs[0],p.inputs['Normal'])
  else:
   sep=n.new('ShaderNodeSeparateColor');l.new(t.outputs['Color'],sep.inputs[0]);l.new(sep.outputs['Green'],p.inputs['Roughness']);l.new(sep.outputs['Blue'],p.inputs['Metallic'])
   group=bpy.data.node_groups.get('glTF Material Output') or bpy.data.node_groups.new('glTF Material Output','ShaderNodeTree')
   if not group.interface.items_tree:group.interface.new_socket(name='Occlusion',in_out='INPUT',socket_type='NodeSocketFloat')
   node=n.new('ShaderNodeGroup');node.node_tree=group;l.new(sep.outputs['Red'],node.inputs['Occlusion'])
 m['source_images']=json.dumps(maps[source]);return m
def solid(name,c,rough,metal=0):
 m=bpy.data.materials.new(name);m.use_nodes=True;p=m.node_tree.nodes.get('Principled BSDF');p.inputs['Base Color'].default_value=(*c,1);p.inputs['Roughness'].default_value=rough;p.inputs['Metallic'].default_value=metal;return m
MAT={
 'stone':pbr('Forge - full masonry','Mortar and full masonry - shared blocks'),
 'ashlar':pbr('Forge - dressed block','Dressed limestone - shared ashlar'),
 'oak':pbr('Forge - worn oak','Weathered oak - shared beam'),
 'plaster':pbr('Forge - lime plaster','Aged lime render'),
 'roof':pbr('Forge - unglazed clay full roof','Full clay roof'),
 'tile':pbr('Forge - individually fired clay tiles','Unglazed clay roof'),
 'iron':solid('Forge - dark aged iron',(.075,.067,.058),.62,.75),
 'leather':solid('Forge - leather',(.12,.068,.035),.92),
 'coal':solid('Forge - charcoal',(.033,.029,.026),.98),
 'water':solid('Forge - dark water',(.035,.075,.067),.24,.05),
}
class Mesh:
 def __init__(self):self.v=[];self.f=[];self.uv=[]
 def add(self,v,faces,scale=1,axis=None,custom_uv=None):
  i=len(self.v);self.v.extend(v)
  for face in faces:
   self.f.append(tuple(i+a for a in face));pts=[Vector(v[a]) for a in face]
   n=(pts[1]-pts[0]).cross(pts[2]-pts[0]);k=max(range(3),key=lambda j:abs(n[j]))
   a,b=([1,2],[0,2],[0,1])[k]
   self.uv.append([custom_uv[k] for k in face] if custom_uv else [(p[a]*scale,p[b]*scale) for p in pts])
 def object(self,name,mat):
  mesh=bpy.data.meshes.new(name);mesh.from_pydata(self.v,[],self.f);mesh.update()
  u=mesh.uv_layers.new(name='Texcoord')
  for poly,pts in zip(mesh.polygons,self.uv):
   for lid,p in zip(poly.loop_indices,pts):u.data[lid].uv=p
  x=bpy.data.objects.new(name,mesh);bpy.context.collection.objects.link(x);mesh.materials.append(mat);return x
def build(low):
 meshes=defaultdict(Mesh);coll=[]
 def prism(mat,poly,lo,hi,axis=2,scale=1):
  n=len(poly);other=[j for j in range(3) if j!=axis]
  def p(co,h):
   l=[0.,0.,0.];l[other[0]],l[other[1]],l[axis]=co[0],co[1],h;return tuple(l)
  v=[p(co,h) for h in [lo,hi] for co in poly]
  fs=[tuple(reversed(range(n))),tuple(range(n,n*2))]+[(i,(i+1)%n,(i+1)%n+n,i+n) for i in range(n)]
  # determinant flips for axis1
  if axis==1:fs=[tuple(reversed(f)) for f in fs]
  meshes[mat].add(v,fs,scale)
 def block(mat,c,s,bevel=.035,scale=1):
  x,y,z=c;w,d,h=[a/2 for a in s];b=min(bevel,w*.3,d*.3,h*.3)
  p=[(-w+b,-d),(w-b,-d),(w,-d+b),(w,d-b),(w-b,d),(-w+b,d),(-w,d-b),(-w,-d+b)]
  rings=[]
  for z0,k in [(-h,.94),(-h+b,1),(h-b,1),(h,.94)] if not low and b>.005 else [(-h,1),(h,1)]:
   rings.extend([(x+a*k,y+c*k,z+z0) for a,c in p])
  n=8;N=len(rings)//n
  fs=[tuple(reversed(range(n))),tuple((N-1)*n+i for i in range(n))]
  for j in range(N-1):
   fs.extend([(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i) for i in range(n)])
  meshes[mat].add(rings,fs,scale)
 def beam(mat,a,b,w,d=None):
  # oriented octagonal rectangular cross section
  a,b=Vector(a),Vector(b);t=(b-a).normalized();u=t.cross(Vector((0,0,1)))
  if u.length<.05:u=t.cross(Vector((0,1,0)))
  u.normalize();v=t.cross(u).normalized();d=d or w;w/=2;d/=2;k=min(w,d)*.15
  p=[(-w+k,-d),(w-k,-d),(w,-d+k),(w,d-k),(w-k,d),(-w+k,d),(-w,d-k),(-w,-d+k)]
  vv=[tuple(c+u*i+v*j) for c in [a,b] for i,j in p];fs=[tuple(reversed(range(8))),tuple(range(8,16))]+[(i,(i+1)%8,(i+1)%8+8,i+8) for i in range(8)]
  if mat=='oak':
   # Single-plank photo crop: longitudinal direction follows grain and excludes dark seam.
   mm=meshes[mat];i=len(mm.v);mm.v.extend(vv);length=(b-a).length
   for f in fs:
    mm.f.append(tuple(i+k for k in f))
    if len(f)==4:
     mm.uv.append([(.25,.05),(.86,.05),(.86,.05+length*.85),(.25,.05+length*.85)])
    else: mm.uv.append([(.35+(p[k%8][0]/max(w,.01))*.24,.5+(p[k%8][1]/max(d,.01))*.4) for k in f])
  else:meshes[mat].add(vv,fs,1.8)
 def cyl(mat,c,r,h,n=12,inner=0):
  if low:n=max(6,n//2)
  x,y,z=c;v=[];fs=[]
  for zz,rr in [(z-h/2,r),(z+h/2,r)]+([(z+h/2,inner),(z-h/2+.055,inner)] if inner else []):
   v.extend([(x+math.cos(i*math.tau/n)*rr,y+math.sin(i*math.tau/n)*rr,zz) for i in range(n)])
  fs=[tuple(reversed(range(n)))]
  for j in range(len(v)//n-1):
   fs.extend([(j*n+i,j*n+(i+1)%n,(j+1)*n+(i+1)%n,(j+1)*n+i) for i in range(n)])
  fs.append(tuple((len(v)//n-1)*n+i for i in range(n)))
  meshes[mat].add(v,fs,1.4)
 def collision(n,c,s):coll.append({'name':n,'center':[c[0],c[2],-c[1]],'size':[s[0],s[2],s[1]]})
 # foundation, floor and stone apron 
 block('stone',(0,0,-.225),(5.5,4.9,.48),.055,.75);collision('ForgeFloor',(0,0,-.234),(5.5,4.9,.45))
 if not low:
  for row in range(10):
   y=-2.2+row*.48
   for j in range(11):
    x=-2.5+j*.5
    block('ashlar',(x,y,.023),(rng.uniform(.43,.48),rng.uniform(.41,.46),.016),.035,1.1)
 # side and rear walls — open front, full body with geometric ashlar base
 for sx in [-1,1]:
  block('stone',(sx*2.52,0,.49),(.38,4.6,.96),.045)
  block('plaster',(sx*2.52,0,1.78),(.22,4.6,1.56),.028,.7)
  collision('ForgeSide'+str(sx),(sx*2.52,0,1.35),(.38,4.6,2.7))
  for j in range(5 if not low else 3):
   y=-1.9+j*(.95 if not low else 1.9)
   beam('oak',(sx*2.66,y,.9),(sx*2.66,y,2.62),.13)
  for z in [1.01,2.57]:beam('oak',(sx*2.65,-2.36,z),(sx*2.65,2.36,z),.17)
  for j in range(2):
   y0=-2.0+j*2.02;beam('oak',(sx*2.67,y0,1.03),(sx*2.67,y0+1.6,2.55),.13)
 block('stone',(0,2.27,.49),(5.3,.32,.96),.045)
 block('plaster',(0,2.27,1.82),(5.3,.23,1.61),.025,.7)
 collision('ForgeBack',(0,2.27,1.35),(5.3,.32,2.7))
 for x in [-2.4,-1.2,0,1.2,2.4]:
  beam('oak',(x,2.41,.94),(x,2.41,2.66),.14)
 for z in [1,2.62]:beam('oak',(-2.66,2.40,z),(2.66,2.40,z),.18)
 for x in [-2.52,2.52]:
  block('stone',(x,-2.12,.28),(.48,.48,.53),.025)
  beam('oak',(x,-2.12,.55),(x,-2.12,2.82),.25)
  collision('ForgeFrontPost'+str(x),(x,-2.12,1.4),(.45,.45,2.8))
  beam('oak',(x,-2.12,1.95),(x*.68,-2.12,2.73),.15)
 # roof truss, gable, front entrance clear
 for y in [-2.3,-.4,1.9]:
  beam('oak',(-2.68,y,2.65),(2.68,y,2.65),.23)
  for sx in [-1,1]:beam('oak',(sx*2.74,y,2.66),(0,y,4.05),.19)
  beam('oak',(0,y,2.68),(0,y,4.0),.17)
 # rear gable closed, front open decorative central plank
 prism('plaster',[(-2.56,2.65),(2.56,2.65),(0,3.98)],2.14,2.32,axis=1,scale=.65)
 for x in [-1.6,0,1.6]:
  beam('oak',(x,2.40,2.67),(x,2.40,4.02-abs(x)*.5),.13)
 # continuous sloping roof with separate rows of hand-made tiles (high)
 for sx in [-1,1]:
  poly=[(0,4.10),(sx*2.93,2.61),(sx*2.93,2.51),(0,3.99)]
  if sx==-1:poly.reverse()
  prism('roof',poly,-2.70,2.63,axis=1,scale=.85)
  beam('oak',(sx*2.86,-2.69,2.57),(sx*2.86,2.63,2.57),.22,.13)
  if not low:
   # Barrel-shaped shingle tiles: scalloped transverse profile and overlapping rows.
   # The crop occupies just the central clean clay face, not the dark edge.
   # Per-tile small deterministic UV and curvature variations instead of bands.
   for row in range(12):
    x0=2.92-row*.244
    x1=max(0.0,x0-.342)
    if row==11:x1=0
    for j in range(24):
     y0=-2.69+j*.229-(.112 if row%2 else 0)
     y1=min(2.63,y0+.226)
     y0=max(-2.70,y0)
     if y1-y0<.04:continue
     width=y1-y0
     yy=[y0,y0+width*.13,y0+width*.38,y0+width*.62,y0+width*.87,y1]
     curve=[0,.030,.057,.058,.032,0]
     lift=(row%3)*.008+rng.uniform(-.003,.009)
     verts=[];uv=[]
     u0=.26+rng.uniform(-.05,.05);u1=.90+rng.uniform(-.05,.05)
     v0=rng.uniform(.02,.16);v1=.91-rng.uniform(0,.1)
     for x,edge in [(x0,0),(x1,1)]:
      for iz,y in enumerate(yy):
       z=4.127-x*.50+curve[iz]+lift+(.012 if edge==0 else .004)
       verts.append((sx*x,y,z));uv.append((u0+(u1-u0)*iz/5,v0 if edge==0 else v1))
     verts += [(x,y,z-.045) for x,y,z in verts]
     uv+=uv[:]
     fs=[]
     for k in range(5):fs.extend([(k,k+6,k+7,k+1),(k+1+12,k+7+12,k+6+12,k+12),(k,k+1,k+13,k+12),(k+6,k+18,k+19,k+7)])
     fs.extend([(0,12,18,6),(5,11,23,17)])
     if sx==-1:fs=[tuple(reversed(f)) for f in fs]
     meshes['tile'].add(verts,fs,1,custom_uv=uv)
 # individual terracotta ridge covers, overlapping slightly; no open roof seams
 for i in range(18 if not low else 6):
  n=18 if not low else 6; y0=-2.74+i*5.39/n;y1=min(2.65,y0+5.39/n+.015)
  poly=[(-.14,4.11),(-.10,4.18),(-.04,4.22),(.04,4.22),(.10,4.18),(.14,4.11),(.10,4.10),(0,4.18),(-.10,4.10)]
  prism('roof',poly,y0,y1,axis=1,scale=1.25)
 # roof iron signs: no weapons, traditional hammer motif as static prop
 beam('oak',(2.48,-2.18,2.24),(2.48,-2.62,2.24),.12)
 block('oak',(2.48,-2.62,1.94),(.35,.07,.45),.035,2)
 beam('iron',(2.37,-2.67,1.83),(2.55,-2.67,2.02),.047)
 block('iron',(2.56,-2.67,2.05),(.16,.055,.08),.018)
 # Furnace masonry alcove at rear left: no functional internals; fire socket only
 block('stone',(-1.72,1.28,.48),(1.54,1.32,.92),.04)
 block('ashlar',(-1.72,1.28,.96),(1.57,1.34,.17),.045)
 # horseshoe alcove visible from front, sides and back not a solid block
 for x in [-2.33,-1.11]:block('stone',(x,1.54,1.38),(.29,.83,.76),.035)
 block('stone',(-1.72,1.91,1.4),(1.52,.23,.76),.03)
 # arch voussoirs
 for j in range(11 if not low else 7):
  n=11 if not low else 7;a=math.pi*j/n;b=math.pi*(j+1)/n
  pts=[(-1.72+math.cos(a)*.56,1.55+math.sin(a)*.56),(-1.72+math.cos(b)*.56,1.55+math.sin(b)*.56),(-1.72+math.cos(b)*.74,1.55+math.sin(b)*.74),(-1.72+math.cos(a)*.74,1.55+math.sin(a)*.74)]
  prism('ashlar',pts,.97,1.86,axis=1,scale=1.3)
 # sloping ashlar hood and strongly readable masonry frame
 prism('stone',[(-2.45,2.18),(-.99,2.18),(-1.29,2.67),(-2.13,2.67)],1.00,1.94,axis=1,scale=1)
 block('ashlar',(-1.72,.96,2.22),(1.48,.13,.165),.035,1.25)
 for x in [-2.33,-1.11]:
  for z in [1.12,1.37,1.62]:
   block('ashlar',(x,.96,z),(.30,.16,.23),.035,1.3)
 block('coal',(-1.72,1.78,1.45),(1.06,.035,.68),.009)
 block('iron',(-1.72,1.30,1.025),(1.05,.60,.05),.015)
 # dark soot panel is only within alcove, not structural geometry
 block('coal',(-1.72,1.76,1.86),(.76,.035,.28),.012)
 block('stone',(-1.72,1.62,3.48),(.82,.75,2.38),.045)
 block('ashlar',(-1.72,1.62,4.69),(.94,.88,.15),.025)
 # charcoal bed – decoration
 for j in range(35 if not low else 10):
  x=-1.72+rng.uniform(-.45,.45);y=1.31+rng.uniform(-.24,.25)
  block('coal',(x,y,1.085),(rng.uniform(.065,.13),rng.uniform(.065,.14),.08),.02)
 collision('ForgeHearth',(-1.72,1.35,1.05),(1.58,1.41,2.1))
 # bellows silhouette, leather lobes between timber plates, decorative prop at rear right of alcove
 for z,k,ma in [(.99,1,'oak'),(1.09,.92,'leather'),(1.2,.86,'leather'),(1.29,.98,'oak')]:
  poly=[(-.3*k,-.20*k),(.24*k,-.17*k),(.38*k,.06*k),(.20*k,.28*k),(-.21*k,.34*k),(-.37*k,.17*k)]
  prism(ma,[(x+.15,y+1.87) for x,y in poly],z,z+.07,axis=2,scale=2)
 beam('oak',(.19,1.72,.25),(.19,1.72,1.03),.17)
 collision('ForgeBellows',(.15,1.9,.68),(.78,.72,1.4))
 # anvil: distinctive taper silhouette, stone/wood base, forged iron shape
 cyl('oak',(-1.70,-.31,.42),.34,.80,18)
 # layered silhouette with asymmetric horn, decorative no dimensions for manufacture
 for z,s in [(.82,(.48,.35,.13)),(.96,(.30,.26,.23)),(1.12,(.63,.37,.12))]:block('iron',(-1.70,-.31,z),s,.025,1.8)
 prism('iron',[(-2.02,-.48),(-2.02,-.14),(-2.27,-.23),(-2.36,-.31),(-2.27,-.39)],1.08,1.19,scale=2)
 block('iron',(-1.39,-.31,1.13),(.23,.36,.13),.025);collision('ForgeAnvil',(-1.77,-.31,.64),(1.19,.74,1.17))
 # Right bench from planks, mortise legs, shelf and tools
 for y in [.81,1.25,1.69,2.04]:block('oak',(1.83,y,.96),(1.21,.41,.13),.03,1.7)
 for x in [1.35,2.3]:
  for y in [.83,2.04]:beam('oak',(x,y,.025),(x,y,.89),.13)
 for x in [1.35,2.3]:beam('oak',(x,.83,.39),(x,2.04,.39),.11)
 block('oak',(1.83,1.43,.45),(1.17,1.31,.08),.02,1.8)
 for i in range(5):
  x=1.3+i*.22;beam('iron',(x,1.0,1.08),(x+.07,1.6,1.08),.035)
 for x in [1.4,1.85,2.15]:
  beam('oak',(x,1.77,1.06),(x+.10,1.48,1.06),.045)
  beam('iron',(x-.08,1.79,1.06),(x+.10,1.79,1.06),.08)
 for i in range(4):block('iron',(1.47+i*.22,1.65,.53),(.15,.55,.09),.02)
 collision('ForgeBench',(1.83,1.43,.59),(1.23,1.66,1.04))
 # tub and barrel with staves rings and recessed water
 cyl('oak',(1.84,-.23,.45),.45,.86,20,inner=.38)
 cyl('water',(1.84,-.23,.77),.375,.035,20)
 for z in [.26,.64]:cyl('iron',(1.84,-.23,z),.464,.047,20,inner=.45)
 if not low:
  for i in range(20):
   a=math.tau*i/20;beam('oak',(1.84+.447*math.cos(a),-.23+.447*math.sin(a),.12),(1.84+.447*math.cos(a),-.23+.447*math.sin(a),.86),.045)
 collision('ForgeWaterTub',(1.84,-.23,.50),(.96,.96,.80))
 # stored stock at far right front; keeps wide central path
 block('oak',(2.04,-1.48,.34),(.74,.67,.65),.025)
 for i in range(4):block('iron',(1.83+i*.13,-1.48,.66),(.09,.58,.10),.012)
 collision('ForgeStock',(2.04,-1.48,.4),(.76,.71,.66))
 # small wall shelf and pegs
 for x in [-2.32,2.32]:
  block('oak',(x,.40,1.73),(.30,.75,.10),.015)
  for y in [.18,.52]:beam('oak',(x*1.05,y,1.45),(x,y,1.72),.08)
 # join by material; normals outward via recalc mesh
 objs=[]
 import bmesh
 for name,m in meshes.items():
  ob=m.object(('LOD1_' if low else 'LOD0_')+name,MAT[name]);bm=bmesh.new();bm.from_mesh(ob.data);bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(ob.data);bm.free();objs.append(ob)
 # glTF
 bpy.ops.object.select_all(action='DESELECT')
 for ob in objs:ob.select_set(True)
 fn='Forge_LOD1.glb' if low else 'Forge.glb'
 bpy.ops.export_scene.gltf(filepath=str(R/fn),export_format='GLB',use_selection=True,export_yup=True,export_apply=True)
 return objs,coll
high,coll=build(False);low,_=build(True)
for ob in low:ob.hide_set(True);ob.hide_render=True
bpy.ops.object.select_all(action='DESELECT')
for ob in high:ob.select_set(True)
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=str(R/'Forge.blend'))
(R/'collision.json').write_text(json.dumps(coll,indent=2))
(R/'sockets.json').write_text(json.dumps({'fire':[ -1.72,1.12,-1.30 ],'entrance':[0,.03,2.25],'anvil':[-1.7,1.2,.31]},indent=2))
(R/'materials.json').write_text(json.dumps({m.name:json.loads(m['source_images']) for m in MAT.values() if 'source_images' in m},indent=2))
print('FORGE_GENERATED',len(high),len(low),len(coll))
