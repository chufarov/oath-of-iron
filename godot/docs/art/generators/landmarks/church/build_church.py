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
MAPS['roof']=('aac0f4e742a2cce21afb.jpg','e6b364661f6c3045bf52.jpg','dc86408a71ded3d94b1f.jpg',.32)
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
  vals={'glass_blue':((.045,.16,.29,1),.29,.12),'glass_red':((.30,.035,.038,1),.30,.08),'glass_gold':((.31,.20,.035,1),.33,.08),'glass_green':((.045,.24,.14,1),.28,.08),'lead':((.055,.052,.045,1),.60,.55),'cloth':((.32,.055,.035,1),.92,0),'wax':((.8,.65,.37,1),.78,0),'iron':((.075,.068,.054,1),.69,.55),'emblem_red':((.25,.04,.027,1),.83,.07),'emblem_gold':((.52,.32,.11,1),.55,.28)}
  c,r,metal=vals[key];
  if key.startswith('glass_'):p.inputs['Emission Color'].default_value=c;p.inputs['Emission Strength'].default_value=.19
  p.inputs['Base Color'].default_value=c;p.inputs['Roughness'].default_value=r;p.inputs['Metallic'].default_value=metal;m.diffuse_color=c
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

# Geometry convention: Blender X,Y,Z -> Godot X,Z,-Y.
# Facades built in local u / height / depth, then transformed into global.
def transform_since(key,idx,axis):
 if axis=='side':
  for i in range(idx,len(bkt(key).v)):
   x,y,z=bkt(key).v[i];bkt(key).v[i]=(y,x,z)
def slab(k,u0,u1,z0,z1,v0,v1,axis='front'):
 if u1-u0<.001 or z1-z0<.001:return
 i=len(bkt(k).v);extrude(k,[(u0,z0),(u1,z0),(u1,z1),(u0,z1)],v0,v1);transform_since(k,i,axis)
def shape(k,pts,v0,v1,axis='front'):
 i=len(bkt(k).v);extrude(k,pts,v0,v1);transform_since(k,i,axis)
def line(k,a,b,t,axis='front'):
 i=len(bkt(k).v);beam_between(k,a,b,t);transform_since(k,i,axis)
def arc_width(h,c,w,base,spring,peak):
 if h<base or h>=peak:return 0
 if h<spring:return w
 # pointed arch equal-radius two-center approximation fit via circle; at spring=width, peak=0.
 dh=peak-spring;r=(dh*dh+w*w)/(2*w);off=r-w
 return max(0,sqrt(max(0,r*r-(h-spring)**2))-off)
def cuts_at(holes,h,a,b):
 out=[];cursor=a
 for c,w,base,spring,peak in sorted(holes):
  d=arc_width(h,c,w,base,spring,peak)
  if h<base or h>peak:continue
  l=max(a,c-d);r=min(b,c+d)
  if l>cursor:out.append((cursor,l))
  cursor=max(cursor,r)
 if cursor<b:out.append((cursor,b))
 return out
