import bpy, math, random, json, struct, sys
from pathlib import Path
from mathutils import Vector
args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
SCRIPT=Path(__file__).resolve().parent
BASE=Path(args[0]).resolve() if args else SCRIPT.parent/'base'
ROOT=Path(args[1]).resolve() if len(args)>1 else SCRIPT
ROOT.mkdir(parents=True,exist_ok=True)
R=random.Random(1487)
MAPS={
'stone': ['ad4e67f2100fe508116f','092afaf61bc50517cee2','11aa9abaf69cf7cf3c53'],
'mortar':['3852b4a60e0f62d2914c','52350ed4b577c9fd6b03','23da19a147a3425ddff9'],
'plaster':['73abffef4f875462fbe7','4d11552658659d941bfe','5996a56794c8ea662b68'],
'timber':['a2dbdab42fd5f87fca6d','b6fb84ab8a1db1a3c984','cd660f9e4b6cec832974'],
'tile':['e0208891ac1e86f160e9','d41898a08fdfec14ae06','a12368334fc4398ec083'],
'roof':['aac0f4e742a2cce21afb','e6b364661f6c3045bf52','dc86408a71ded3d94b1f'],
}
C={'stone':(.40,.37,.31),'mortar':(.47,.43,.38),'plaster':(.74,.67,.53),'timber':(.25,.16,.11),'tile':(.47,.18,.09),'roof':(.36,.14,.08),'iron':(.105,.11,.105),'glass':(.10,.15,.13),'red':(.29,.035,.025),'gold':(.6,.40,.09),'cream':(.70,.62,.44)}
def mat(k):
 m=bpy.data.materials.new(k);m.diffuse_color=(*C[k],1);m.use_nodes=True;n=m.node_tree.nodes;l=m.node_tree.links;p=n.get('Principled BSDF');p.inputs['Base Color'].default_value=(*C[k],1);p.inputs['Roughness'].default_value=.80 if k!='glass' else .50;p.inputs['Metallic'].default_value=.65 if k in ['iron','gold'] else 0
 for i,h in enumerate(MAPS.get(k,[])):
  im=bpy.data.images.load(str(BASE/'assets/architecture/textures'/(h+'.jpg')),check_existing=True);tex=n.new('ShaderNodeTexImage');tex.image=im
  if i==0:l.new(tex.outputs['Color'],p.inputs['Base Color'])
  elif i==1:
   im.colorspace_settings.name='Non-Color';no=n.new('ShaderNodeNormalMap');no.inputs['Strength'].default_value=.4;l.new(tex.outputs['Color'],no.inputs['Color']);l.new(no.outputs['Normal'],p.inputs['Normal'])
  else:
   im.colorspace_settings.name='Non-Color';sep=n.new('ShaderNodeSeparateColor');l.new(tex.outputs['Color'],sep.inputs['Color']);l.new(sep.outputs['Green'],p.inputs['Roughness'])
 return m
