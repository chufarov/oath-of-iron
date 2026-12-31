import sys
import bpy, math, random, json, struct, hashlib, pathlib, os
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from math import sin, cos, pi, sqrt
from collections import defaultdict
ROOT=pathlib.Path.cwd()
args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
BASE=pathlib.Path(args[0] if args else 'assets/architecture/textures').resolve()
OUT=pathlib.Path(args[1] if len(args)>1 else 'build/gate-art').resolve()
OUT.mkdir(exist_ok=True,parents=True)
TMP=OUT/'export-temp';TMP.mkdir(exist_ok=True)
R=random.Random(1491)
# Shared, licensed photographs and maps from the existing project. No newly downloaded texture.
MAPS={
'stone':('3852b4a60e0f62d2914c.jpg','52350ed4b577c9fd6b03.jpg','23da19a147a3425ddff9.jpg',.32),
'ashlar':('ad4e67f2100fe508116f.jpg','092afaf61bc50517cee2.jpg','11aa9abaf69cf7cf3c53.jpg',.36),
'plaster':('73abffef4f875462fbe7.jpg','4d11552658659d941bfe.jpg','5996a56794c8ea662b68.jpg',.2),
'oak':('a2dbdab42fd5f87fca6d.jpg','b6fb84ab8a1db1a3c984.jpg','cd660f9e4b6cec832974.jpg',.36),
'planks':('01c9a372cfd7a7bf471b.jpg','381d298f3194ec4961b0.jpg','f0d81d945dbb267ed8b4.jpg',.32),
'tile':('e0208891ac1e86f160e9.jpg','d41898a08fdfec14ae06.jpg','a12368334fc4398ec083.jpg',.32),
'roof':('aac0f4e742a2cce21afb.jpg','d41898a08fdfec14ae06.jpg','a12368334fc4398ec083.jpg',.25)
}
# use same clay tile crop for roof base at low LOD; not mix unknown photographs
MAPS['roof']=MAPS['tile']
for m in MAPS.values():
 for f in m[:3]: assert (BASE/f).exists(),f
def reset():
 bpy.ops.wm.read_factory_settings(use_empty=True)
def material(key):
 old=bpy.data.materials.get(key)
 if old:return old
 m=bpy.data.materials.new(key);m.use_nodes=True;nt=m.node_tree; p=nt.nodes.get('Principled BSDF')
 if key in MAPS:
  color,norm,orm,strength=MAPS[key]
  m.diffuse_color=(.42,.37,.31,1)
  def img(name,cs):
   f=BASE/name;im=bpy.data.images.load(str(f),check_existing=True);im.colorspace_settings.name=cs
   n=nt.nodes.new('ShaderNodeTexImage');n.image=im; n.label=name;return n
  col=img(color,'sRGB');nt.links.new(col.outputs['Color'],p.inputs['Base Color'])
  n=img(norm,'Non-Color');nm=nt.nodes.new('ShaderNodeNormalMap');nm.inputs['Strength'].default_value=strength;nt.links.new(n.outputs['Color'],nm.inputs['Color']);nt.links.new(nm.outputs['Normal'],p.inputs['Normal'])
  ormnode=img(orm,'Non-Color'); split=nt.nodes.new('ShaderNodeSeparateColor');nt.links.new(ormnode.outputs['Color'],split.inputs[0]);nt.links.new(split.outputs['Green'],p.inputs['Roughness']);nt.links.new(split.outputs['Blue'],p.inputs['Metallic'])
  group=bpy.data.node_groups.get('glTF Material Output')
  if group is None:
   group=bpy.data.node_groups.new('glTF Material Output','ShaderNodeTree');group.interface.new_socket(name='Occlusion',in_out='INPUT',socket_type='NodeSocketFloat')
  o=nt.nodes.new('ShaderNodeGroup');o.node_tree=group;nt.links.new(split.outputs['Red'],o.inputs['Occlusion'])
 else:
  vals={'iron':((.075,.068,.054,1),.69,.55),'emblem_red':((.25,.04,.027,1),.83,.07),'emblem_gold':((.52,.32,.11,1),.55,.28)}
  c,r,metal=vals[key];p.inputs['Base Color'].default_value=c;p.inputs['Roughness'].default_value=r;p.inputs['Metallic'].default_value=metal;m.diffuse_color=c
 return m