def wall(a,b,v0,v1,top,holes,axis,low,frontsign,base=.02,clad=True):
 # Thick, true shell; polygonal arch sampled at each 0.1m. No invisible blocking surfaces.
 levels={base,top}
 for h in holes:
  _,_,bot,spr,pk=h
  levels.add(max(base,bot));levels.add(spr);levels.add(pk)
  for q in range(1,13): levels.add(spr+(pk-spr)*q/13)
 levels=sorted(z for z in levels if base<=z<=top)
 for zb,zt in zip(levels,levels[1:]):
  zm=(zb+zt)/2
  active=[h for h in holes if h[2]<=zm<h[4]]
  cutsb=cuts_at(active,zb+.0000001,a,b)
  cutst=cuts_at(active,zt-.0000001,a,b)
  if len(cutsb)!=len(cutst):raise RuntimeError('mismatched wall intervals')
  for (l0,r0),(l1,r1) in zip(cutsb,cutst):
   shape('stone',[(l0,zb),(r0,zb),(r1,zt),(l1,zt)],v0,v1,axis)
 # Subtle raised courses around actual openings. Cut blocks never extend inward of opening.
 if clad and not low:
  face=(v0 if frontsign<0 else v1)+frontsign*.009
  for row in range(math.ceil((top-base)/.33)):
   z0=base+row*.33;z1=min(top,z0+.302)
   if z1-z0<.10:continue
   maxholes=[]
   for c,w,bot,spr,pk in holes:
    if z1<=bot or z0>=pk:continue
    wid=max(arc_width(max(z0,bot),c,w,bot,spr,pk),arc_width(min(z1,pk-.0001),c,w,bot,spr,pk))
    if wid>0:maxholes.append((c,wid+.12,0,20,21))
   for l,r in cuts_at(maxholes,1,a+.018,b-.018):
    x=l+.018
    while x<r-.15:
     width=min(R.uniform(.38,.60)+(row%2)*.045,r-x-.012)
     if width<.13:break
     # shallow bevel on face, randomized joints with one stone phototexture
     idx=len(bkt('ashlar').v)
     # block_front handles front/back with sign of y; face v sign agrees in our walls except tower rear; skip rear
     block_front('ashlar',x+width/2,face,(z1+z0)/2,width-.012,z1-z0,.068,.018,.006)
     transform_since('ashlar',idx,axis)
     x+=width+.018
def pointed_outline(c,w,base,spring,peak):
 pts=[(c-w,base),(c-w,spring)]
 for i in range(1,13):
  z=spring+(peak-spring)*i/12;pts.append((c-arc_width(z-1e-8,c,w,base,spring,peak),z))
 for i in range(11,-1,-1):
  z=spring+(peak-spring)*i/12;pts.append((c+arc_width(z+1e-8,c,w,base,spring,peak),z))
 pts.append((c+w,base));return pts
def molding(c,w,base,spring,peak,v,axis,sign,portal=False):
 # 13 actual voussoir wedge pairs plus jamb shafts, with bevel-like second molding.
 outer=.19 if portal else .12
 pts=pointed_outline(c,w,base,spring,peak)
 # outer points use expanded arch parameters
 q=pointed_outline(c,w+outer,base-.035,spring,peak+outer)
 v0=min(v,v+sign*.095);v1=max(v,v+sign*.095)
 for i in range(len(pts)-1):
  shape('ashlar',[pts[i],pts[i+1],q[i+1],q[i]],v0,v1,axis)
 # narrow drip edge more pronounced, rounded-looking worked-stone trim
 for i in range(1,len(q)-2):
  line('ashlar',(q[i][0],v+sign*.09,q[i][1]),(q[i+1][0],v+sign*.09,q[i+1][1]),.05,axis)
def glass(c,w,base,spring,peak,v,axis,low):
 # Individual colored pane pieces and lead cames. Approximate tinted glass PBR opaque.
 pts=pointed_outline(c,w-.025,base+.025,spring,peak-.035)
 shape('glass_blue',pts,v-.012,v+.012,axis)
 # Use diamond colors in a varied arrangement, don't trespass window frame.
 for n,z in enumerate([base+.28,base+.70,base+1.12,base+1.54,spring+.22]):
  for col,u in enumerate([c-.19,c+.19]):
   rr=.17;hh=.18
   if z+hh>peak or abs(u-c)+rr>arc_width(z+hh,c,w,base,spring,peak)-.03:continue
   p=[(u-rr,z),(u,z+hh),(u+rr,z),(u,z-hh)]
   k=['glass_red','glass_gold','glass_green'][(n+col)%3]
   shape(k,p,v-.018,v+.018,axis)
   for i in range(4):line('lead',(p[i][0],v-.022,p[i][1]),(p[(i+1)%4][0],v-.022,p[(i+1)%4][1]),.014,axis)
 # stone mullion and forked tracery on both sides
 line('ashlar',(c,v,base),(c,v,spring+.21),.075,axis)
 for s in [-1,1]:
  line('ashlar',(c,v,spring+.16),(c+s*w*.68,v,spring+.47),.064,axis)