class Batch:
 def __init__(self):self.parts={}
 def face(self,k,verts,uv=None):
  verts=[tuple(x) for x in verts]
  n=(Vector(verts[1])-Vector(verts[0])).cross(Vector(verts[2])-Vector(verts[0]))
  if n.length<1e-8:return
  q=self.parts.setdefault(k,[[],[],[]]);i=len(q[0]);q[0]+=verts;q[1].append(tuple(range(i,i+len(verts))))
  if uv is None:
   a=max(range(3),key=lambda j:abs(n[j]));axes=[i for i in range(3) if i!=a];s=1.6 if k in ['stone','mortar','plaster'] else 1.2
   uv=[(v[axes[0]]/s,v[axes[1]]/s) for v in verts]
  q[2].append(uv)
 def solid(self,k,a,b):
  self.face(k,list(reversed(a)));self.face(k,b)
  for i in range(len(a)):
   j=(i+1)%len(a);self.face(k,[a[i],a[j],b[j],b[i]])
 def box(self,k,c,s,bevel=.012):
  x,y,z=c;w,d,h=s;q=min(bevel,w*.15,d*.15)
  p=[(-w/2+q,-d/2),(w/2-q,-d/2),(w/2,-d/2+q),(w/2,d/2-q),(w/2-q,d/2),(-w/2+q,d/2),(-w/2,d/2-q),(-w/2,-d/2+q)]
  self.solid(k,[(x+a,y+b,z-h/2) for a,b in p],[(x+a,y+b,z+h/2) for a,b in p])
 def beam(self,k,a,b,w,dep=None):
  a,b=Vector(a),Vector(b);d=b-a
  if d.length<1e-6:return
  q=d.normalized();r=Vector((0,0,1))
  if abs(q.dot(r))>.98:r=Vector((1,0,0))
  u=q.cross(r).normalized();v=q.cross(u).normalized();x=w/2;y=(dep or w)/2;c=min(x,y)*.15
  p=[(-x+c,-y),(x-c,-y),(x,-y+c),(x,y-c),(x-c,y),(-x+c,y),(-x,y-c),(-x,-y+c)]
  aa=[a+u*px+v*py for px,py in p];bb=[b+u*px+v*py for px,py in p]
  self.face(k,list(reversed(aa)));self.face(k,bb)
  for i in range(8):
   j=(i+1)%8;self.face(k,[aa[i],aa[j],bb[j],bb[i]],[(0,0),(.25,0),(.25,d.length/1.5),(0,d.length/1.5)])
 def finish(self,name):
  for k,(vs,fs,uvs) in self.parts.items():
   mesh=bpy.data.meshes.new(name+'_'+k);mesh.from_pydata(vs,[],fs);mesh.update();uv=mesh.uv_layers.new(name='UVMap')
   for p,pcoords in zip(mesh.polygons,uvs):
    for idx,co in zip(p.loop_indices,pcoords):uv.data[idx].uv=co
   o=bpy.data.objects.new(name+'_'+k,mesh);bpy.context.collection.objects.link(o);mesh.materials.append(mat(k));bpy.context.view_layer.objects.active=o;o.select_set(True)
   bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.mesh.remove_doubles(threshold=.00005);bpy.ops.mesh.normals_make_consistent(inside=False);bpy.ops.object.mode_set(mode='OBJECT');o.select_set(False)
COL=[]
def collider(name,c,s):COL.append({'name':name,'center':[round(c[0],4),round(c[2],4),round(-c[1],4)],'size':[round(s[0],4),round(s[2],4),round(s[1],4)]})
def solidbox(b,k,name,c,s):b.box(k,c,s);collider(name,c,s)
W=6.30;D=6.70;HW=W/2;HD=D/2
GROUND=.015;TOP=3.12;EAVE=5.32;RIDGE=7.68
poly=[(-HW,-HD),(HW,-HD),(HW,HD),(-HW,HD)]
def side(i):
 a=Vector((*poly[i],0));c=Vector((*poly[(i+1)%4],0));t=(c-a).normalized();n=Vector((t.y,-t.x,0));L=(c-a).length
 return (lambda u,z,d=0:tuple(a+t*u+n*d+Vector((0,0,z)))),L
def rect(b,k,pt,u,v,lo,hi,d=-.03,th=.28):
 b.solid(k,[pt(u,lo,d-th),pt(v,lo,d-th),pt(v,hi,d-th),pt(u,hi,d-th)],[pt(u,lo,d),pt(v,lo,d),pt(v,hi,d),pt(u,hi,d)])