# Geometry streams: one mesh per material, with corner loops UVs for every face.
class Batch:
 def __init__(self): self.v=[];self.f=[];self.uv=[]
 def poly(self,verts,uv=None):
  i=len(self.v); self.v.extend([tuple(p) for p in verts]);self.f.append(tuple(range(i,i+len(verts))))
  if uv is None:
   a,b,c=map(Vector,verts[:3]);n=(b-a).cross(c-a);axis=max(range(3),key=lambda j:abs(n[j]))
   inds=[j for j in range(3) if j!=axis]
   uv=[(p[inds[0]]*.86,p[inds[1]]*.86) for p in verts]
  self.uv.append(uv)
 def mesh(self,name,key):
  me=bpy.data.meshes.new(name);me.from_pydata(self.v,[],self.f);me.update()
  # Each face created with unique corner verts; merge exact edges to produce
  # manifold stones and avoid huge duplicate vertex counts.
  uv=me.uv_layers.new(name='SurfaceUV')
  for po,coords in zip(me.polygons,self.uv):
   for j,k in enumerate(po.loop_indices):uv.data[k].uv=coords[j]
  obj=bpy.data.objects.new(name,me);bpy.context.collection.objects.link(obj)
  obj.data.materials.append(material(key))
  # Recompute normals and merge coincident vertices only (different stones retain joints).
  import bmesh
  bm=bmesh.new();bm.from_mesh(me);bmesh.ops.remove_doubles(bm,verts=bm.verts[:],dist=.00001);bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:]);bm.to_mesh(me);bm.free()
  me.update()
  return obj

def bkt(key):return BAT[key]
def quad(key,p,uv=None):bkt(key).poly(p,uv)
def extrude(key,poly,ya,yb,uvmode='auto'):
 # X/Z cross-section extruded along depth Y
 front=[(x,ya,z) for x,z in poly];back=[(x,yb,z) for x,z in poly]
 if uvmode=='full':
  xs=[q[0] for q in poly];zs=[q[1] for q in poly];dx=max(xs)-min(xs);dz=max(zs)-min(zs)
  uv=[(.03+.94*(x-min(xs))/max(dx,.001),.03+.94*(z-min(zs))/max(dz,.001)) for x,z in poly]
 else:uv=None
 quad(key,front,uv);quad(key,back[::-1],uv[::-1] if uv else None)
 for i in range(len(poly)):
  j=(i+1)%len(poly);quad(key,[front[i],back[i],back[j],front[j]])
def box(key,cx,cy,cz,sx,sy,sz):
 xa=cx-sx/2;xb=cx+sx/2;za=cz-sz/2;zb=cz+sz/2
 extrude(key,[(xa,za),(xb,za),(xb,zb),(xa,zb)],cy-sy/2,cy+sy/2)

def chamfer_rect(cx,cz,sx,sz,cut):
 x=sx*.5;z=sz*.5;r=min(cut,sx*.22,sz*.22)
 return [(cx+a,cz+b) for a,b in [(-x+r,-z),(x-r,-z),(x,-z+r),(x,z-r),(x-r,z),(-x+r,z),(-x,z-r),(-x,-z+r)]]
def block_front(key,cx,cy,cz,sx,sz,depth,chamfer=.033,irreg=.012):
 # Three rings allow genuine worn bevel edges and non-planar stone faces.
 # Y depth sign is positive, face exposure towards negative Y when cy<0.
 shape=chamfer_rect(cx,cz,sx,sz,chamfer)
 sign=-1 if cy<0 else 1
 mid=cy-sign*depth*.11; upper=cy+sign*depth*.45; rear=cy-sign*depth*.52
 rings=[]
 for y,scale in [(rear,1),(mid,1),(upper,.91)]:
  rings.append([(cx+(x-cx)*scale+R.uniform(-irreg,irreg)*(.3 if y==rear else 1), y+R.uniform(-.009,.009),cz+(z-cz)*scale+R.uniform(-irreg,irreg)) for x,z in shape])
 # UV each block uses one cropped CC0 ashlar sample, varying flips and offsets.
 uvr=[((x-cx)/sx*.91+.5,(z-cz)/sz*.91+.5) for x,z in shape]
 if R.random()>.5:uvr=[(1-u,v) for u,v in uvr]
 if R.random()>.5:uvr=[(u,1-v) for u,v in uvr]
 quad(key,rings[-1],uvr);quad(key,rings[0][::-1],uvr[::-1])
 for k in range(2):
  for i in range(8):
   j=(i+1)%8;quad(key,[rings[k][i],rings[k+1][i],rings[k+1][j],rings[k][j]],[(0,0),(0,1),(1,1),(1,0)])