def collider(name,center,size):
 x,y,z=center;sx,sy,sz=size
 COL.append({'name':name,'center':[round(x,4),round(z,4),round(-y,4)],'size':[round(sx,4),round(sz,4),round(sy,4)]})
def solid(k,name,cx,cy,cz,sx,sy,sz,collide=False):
 box(k,cx,cy,cz,sx,sy,sz)
 if collide:collider(name,(cx,cy,cz),(sx,sy,sz))
def taper(k,cx,cy,z0,z1,s0,s1):
 r0=[(cx+x*s0/2,cy+y*s0/2,z0) for x,y in [(-1,-1),(1,-1),(1,1),(-1,1)]]
 r1=[(cx+x*s1/2,cy+y*s1/2,z1) for x,y in [(-1,-1),(1,-1),(1,1),(-1,1)]]
 quad(k,r0);quad(k,r1[::-1])
 for i in range(4):quad(k,[r0[i],r0[(i+1)%4],r1[(i+1)%4],r1[i]])
def roof(low,y0,y1,w,eave,ridge):
 for s in [-1,1]:
  quad('roof',[(0,y0,ridge),(s*w,y0,eave),(s*w,y1,eave),(0,y1,ridge)],[(0,0),(8,0),(8,16),(0,16)])
  quad('oak',[(0,y0,ridge-.09),(s*w,y0,eave-.09),(s*w,y1,eave-.09),(0,y1,ridge-.09)])
  if not low:
   rows=18;cols=math.ceil((y1-y0)/.29);tilew=(y1-y0)/cols
   for r in range(rows):
    a=r/rows;b=min(1.,a+.062);x0=s*w*a;x1=s*w*b;z0=ridge+(eave-ridge)*a+.043;z1=ridge+(eave-ridge)*b+.031
    offset=(r%2)*tilew*.5
    starts=[y0]+[y0+offset+j*tilew for j in range(cols+1) if y0+.04<y0+offset+j*tilew<y1-.04]+[y1]
    for j,(ya,yend) in enumerate(zip(starts,starts[1:])):
     yb=yend-.014;yc=(ya+yb)/2
     if yb<=ya:continue
     # two curved panels, real projecting tile lip, and inset ends. Offset every row.
     v=[(x0,ya,z0),(x1,ya,z1),(x1,yc,z1+.017),(x0,yc,z0+.017),(x0,yb,z0),(x1,yb,z1)]
     quad('tile',[v[0],v[1],v[2],v[3]],[(0,0),(0,1),(.5,1),(.5,0)])
     quad('tile',[v[3],v[2],v[5],v[4]],[(.5,0),(.5,1),(1,1),(1,0)])
     quad('tile',[(x1,ya,z1-.023),(x1,yb,z1-.023),(x1,yb,z1),(x1,yc,z1+.017),(x1,ya,z1)],[(0,0),(1,0),(1,.10),(.5,.12),(0,.1)])
  for y in [y0,y1]:line('oak',(0,y,ridge),(s*w,y,eave),.13)
  line('oak',(s*w,y0,eave),(s*w,y1,eave),.17)
 line('tile',(0,y0,ridge+.05),(0,y1,ridge+.05),.13)