def façade(b,i,lod):
 pt,L=side(i)
 # Lower floor real wall apertures. Central entrance clear 1.80 x 2.25 m, pointed head above.
 ops=[(L/2-.90,L/2+.90,-.45,2.38,'door')] if i==0 else []
 for u in ([1.22,L-1.22] if i in [0,2] else [1.50,L-1.50]):
  ops.append((u-.48,u+.48,1.22,2.55,'window'))
 # Nonoverlapping grid panel partition.
 xs=sorted(set([0,L]+[x for o in ops for x in o[:2]]));zs=sorted(set([-.45,TOP]+[x for o in ops for x in o[2:4]]))
 for u,v in zip(xs,xs[1:]):
  for lo,hi in zip(zs,zs[1:]):
   if any(u>=o[0]-1e-6 and v<=o[1]+1e-6 and lo>=o[2]-1e-6 and hi<=o[3]+1e-6 for o in ops):continue
   rect(b,'mortar',pt,u,v,lo,hi,-.03,.30)
   if lod:continue
   zz=lo
   while zz<hi-.02:
    hh=min(.28,hi-zz);xx=u
    while xx<v-.02:
     ww=min(R.uniform(.36,.64),v-xx)
     if v-xx-ww<.12:ww=v-xx
     if ww>.065 and hh>.065:rect(b,'stone',pt,xx+.014,xx+ww-.014,zz+.012,zz+hh-.012,.018,.065)
     xx+=ww
    zz+=hh
 for u,v,lo,hi,k in ops:
  if k=='window':
   # stone portal recess and deeply-set glazing, lead bars and wood inner frames
   for x in [u,v]:
    b.beam('stone',pt(x,lo,.025),pt(x,hi,.025),.13,.37)
   for z in [lo,hi]:
    b.beam('stone',pt(u-.09,z,.035),pt(v+.09,z,.035),.15,.42)
   rect(b,'glass',pt,u+.045,v-.045,lo+.045,hi-.04,-.23,.05)
   for x in [u+.10,(u+v)/2,v-.10]:b.beam('timber',pt(x,lo+.03,-.20),pt(x,hi-.03,-.20),.045,.065)
   for z in [lo+.42,hi-.39]:b.beam('iron',pt(u+.05,z,-.19),pt(v-.05,z,-.19),.028,.03)
  else:
   # jambs with pointed Gothic lintel and tessellated archivolt; open approach.
   for x in [u,v]:
    b.beam('stone',pt(x-.075 if x==u else x+.075,.02,.025),pt(x-.075 if x==u else x+.075,hi,.025),.15,.37)
   # two rising arcs represented by sculpted voussoirs
   mid=(u+v)/2
   points=[(u,hi),(u+.22,hi+.27),(mid-.32,hi+.48),(mid,hi+.68),(mid+.32,hi+.48),(v-.22,hi+.27),(v,hi)]
   for (x,z),(q,r) in zip(points,points[1:]):
    b.beam('stone',pt(x,z,.08),pt(q,r,.08),.18,.32)
   # solid spandrels above rectangular opening, arch decorative above 2.38
   rect(b,'timber',pt,u,v,2.38,2.45,-.08,.22)
 # heavy cornice stringcourse
 b.beam('stone',pt(0,TOP,.04),pt(L,TOP,.04),.19,.28)
 # upper timber-frame panels with paired recessed windows
 lo=TOP+.56;hi=EAVE-.32;wins=[(.27*L-.47,.27*L+.47),(.73*L-.47,.73*L+.47)]
 xs=sorted([0,L]+[x for p in wins for x in p]);zs=[TOP,lo,hi,EAVE]
 for u,v in zip(xs,xs[1:]):
  for z,r in zip(zs,zs[1:]):
   if any(u>=p[0]-1e-6 and v<=p[1]+1e-6 and z==lo for p in wins):continue
   rect(b,'plaster',pt,u,v,z,r,-.055,.23)
 for x in [0,L*.50,L]:
  b.beam('timber',pt(x,TOP,.025),pt(x,EAVE,.025),.17,.20)
 for z in [TOP,lo,EAVE]:b.beam('timber',pt(0,z,.025),pt(L,z,.025),.19,.20)
 for u,v in wins:
  for x in [u,v]:b.beam('timber',pt(x,lo-.05,.02),pt(x,hi+.05,.02),.14,.20)
  for z in [lo,hi]:b.beam('timber',pt(u-.08,z,.035),pt(v+.08,z,.035),.14,.27)
  rect(b,'glass',pt,u+.05,v-.05,lo+.05,hi-.05,-.23,.05)
  for x in [u+.33,(u+v)/2,v-.33]:b.beam('iron',pt(x,lo+.03,-.20),pt(x,hi-.03,-.20),.034,.035)
  for z in [lo+.42,hi-.42]:b.beam('iron',pt(u+.03,z,-.20),pt(v-.03,z,-.20),.026,.03)
  # open shutters
  for x,y in [(u-.31,u-.045),(v+.045,v+.31)]:
   rect(b,'timber',pt,x,y,lo+.035,hi-.035,.065,.05)
   for z in [lo+.22,hi-.20]:b.beam('iron',pt(x,z,.09),pt(y,z,.09),.047,.04)
 for a,c in [(0,wins[0][0]-.35),(wins[0][1]+.35,L*.5),(L*.5,wins[1][0]-.35),(wins[1][1]+.35,L)]:
  if c-a>.18:b.beam('timber',pt(a+.04,TOP+.12,.025),pt(c-.04,EAVE-.10,.025),.12,.15)