def side_block(key,cx,cy,cz,sy,sz,depth):
 # Create front-style block in temporary batch and rotate relative coordinates.
 old=len(bkt(key).v);sgn=1 if cx>0 else -1
 block_front(key,cy,-sgn*abs(cx),cz,sy,sz,depth)
 for i in range(old,len(bkt(key).v)):
  a,b,c=bkt(key).v[i]; bkt(key).v[i]=(-b,a,c)
def beam_between(key,a,b,thickness):
 A=Vector(a);B=Vector(b);d=B-A;L=d.length
 u=d.normalized();v=u.cross(Vector((0,1,0)))
 if v.length<.05:v=u.cross(Vector((1,0,0)))
 v.normalize();w=u.cross(v).normalized();h=thickness/2
 rows=[[tuple(p+v*h*s+w*h*t) for s,t in [(-1,-1),(1,-1),(1,1),(-1,1)]] for p in [A,B]]
 quad(key,rows[0]);quad(key,rows[1][::-1])
 for i in range(4):
  j=(i+1)%4;quad(key,[rows[0][i],rows[0][j],rows[1][j],rows[1][i]],[(0,0),(1,0),(1,L/1.6),(0,L/1.6)])
def wedge(key,a,b,inner,outer,zspring,ya,yb,steps=2):
 # Real radial voussoir solid with gaps along the joints.
 outs=[(outer*cos(a+(b-a)*i/steps),zspring+outer*sin(a+(b-a)*i/steps)) for i in range(steps+1)]
 ins=[(inner*cos(a+(b-a)*i/steps),zspring+inner*sin(a+(b-a)*i/steps)) for i in range(steps,-1,-1)]
 extrude(key,outs+ins,ya,yb,'full' if key=='ashlar' else 'auto')
def stone_face_rows(ya,low):
 sgn=1 if ya>0 else -1
 # High geometry piers built in staggered individual irregular courses.
 if not low:
  for row in range(10):
   za=row*.31+.03;z=za+.13
   for sign in [-1,1]:
    edges=[1.61,1.98+(0.055 if row%2 else -.04),2.39]
    for a,b in zip(edges,edges[1:]):
     block_front('ashlar',sign*(a+b)/2,ya,z,b-a-.021,.29,.145,chamfer=.022,irreg=.007)
 # Stone spandrel facing: rows clipped OUTSIDE outer arch circle, no fake mask.
 for row in range(7 if not low else 0):
  lo=3.10+row*.31;hi=min(5.25,lo+.31)
  z=(lo+hi)/2
  cut=sqrt(max(0,1.94**2-(lo-3.10)**2))
  for sign in [-1,1]:
   if cut>2.36:continue
   x0=max(cut+.025,.02);x1=2.39
   step=.47+(row%2)*.07
   x=x0
   while x<x1-.07:
    right=min(x+step,x1);w=right-x
    block_front('ashlar',sign*(x+right)/2,ya,z,w-.016,hi-lo-.024,.15,.026,.008);x=right
 # Upper facade with real slit opening; cap and corbel rows.
 if not low:
  for row in range(4):
   lo=5.23+row*.30;hi=lo+.30
   ranges=[(-2.39,-.18),(.18,2.39)] if row<3 else [(-2.39,2.39)]
   for a,b in ranges:
    x=a
    while x<b-.065:
     w=min(.50+R.uniform(-.12,.12),b-x)
     block_front('ashlar',x+w/2,ya,(lo+hi)/2,w-.019,.279,.14,.026,.008);x+=w