def church(low=False):
 global BAT,COL
 BAT=defaultdict(Batch);COL=[];R.seed(1487)
 # 5.85m-wide nave, 6m long. Tower projects west (Godot +Z).
 solid('stone','Nave floor',0,1.00,-.213,5.75,5.9,.475,True)
 solid('stone','Tower floor',0,-2.95,-.213,2.7,2.22,.475,True)
 solid('ashlar','Entry threshold',0,-4.04,-.04,2.12,.33,.13,True)
 # flagstone rows spread across interior
 if not low:
  for i in range(10):
   for j in range(9):
    x=-2.43+i*.54;y=-1.60+j*.59
    box('ashlar',x,y,.024,.526,.574,.012)
 # side windows
 wh=[(-.65,.43,1.40,3.03,3.80),(1.80,.43,1.40,3.03,3.80)]
 for s in [-1,1]:
  x=s*2.83
  wall(-1.85,3.85,x-.18,x+.18,4.42,wh,'side',low,s)
  collider('Nave flank '+str(s),(x,1.0,2.25),(.36,5.70,4.30))
  for c,w,b,sp,pk in wh:
   molding(c,w,b,sp,pk,x+s*.18,'side',s);glass(c,w,b,sp,pk,x,'side',low)
   # inner stone ledge; visible reveals
   slab('ashlar',c-w-.10,c+w+.10,b-.12,b,x-.26,x+.26,'side')
  # tiered buttresses; splayed cap, not intersecting windows
  for yy in [-1.57,.58,3.53]:
   solid('ashlar','Buttress',s*3.13,yy,.48,.58,.72,.96,True)
   solid('stone','Buttress',s*3.08,yy,1.85,.46,.54,2.25,True)
   taper('ashlar',s*3.04,yy,2.97,3.47,.53,.30)
  solid('ashlar','Cornice',s*2.85,1.0,4.34,.40,5.8,.12)
  solid('ashlar','Plinth',s*2.85,1.0,.38,.42,5.85,.24)
 # eastern back chancel with largest stained window and dressed surround
 back=[(0,.70,1.32,2.92,4.10)]
 wall(-2.66,2.66,3.65,3.94,4.42,back,'front',low,1)
 collider('East wall',(0,3.79,2.25),(5.5,.30,4.4))
 molding(0,.70,1.32,2.92,4.10,3.94,'front',1);glass(0,.70,1.32,2.92,4.10,3.79,'front',low)
 # nave gables, roof and external stepped foundation detail
 for y in [-1.85,3.82]:
  shape('stone',[(-2.78,4.40),(2.78,4.40),(0,6.42)],y-.15,y+.15)
  for s in [-1,1]:line('ashlar',(s*2.79,y,4.40),(0,y,6.42),.095)
 roof(low,-2.02,4.06,3.05,4.43,6.52)
 # west front façade shoulders to tower, genuine open central path
 for s in [-1,1]:
  slab('stone',1.25 if s>0 else -2.66,2.66 if s>0 else -1.25,.1,4.42,-2.00,-1.73)
  collider('West shoulder '+str(s),(s*1.955,-1.865,2.25),(1.41,.27,4.30))
 # inlet tower, actual two aligned arch passages, no decorative door across
 entry=[(0,.90,.02,2.18,3.05)]
 wall(-1.38,1.38,-4.04,-3.69,5.6,entry,'front',low,-1)
 molding(0,.90,.10,2.18,3.05,-4.04,'front',-1,True)
 # portal outer pilasters and visually open timber doors folded against side walls
 for s in [-1,1]:
  solid('ashlar','West entry jamb',s*1.145,-3.88,1.09,.49,.35,1.98,True)
  solid('stone','West arch jumper',s*1.245,-3.88,2.70,.22,.35,1.22)
  # collar along interior: optional open folded leaves do not reduce portal clear span
  for i in range(4):
   box('planks',s*1.09,-3.53+i*.177,1.13,.09,.16,2.04)
  for z in [.45,1.83]:box('iron',s*1.03,-3.265,z,.06,.64,.06)
  box('ashlar',s*1.43,-3.79,.32,.23,.47,.40)
 # two remaining tower side walls and a completely open passage to nave
 for s in [-1,1]:
  wall(-3.69,-1.85,s*1.255-.125,s*1.255+.125,5.6,[],'side',low,s)
  collider('Tower side '+str(s),(s*1.255,-2.77,2.85),(.25,1.84,5.5))
 # Collide wall above entry, side piers preserve exact 1.8m opening
 collider('West upper portal',(0,-3.865,4.4),(2.76,.35,2.7))
 solid('stone','Tower rear upper',0,-1.87,4.52,2.76,.28,2.14)
 # bell chamber stone plinth and actual louvred pointed openings, all four sides
 solid('ashlar','Belfry band',0,-2.95,5.68,2.88,2.45,.24)
 # wall section with raised frame
 for y,s in [(-4.035,-1),(-1.87,1)]:
  wall(-1.38,1.38,y-.11,y+.11,7.53,[(0,.47,6.02,6.79,7.29)],'front',low,s,5.80)
  molding(0,.47,6.02,6.79,7.29,y+s*.12,'front',s)
  for j in range(6):box('oak',0,y,6.10+j*.13,.88,.16,.065)
 for s in [-1,1]:
  x=s*1.255
  wall(-3.82,-2.04,x-.125,x+.125,7.53,[(-2.93,.44,6.02,6.79,7.29)],'side',low,s,5.80)
  molding(-2.93,.44,6.02,6.79,7.29,x+s*.125,'side',s)
  for j in range(6):box('oak',x,-2.93,6.10+j*.13,.16,.83,.065)
 solid('ashlar','Belfry crown',0,-2.95,7.63,2.94,2.53,.22)
 # Pyramidal steep roof with four independent *properly UV mapped* faces.
 zlo=7.76;zhi=10.22;r0=1.375;r1=.065;cy=-2.95
 def rad(z):return r0+(r1-r0)*(z-zlo)/(zhi-zlo)
 def pt(face,z,u,n=0):
  r=rad(z);aa=(r+n);v=u*r
  return [(v,cy-aa,z), (aa,cy+v,z),(-v,cy+aa,z),(-aa,cy-v,z)][face]
 for f in range(4):
  quad('roof',[pt(f,zlo,-1),pt(f,zlo,1),pt(f,zhi,1),pt(f,zhi,-1)],[(0,0),(3.1,0),(1.6,3.8),(1.45,3.8)])
  if not low:
   rows=15
   for i in range(rows):
    zb=zlo+(zhi-zlo)*i/rows;zt=min(zhi,zb+(zhi-zlo)*1.12/rows)
    n=max(1,math.ceil(rad(zb)*2/.27))
    uvw=2/n;off=(i%2)*uvw*.5
    edges=[-1]+[-1+off+k*uvw for k in range(n+1) if -1.0+.08<-1+off+k*uvw<.92]+[1]
    for a,b in zip(edges,edges[1:]):
     # separate overlapping shingles; cap top and bottom small widths, non-overlap between adjacent faces.
     b-=min(.027,(b-a)*.06);a+=min(.014,(b-a)*.04)
     if b-a<=.01:continue
     m=(a+b)/2
     pa=pt(f,zb,a,.027);pb=pt(f,zb,b,.027);pm=pt(f,zb,m,.038);qa=pt(f,zt,a,.016);qb=pt(f,zt,b,.016);qm=pt(f,zt,m,.025)
     quad('tile',[pa,pm,qm,qa],[(0,0),(.5,0),(.5,1),(0,1)])
     quad('tile',[pm,pb,qb,qm],[(.5,0),(1,0),(1,1),(.5,1)])
     quad('tile',[pt(f,zb,a,.004),pt(f,zb,b,.004),pb,pm,pa],[(0,0),(1,0),(1,.08),(.5,.12),(0,.08)])
  # thin raised ridge cap along each sloping hip, not a wide flat strip.
  p0=pt(f,zlo,1,.006);p1=pt(f,zhi,1,.006)
  line('tile',p0,p1,.07)
 beam_between('iron',(0,-2.95,10.15),(0,-2.95,10.81),.055)
 beam_between('iron',(-.24,-2.95,10.59),(.24,-2.95,10.59),.045)
 # interior barrel-like pointed timber rib ceiling (roof exposed behind), genuine assembled beams.
 for y in [-1.47,.49,2.43,3.54]:
  for s in [-1,1]:
   pts=[(s*2.57,y,3.82),(s*2.28,y,4.35),(s*1.58,y,5.00),(s*.77,y,5.60),(0,y,5.92)]
   for a,b in zip(pts,pts[1:]):line('oak',a,b,.14)
   box('ashlar',s*2.57,y,3.76,.35,.30,.22)
 for x in [-2.32,-1.58,-.8,0,.8,1.58,2.32]:
  z=5.9-(abs(x)/2.57)**1.25*2.02
  line('oak',(x,-1.55,z),(x,3.62,z),.075)
 # benches open passage x +-0.86 and free aisle, no modern furniture
 for y in [-.63,.40,1.43]:
  for s in [-1,1]:
   x=s*1.70
   solid('oak','Bench seat',x,y,.52,1.48,.35,.09,False)
   collider('Bench '+str(s)+' '+str(y),(x,y,.32),(1.48,.40,.64))
   for dx in [-.55,.55]:
    box('oak',x+dx,y,.26,.12,.32,.45)
   box('planks',x,y+.14,.77,1.48,.09,.27)
   for dx in [-.55,.55]:box('oak',x+dx,y+.14,.72,.09,.10,.53)
 # sanctuary stone altar with cloth retable, triptych painted geometric devotional motif
 solid('ashlar','Altar',0,3.00,.54,1.70,.64,.88,True)
 solid('ashlar','Altar mensa',0,3.00,1.04,1.94,.76,.14,False)
 solid('cloth','Altar frontal',0,2.604,.75,1.54,.035,.52)
 for s in [-1,1]:
  box('emblem_gold',s*.55,2.579,.76,.028,.02,.43)
 for x in [-.61,0,.61]:
  box('oak',x,3.25,1.45,.58,.11,.73)
  box('emblem_red',x,3.175,1.45,.49,.035,.63)
  box('emblem_gold',x,3.15,1.47,.04,.018,.43)
  box('emblem_gold',x,3.15,1.53,.23,.018,.036)
 for x in [-.56,.56]:
  box('emblem_gold',x,2.89,1.18,.15,.15,.10)
  box('wax',x,2.89,1.37,.07,.07,.28)
 # sanctuary lectern and baptismal font
 solid('oak','Lectern',-1.95,2.7,.53,.26,.26,.86,True)
 box('oak',-1.95,2.7,1.02,.58,.42,.09)
 taper('ashlar',2.03,-1.48,.1,.76,.42,.32);taper('ashlar',2.03,-1.48,.76,.90,.55,.49)
 collider('Font',(2.03,-1.48,.50),(.55,.55,.80))
 return finish('Church_LOD1' if low else 'Church')