def roof(b,lod):
 # roof ridge along depth, stepped stone gables extend above tiled roof.
 for sx in [-1,1]:
  a=Vector((sx*(HW+.18),-HD-.18,EAVE-.13));bb=Vector((sx*(HW+.18),HD+.18,EAVE-.13));c=Vector((0,HD+.18,RIDGE));d=Vector((0,-HD-.18,RIDGE))
  n=(bb-a).cross(d-a).normalized()
  if n.z<0:n=-n
  b.solid('roof',[tuple(v-n*.12) for v in [a,bb,c,d]],[a,bb,c,d])
  if not lod:
   def at(u,t):return a.lerp(bb,u).lerp(d.lerp(c,u),t)
   rows=16;cols=28
   for row in range(rows):
    t0=row/rows;t1=min(1,(row+1.12)/rows)
    xs=[0]+[(j+(.5 if row%2 else 1))/cols for j in range(cols) if 0<(j+(.5 if row%2 else 1))/cols<1]+[1]
    for u,v in zip(xs,xs[1:]):
     p,q,r,s=at(u+.001,t0),at(v-.001,t0),at(v-.001,t1),at(u+.001,t1)
     m=(p+q)*.5+n*.042;z=(r+s)*.5+n*.025
     b.face('tile',[p+n*.016,m,z,s+n*.005],[(0,0),(.5,0),(.5,1),(0,1)])
     b.face('tile',[m,q+n*.016,r+n*.005,z],[(.5,0),(1,0),(1,1),(.5,1)])
  b.beam('timber',a,bb,.15,.14)
 # stepped stone gable front/back, actual envelope closed
 for sy in [-1,1]:
  y=sy*(HD+.06)
  for j in range(5):
   half=HW-(j*.58);z0=EAVE+j*.52
   b.box('mortar',(0,y,z0+.26),(2*half,.33,.52))
   b.box('stone',(0,y,z0+.50),(2*half+.15,.43,.10))
  b.box('stone',(0,y,RIDGE+.18),(1.05,.42,.49))
  # small blind decorative pointed attic recess as dark panel on stone, not walkable
  b.box('glass',(0,y+sy*.19,6.20),(.48,.07,.82))
  b.beam('stone',(-.30,y+sy*.24,5.75),(-.30,y+sy*.24,6.42),.10,.14)
  b.beam('stone',(.30,y+sy*.24,5.75),(.30,y+sy*.24,6.42),.10,.14)
  b.beam('stone',(-.30,y+sy*.24,6.42),(0,y+sy*.24,6.75),.11,.14)
  b.beam('stone',(.30,y+sy*.24,6.42),(0,y+sy*.24,6.75),.11,.14)
 # chimney
 b.box('stone',(1.0,1.75,7.1),(.58,.58,1.65));b.box('stone',(1.0,1.75,7.94),(.71,.71,.18))
def arms(b):
 # original fictional town arms: ochre shield with red field and 3 golden towers.
 y=-HD-.255;z=4.25;pts=[(-.51,z+.47),(.51,z+.47),(.44,z-.12),(0,z-.53),(-.44,z-.12)]
 b.solid('gold',[(x,y+.05,v) for x,v in pts],[(x,y-.025,v) for x,v in pts])
 pts2=[(x*.88,z+(v-z)*.88) for x,v in pts]
 b.solid('red',[(x,y-.021,v) for x,v in pts2],[(x,y-.043,v) for x,v in pts2])
 for x in [-.24,0,.24]:
  b.box('gold',(x,y-.055,z-.02),(.135,.045,.36))
  for xx in [x-.06,x+.06]:b.box('gold',(xx,y-.055,z+.18),(.05,.045,.10))
 b.beam('gold',(-.32,y-.06,z-.19),(.32,y-.06,z-.19),.065,.045)