def gate(low=False):
 global BAT
 BAT=defaultdict(Batch); R.seed(1491)
 # Both piers are genuine solid masses. Minimal seam into the neighboring wall.
 for sign in [-1,1]:
  center=sign*2.00
  box('stone',center,0,1.55,.80,2.34,3.10)
  # Stepped footing, no projection inside the clear opening.
  box('ashlar',sign*2.03,0,.115,.74,2.43,.23)
  if not low:
   for row in range(10):
    for k in range(4):
     side_block('ashlar',sign*2.35,-.84+k*.55,(row+.5)*.31,.53,.285,.12)
   # inner faces are textured and preserve 3.2m clear width
 # The actual semicircular intrados. Wedges separated by small radial joints.
 count=15 if not low else 11
 for i in range(count):
  a=i*pi/count+.007;b=(i+1)*pi/count-.007
  # true arch spans the full depth; front/back dressed voussoirs.
  wedge('stone',a-.005,b+.005,1.600,1.925,3.10,-1.11,1.11,3 if not low else 2)
  wedge('ashlar',a,b,1.604,1.957,3.10,-1.23,-1.09,3 if not low else 2)
  wedge('ashlar',a,b,1.604,1.957,3.10,1.09,1.23,3 if not low else 2)
 # Fill the spandrels above/outside the arch, with polygonal real profile.
 for s in [-1,1]:
  pts=[(s*2.4,3.1),(s*2.4,5.24),(0,5.24),(0,5.025)]
  for i in range(1,21):
   t=1.925*i/20;pts.append((s*t,3.10+sqrt(max(0,1.925**2-t*t))))
  pts.append((s*2.4,3.10));pts=pts[:-1]
  extrude('stone',pts,-1.155,1.155)
 # Upper masonry, central observation slit open through tower.
 for y in [-.91,.91]:
  for s in [-1,1]:
   box('stone',s*1.28,y,5.68,2.24,.49,.88)
  box('stone',0,y,6.20,4.8,.49,.18)
 for s in [-1,1]:
  box('stone',s*2.21,0,5.76,.38,1.4,1.06)
 for y in [-1.17,1.17]:
  stone_face_rows(y,low)
  # top stone band and dressed slit surround
  for x in [-.27,.27]:
   box('ashlar',x,y,5.68,.17,.17,.89)
  box('ashlar',0,y,6.17,.71,.22,.21)
  box('ashlar',0,y,5.24,.69,.21,.17)
 # Form a narrow continuous crown ledge, stone band and timber eave.
 for y in [-1.17,1.17]:
  box('ashlar',0,y,6.31,4.88,.18,.22)
  if not low:
   for x in [-1.99,-1.32,-.66,0,.66,1.32,1.99]:
    # tapered sandstone corbel wedge, not decorative floating shape
    ya=y-(.12 if y>0 else -.12);yb=y+(.16 if y>0 else -.16)
    extrude('ashlar',[(x-.13,6.05),(x+.13,6.05),(x+.15,6.34),(x-.15,6.34)],min(ya,yb),max(ya,yb))
 # Upper gables: plaster mesh with timber framing, authentic steep pitched ridge.
 eave=6.49; ridge=8.15
 for y in [-1.16,1.16]:
  ya=y-.048;yb=y+.048
  extrude('plaster',[(-2.37,eave),(2.37,eave),(0,ridge-.055)],ya,yb)
  sign=1 if y>0 else -1
  fy=y+sign*.085
  beam_between('oak',(-2.35,fy,eave),(2.35,fy,eave),.17)
  beam_between('oak',(-2.43,fy,eave),(0,fy,ridge),.15)
  beam_between('oak',(2.43,fy,eave),(0,fy,ridge),.15)
  beam_between('oak',(0,fy,eave),(0,fy,ridge-.04),.13)
  beam_between('oak',(-1.15,fy,eave),(0,fy,eave+.84),.12)
  beam_between('oak',(1.15,fy,eave),(0,fy,eave+.84),.12)
  # Small shutter as separate boards rather than a dark painted hole.
  box('oak',0,fy,eave+.48,.45,.10,.55)
  for a in [-.115,0,.115]:
   box('planks',a,fy+sign*.065,eave+.48,.101,.052,.48)
  box('iron',0,fy+sign*.10,eave+.36,.43,.028,.05)
 # Roof: real planes, 2-sided tiles, individual overlapping gently curved tile rows.
 w=2.62;halfdepth=1.41
 for s in [-1,1]:
  # underlying roof quad with proper metric UV
  p=[(0,-halfdepth,ridge),(s*w,-halfdepth,eave),(s*w,halfdepth,eave),(0,halfdepth,ridge)]
  quad('tile',p,[(0,0),(13,0),(13,12),(0,12)])
  if not low:
   for row in range(13):
    t0=row/13;t1=min(1.,t0+.083)
    x0=s*w*t0;x1=s*w*t1
    z0=ridge+(eave-ridge)*t0+.038;z1=ridge+(eave-ridge)*t1+.028
    for col in range(11):
     ya=-halfdepth+col*(2*halfdepth/11)+(row%2)*.012;yb=min(halfdepth,ya+2*halfdepth/11-.010)
     yc=(ya+yb)/2
     v=[(x0,ya,z0),(x1,ya,z1),(x1,yc,z1+.022),(x0,yc,z0+.022),(x0,yb,z0),(x1,yb,z1)]
     quad('tile',[v[0],v[1],v[2],v[3]],[(0,0),(0,.99),(.5,.99),(.5,0)])
     quad('tile',[v[3],v[2],v[5],v[4]],[(.5,0),(.5,.99),(1,.99),(1,0)])
     quad('tile',[(x1,ya,z1-.018),(x1,yb,z1-.018),(x1,yb,z1),(x1,yc,z1+.022),(x1,ya,z1)])
  # fascia boards along roof edge on both gables
  for y in [-1.435,1.435]: beam_between('oak',(0,y,ridge),(s*w,y,eave),.12)
  beam_between('oak',(s*w,-halfdepth,eave),(s*w,halfdepth,eave),.16)
 # Ridge curved cap tile geometry.
 for j in range(8 if not low else 2):
  a=-halfdepth+j*(2*halfdepth/(8 if not low else 2));b=a+(2*halfdepth/(8 if not low else 2))
  for i in range(5):
   t=i*pi/5;u=(i+1)*pi/5;rr=.146
   quad('tile',[(rr*cos(t),a,ridge+rr*sin(t)),(rr*cos(u),a,ridge+rr*sin(u)),(rr*cos(u),b,ridge+rr*sin(u)),(rr*cos(t),b,ridge+rr*sin(t))],[(0,0),(1,0),(1,1),(0,1)])
 # Heraldic plaque just above arch: city-original abstract falcon.
 for y in [-1.25,1.25]:
  s=1 if y>0 else -1
  extrude('oak',[(-.31,5.21),(.31,5.21),(.27,5.51),(.19,5.66),(0,5.77),(-.19,5.66),(-.27,5.51)],y-.055,y+.055,'full')
  extrude('emblem_red',[(-.25,5.25),(.25,5.25),(.22,5.49),(.15,5.62),(0,5.70),(-.15,5.62),(-.22,5.49)],y+s*.065-.008,y+s*.065+.008)
  extrude('emblem_gold',[(-.19,5.41),(-.075,5.45),(-.05,5.36),(.01,5.39),(.05,5.53),(.17,5.57),(.13,5.47),(.20,5.43),(.05,5.45),(0,5.32),(-.06,5.43)],y+s*.079-.005,y+s*.079+.005)
 return finish('Gate_LOD1' if low else 'Gate')