def clear_scene():
 for ob in list(bpy.data.objects):bpy.data.objects.remove(ob,do_unlink=True)
def validate(objs,kind):
 vertices=[];faces=[];tris=0
 for o in objs:
  me=o.data;me.calc_loop_triangles();tris+=len(me.loop_triangles)
  assert len(me.uv_layers)==1
  if any(t.area<1e-10 for t in me.loop_triangles):
   print('WARNING tiny triangles',o.name,sum(t.area<1e-10 for t in me.loop_triangles),flush=True)
  ix=len(vertices);vertices.extend([v.co.copy() for v in me.vertices]);faces.extend([tuple(ix+v for v in p.vertices) for p in me.polygons if p.area>1e-10])
 bvh=BVHTree.FromPolygons(vertices,faces)
 tests=[]
 # passage along +Godot Z to -Z (Blender negative Y -> positive Y)
 for x in [-.67,-.32,0,.32,.67]:
  for z in [.25,.95,1.84]:
   h=bvh.ray_cast(Vector((x,-4.48,z)),Vector((0,1,0)),5.33)[0]
   tests.append((f'entry x{x} h{z}',h is None,None if h is None else list(h)))
 for s in [-1,1]:
  p=bvh.ray_cast(Vector((s*4,1.03,1.02)),Vector((-s,0,0)),3)[0]
  tests.append((f'side wall {s}',p is not None,None if p is None else list(p)))
 p=bvh.ray_cast(Vector((0,0,1.4)),Vector((0,0,-1)),2)[0]
 tests.append(('floor',p is not None and .0<p.z<.04,None if p is None else list(p)))
 print(kind,tests,flush=True)
 assert all(t[1] for t in tests)
 bounds=[[min(v[i] for v in vertices),max(v[i] for v in vertices)] for i in range(3)]
 print('BOUNDS',bounds,flush=True);assert bounds[0][1]-bounds[0][0]<=7 and bounds[1][1]-bounds[1][0]<=8.5
 return {'triangles':tris,'bounds_blender':bounds,'mesh_count':len(objs),'checks':tests}