def furniture(b,lod):
 # Reception desk at rear, free central approach and side passage.
 def table(name,x,y,w,d,h):
  b.box('timber',(x,y,h),(w,d,.12))
  for xx in [x-w*.37,x+w*.37]:
   for yy in [y-d*.31,y+d*.31]:b.box('timber',(xx,yy,h*.48),(.12,.12,h*.88))
  collider(name,(x,y,h/2),(w,d,h+.06))
 table('council_desk',0,2.12,2.5,.74,.92)
 # ledger and rolled papers
 b.box('cream',(-.4,2.02,.999),(.43,.29,.04));b.box('red',(-.4,2.02,.976),(.46,.31,.025))
 for x in [.25,.44]:b.beam('cream',(x,2.0,.99),(x,2.28,.99),.075)
 for x in [-2.30,2.30]:
  b.box('timber',(x,.65,.47),(.62,2.12,.11))
  for y in [-.08,1.38]:b.box('timber',(x,y,.23),(.16,.18,.44))
  b.box('timber',(x+(.25 if x>0 else -.25),.65,.83),(.10,2.14,.58))
  collider('waiting_bench_'+str(x),(x,.65,.44),(.65,2.16,.90))
 # cupboard rear left, books in open shelf
 for x in [-2.27,2.27]:
  b.box('timber',(x,2.84,.93),(.95,.52,1.80))
  for z in [.45,.95,1.45]:b.box('timber',(x,2.54,z),(.91,.18,.085))
  if not lod:
   for j in range(7):
    b.box('red' if j%3==0 else 'cream',(x-.35+j*.115,2.51,1.54),(.09,.18,.22))
  collider('archive_cabinet_'+str(x),(x,2.84,.93),(.95,.52,1.80))
 # ceiling and floor support visible timber framework, open room center
 b.box('plaster',(0,0,TOP-.10),(W-.6,D-.6,.19))
 for y in [-2.5,-1.25,0,1.25,2.5]:b.beam('timber',(-HW+.26,y,TOP-.22),(HW-.26,y,TOP-.22),.19,.24)
def model(lod):
 global COL
 COL=[];bpy.ops.wm.read_factory_settings(use_empty=True);R.seed(1487)
 b=Batch()
 # floor rectangle and entrance low platform
 solidbox(b,'stone','floor',(0,0,-.205),(W,D,.44))
 # Gentle wedge from terrain -0.01 at Z +3.83 to floor .015 at +3.35.
 # Mesh upper plane matches documented slope helper; no abrupt box blocks approach.
 b.solid('stone',[(-1.04,-HD-.48,-.17),(1.04,-HD-.48,-.17),(1.04,-HD,-.17),(-1.04,-HD,-.17)],[(-1.04,-HD-.48,-.01),(1.04,-HD-.48,-.01),(1.04,-HD,.015),(-1.04,-HD,.015)])
 collider('front_step_base',(0,-HD-.24,-.09),(2.08,.48,.16))
 if not lod:(ROOT/'entry_ramp.json').write_text(json.dumps({'name':'EntryRamp','width':2.08,'x':0,'z_front':HD+.48,'z_back':HD,'y_front':-.01,'y_back':.015,'thickness':.06},indent=2))
 for i in range(4):façade(b,i,lod)
 # collision walls, door corridor stays 1.80 wide x y2.38; upper closed
 for x in [-HW+.15,HW-.15]:collider('sidewall_'+str(x),(x,0,TOP/2),(0.33,D,TOP))
 collider('backwall',(0,HD-.15,TOP/2),(W,.33,TOP))
 for x in [-2.025,2.025]:collider('front_wall_'+str(x),(x,-HD+.15,TOP/2),(2.25,.33,TOP))
 collider('door_lintel',(0,-HD+.15,(TOP+2.38)/2),(1.80,.33,TOP-2.38))
 collider('closed_upper',(0,0,(TOP+EAVE)/2),(W,D,EAVE-TOP))
 furniture(b,lod);roof(b,lod);arms(b)
 name='Rathaus_LOD1' if lod else 'Rathaus';b.finish(name)
 meshes=[o for o in bpy.data.objects if o.type=='MESH'];tris=0
 for o in meshes:o.data.calc_loop_triangles();tris+=len(o.data.loop_triangles)
 if not lod:
  bpy.ops.file.pack_all();bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'Rathaus.blend'))
  (ROOT/'collision.json').write_text(json.dumps(COL,indent=2))
 bpy.ops.export_scene.gltf(filepath=str(ROOT/(name+'.glb')),export_format='GLB',export_apply=True,export_yup=True)
 return {'name':name,'triangles':tris,'surfaces':len(meshes),'floor_height':.015,'door_width':1.8}
if __name__=='__main__':
 (ROOT/'metrics.json').write_text(json.dumps([model(False),model(True)],indent=2))