def finish(name):
 objs=[]
 for k,v in BAT.items():
  if v.f:objs.append(v.mesh(name+'_'+k,k))
 return objs

def circle_ring(key,cx,cy,cz,r,thick,axis='y',n=16):
 for i in range(n):
  a=2*pi*i/n;b=2*pi*(i+1)/n
  points=[]
  for t,rr in [(a,r+thick/2),(b,r+thick/2),(b,r-thick/2),(a,r-thick/2)]:points.append((cx+cos(t)*rr,cz+sin(t)*rr))
  extrude(key,points,cy-thick*.45,cy+thick*.45)
def leaf(low=False):
 global BAT
 BAT=defaultdict(Batch);R.seed(1491)
 # Leaf mesh pivot is exactly local x=0, y=0, z=0. Arch-shaped top is
 # circumscribed within portal silhouette, leaving a small visible seam.
 w=1.58
 def h(x):return 3.07+sqrt(max(0,1.47**2-(1.47-min(x,1.47))**2))
 plank_n=8 if not low else 5
 for i in range(plank_n):
  a=i*w/plank_n+.006;b=(i+1)*w/plank_n-.006
  mid=(a+b)/2
  extrude('planks',[(a,.035),(b,.035),(b,h(b)),(mid,h(mid)),(a,h(a))],-.079,.079,'auto')
  # weathered exposed vertical board joints, subtle uneven shoulder.
 # perimeter bottom and bracing on both faces.
 for y in [-.105,.105]:
  for z in [.45,1.56,2.68]:
   box('oak',w/2,y,z,w-.045,.06,.17)
  beam_between('oak',(.10,y,.50),(1.48,y,2.58),.12)
  # ornamental iron reinforcing strips, tapering ends, hinge bands.
  for z in [.47,1.54,2.67]:
   extrude('iron',[(.025,z-.060),(1.33,z-.045),(1.46,z),(1.33,z+.045),(.025,z+.06)],y-.035,y+.035)
   if not low:
    for x in [.12,.34,.62,.92,1.23]:
     # octagonal rivet heads, low-cost shape.
     pts=[(x+.016*cos(i*pi/4),z+.016*sin(i*pi/4)) for i in range(8)]
     extrude('iron',pts,y-.045,y+.045)
  circle_ring('iron',1.33,y*1.43,1.37,.095,.025,n=14)
  box('iron',1.33,y*1.2,1.48,.06,.055,.14)
  # Visible latch plate in wood, graphical decorative only.
  box('iron',1.43,y,1.55,.12,.08,.19)
 return finish('GateLeaf_LOD1' if low else 'GateLeaf')