reset();results={}
for name,low in [('Church',False),('Church_LOD1',True)]:
 clear_scene();objs=church(low);results[name]=validate(objs,name);results[name].update(export(objs,name))
 if low: (OUT/'ChurchCollision.json').write_text(json.dumps(COL,indent=2))
(OUT/'metrics.json').write_text(json.dumps(results,indent=2))
clear_scene();high=church(False)
c=bpy.data.collections.new('Church high');bpy.context.scene.collection.children.link(c)
for o in high:
 for old in list(o.users_collection):old.objects.unlink(o)
 c.objects.link(o)
low=church(True)
c=bpy.data.collections.new('Church LOD1');bpy.context.scene.collection.children.link(c)
for o in low:
 for old in list(o.users_collection):old.objects.unlink(o)
 c.objects.link(o)
c.hide_render=True;c.hide_viewport=True
scene=bpy.context.scene;scene.render.engine='CYCLES';scene.cycles.samples=12;scene.cycles.use_denoising=False
scene.render.resolution_x=850;scene.render.resolution_y=1000;scene.render.resolution_percentage=100
scene.world=bpy.data.worlds.new('Studio');scene.world.use_nodes=True;scene.world.node_tree.nodes.get('Background').inputs['Color'].default_value=(.24,.24,.24,1);scene.world.node_tree.nodes.get('Background').inputs['Strength'].default_value=.60
bpy.ops.mesh.primitive_plane_add(size=200,location=(0,0,-.46));floor=bpy.context.object;floor.name='StudioFloor'
m=bpy.data.materials.new('StudioFloor');m.diffuse_color=(.18,.19,.20,1);floor.data.materials.append(m)
def area(n,pos,power,size,target=(0,0,4)):
 d=bpy.data.lights.new(n,'AREA');d.energy=power;d.shape='DISK';d.size=size;o=bpy.data.objects.new(n,d);scene.collection.objects.link(o);o.location=pos;o.rotation_euler=(Vector(target)-o.location).to_track_quat('-Z','Y').to_euler()
area('Key',(-6,-8,12),3500,8);area('Fill',(7,-4,9),2200,7);area('Rim',(4,7,10),2500,7)
d=bpy.data.cameras.new('StudioCamera');cam=bpy.data.objects.new('StudioCamera',d);scene.collection.objects.link(cam);scene.camera=cam
cam.location=(11,-15,10.5);cam.rotation_euler=(Vector((0,0,4.7))-cam.location).to_track_quat('-Z','Y').to_euler();d.type='ORTHO';d.ortho_scale=13.0
scene.view_settings.view_transform='AgX';scene.render.image_settings.file_format='PNG'
bpy.ops.file.pack_all();bpy.ops.wm.save_as_mainfile(filepath=str(OUT/'ChurchSource.blend'))