def clear_scene():
 for o in list(bpy.context.scene.objects): bpy.data.objects.remove(o,do_unlink=True)

def validate(objs,kind):
 bpy.context.view_layer.update()
 mins=[min((o.matrix_world@Vector(c))[i] for o in objs for c in o.bound_box) for i in range(3)]
 maxs=[max((o.matrix_world@Vector(c))[i] for o in objs for c in o.bound_box) for i in range(3)]
 tris=0;bad=0;vcount=0;faces=0
 for o in objs:
  m=o.data;m.calc_loop_triangles();tris+=len(m.loop_triangles);faces+=len(m.polygons);vcount+=len(m.vertices)
  bad+=sum(p.area<1e-8 for p in m.polygons);assert len(m.uv_layers)==1
 assert not bad,(kind,bad)
 out={'bounds_blender':[mins,maxs],'bounds_godot':[[mins[0],mins[2],-maxs[1]],[maxs[0],maxs[2],-mins[1]]],
      'triangles':tris,'vertices':vcount,'faces':faces,'batches':len(objs),'materials':sorted(o.data.materials[0].name for o in objs),'zero_faces':bad}
 if kind.startswith('Gate') and not kind.startswith('GateLeaf'):
  vs=[];fs=[]
  for o in objs:
   k=len(vs);vs.extend([o.matrix_world@v.co for v in o.data.vertices]);fs.extend([tuple(k+i for i in p.vertices) for p in o.data.polygons])
  tree=BVHTree.FromPolygons(vs,fs)
  test=[]
  for x in [-1.48,-.9,0,.9,1.48]:
   for z in [.5,1.8,3.05]:
    hit=tree.ray_cast(Vector((x,-2.5,z)),Vector((0,1,0)),5)[0]
    test.append(hit is None)
  for x,z in [(2.1,1.5),(-2.1,1.5),(0,5.1)]:
   hit=tree.ray_cast(Vector((x,-2.5,z)),Vector((0,1,0)),5)[0]
   test.append(hit is not None)
  assert all(test),(kind,test)
  out['portal_ray_checks']=f'{sum(test)}/{len(test)}'
 return out

# Preserve engine's already shared external PBR images. Use glTF separate to
# keep geometry-only BIN, then pack the JSON and BIN into a GLB container.
def export(objs,name):
 dst=TMP/(name+'.gltf')
 bpy.ops.object.select_all(action='DESELECT')
 for o in objs:o.select_set(True)
 bpy.context.view_layer.objects.active=objs[0]
 bpy.ops.export_scene.gltf(filepath=str(dst),export_format='GLTF_SEPARATE',
    use_selection=True,export_image_format='AUTO',export_texture_dir='images',
    export_normals=True,export_texcoords=True,export_yup=True)
 g=json.loads(dst.read_text())
 lookup={hashlib.sha256(p.read_bytes()).hexdigest():p.name for p in BASE.glob('*.jpg')}
 extra=OUT/'textures'; extra.mkdir(exist_ok=True)
 imgs=[]
 for im in g.get('images',[]):
  p=TMP/im['uri'];data=p.read_bytes();sha=hashlib.sha256(data).hexdigest()
  if sha in lookup: im['uri']='../architecture/textures/'+lookup[sha]
  else:
   n=sha[:20]+p.suffix.lower();(extra/n).write_bytes(data);im['uri']='textures/'+n
  imgs.append(im['uri'])
 binary=(TMP/g['buffers'][0].pop('uri')).read_bytes();binary+=b'\0'*(-len(binary)%4)
 js=json.dumps(g,separators=(',',':'),ensure_ascii=False).encode('utf-8');js+=b' '*(-len(js)%4)
 dest=OUT/(name+'.glb')
 dest.write_bytes(struct.pack('<4sII',b'glTF',2,12+8+len(js)+8+len(binary))+struct.pack('<I4s',len(js),b'JSON')+js+struct.pack('<I4s',len(binary),b'BIN\0')+binary)
 return {'bytes':dest.stat().st_size,'image_uris':imgs,'surfaces':sum(len(m['primitives']) for m in g['meshes'])}

# Rendering is done in a neutral studio, not claimed as runtime.
def setup_render(objects):
 scene=bpy.context.scene
 scene.render.engine='CYCLES';scene.cycles.samples=12;scene.cycles.use_denoising=False
 scene.render.resolution_x=850;scene.render.resolution_y=1000;scene.render.resolution_percentage=100
 scene.world=bpy.data.worlds.new('StudioWorld');scene.world.use_nodes=True;scene.world.node_tree.nodes.get('Background').inputs['Color'].default_value=(.24,.24,.24,1);scene.world.node_tree.nodes.get('Background').inputs['Strength'].default_value=.65
 bpy.ops.mesh.primitive_plane_add(size=200, location=(0,0,-.045));floor=bpy.context.object
 floor.name='StudioFloor'
 mat=bpy.data.materials.new('StudioFloor');mat.diffuse_color=(.16,.17,.18,1);floor.data.materials.append(mat)
 def area(name,loc,energy,size):
  dat=bpy.data.lights.new(name,'AREA');dat.energy=energy;dat.shape='DISK';dat.size=size
  o=bpy.data.objects.new(name,dat);scene.collection.objects.link(o);o.location=loc;o.rotation_euler=(Vector((0,0,4))-o.location).to_track_quat('-Z','Y').to_euler()
 area('Key',(-5,-6,9),2200,7);area('Fill',(6,-4,7),1100,5);area('Rim',(3,5,8),1800,6)
 cd=bpy.data.cameras.new('StudioCamera');cam=bpy.data.objects.new('StudioCamera',cd);scene.collection.objects.link(cam);scene.camera=cam
 def cam_at(loc,target,scale):
  cam.location=loc;cam.rotation_euler=(Vector(target)-cam.location).to_track_quat('-Z','Y').to_euler()
  cd.type='ORTHO';cd.ortho_scale=scale
 cam_at((8,-13,7.2),(0,0,4.0),10.0)
 scene.view_settings.view_transform='AgX';scene.render.image_settings.file_format='PNG'
 return scene,cam,cam_at,floor

reset()
assets={}
for name,fn,low in [('Gate',gate,False),('Gate_LOD1',gate,True),('GateLeaf',leaf,False),('GateLeaf_LOD1',leaf,True)]:
 clear_scene();objs=fn(low);assets[name]=validate(objs,name);assets[name].update(export(objs,name));print('ASSET',name,assets[name],flush=True)
(OUT/'metrics.json').write_text(json.dumps(assets,indent=2))
# Save the real source as Blender scene with high and low variants and aligned leaf pair.
clear_scene();high=gate(False); low=gate(True); leaves=leaf(False); minor=leaf(True)
for group,name in [(high,'Gate high'),(low,'Gate LOD1'),(leaves,'Leaf high pivot'),(minor,'Leaf LOD1 pivot')]:
 col=bpy.data.collections.new(name);bpy.context.scene.collection.children.link(col)
 for o in group:
  for old in list(o.users_collection):old.objects.unlink(o)
  col.objects.link(o)
 if group is not high and group is not leaves:
  col.hide_render=True;col.hide_viewport=True
# Keep original leaf mesh pivot at origin, preserve separate source grouped;
# preview duplicates only, linked mesh data with transforms.
leaf_col=next(c for c in bpy.data.collections if c.name=='Leaf high pivot')
leaf_col.hide_viewport=True;leaf_col.hide_render=True
pv=bpy.data.collections.new('Preview leaves open');bpy.context.scene.collection.children.link(pv)
for o in leaves:
 for side in (-1,1):
  d=o.copy();d.data=o.data;pv.objects.link(d);d.location.x=side*1.60
  d.rotation_euler.z=(-pi/2*.72) if side==-1 else (pi+pi/2*.72)
scene,cam,cam_at,floor=setup_render(high)
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'GateSource.blend'))
if os.environ.get('RENDER','1')=='1':
 scene.render.filepath=str(OUT/'Gate-PBR.png');bpy.ops.render.render(write_still=True)
 # Architectural close-up emphasizing irregular stone wedge portal and leaf surfaces.
 cam_at((5,-8,3.7),(0,0,2.4),5.25);scene.render.resolution_x=1000;scene.render.resolution_y=850
 scene.render.filepath=str(OUT/'Gate-Closeup.png');bpy.ops.render.render(write_still=True)
 # Real clay and topology render; Cycles avoids a headless OpenGL dependency.
 cam_at((8,-13,7.2),(0,0,4.),10.)
 scene.render.resolution_x=850;scene.render.resolution_y=1000
 clay=bpy.data.materials.new('Clay');clay.use_nodes=True;clay.node_tree.nodes.get('Principled BSDF').inputs['Base Color'].default_value=(.57,.60,.63,1)
 clay.node_tree.nodes.get('Principled BSDF').inputs['Roughness'].default_value=.76
 scene.view_layers[0].material_override=clay
 scene.render.filepath=str(OUT/'Gate-Clay.png');bpy.ops.render.render(write_still=True)
 scene.view_layers[0].material_override=None
 wire=bpy.data.materials.new('Wire');wire.use_nodes=True;wire.node_tree.nodes.get('Principled BSDF').inputs['Base Color'].default_value=(.013,.018,.02,1);wire.node_tree.nodes.get('Principled BSDF').inputs['Roughness'].default_value=.87
 for o in high+list(pv.objects):
  if o.type!='MESH':continue
  # Gray original surface plus exact polygon-edge wireframe modifier duplicate.
  ob=o.copy();ob.data=o.data.copy();scene.collection.objects.link(ob)
  mod=ob.modifiers.new('Wire topology','WIREFRAME');mod.thickness=.0035;mod.use_replace=True
  ob.data.materials.clear();ob.data.materials.append(wire)
  o.data=o.data.copy();o.data.materials.clear();o.data.materials.append(clay)
 scene.render.filepath=str(OUT/'Gate-Wire.png');bpy.ops.render.render(write_still=True)
print('COMPLETE',flush=True)
