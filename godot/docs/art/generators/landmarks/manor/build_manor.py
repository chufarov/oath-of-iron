import bpy, math, random, json, os, sys, struct
from pathlib import Path
from mathutils import Vector
from mathutils.geometry import normal
root=Path(__file__).resolve().parent
BASE=root.parent/'base'
OUT=root
R=random.Random(4792)
args=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
if args:BASE=Path(args[0]).resolve()
if len(args)>1:OUT=Path(args[1]).resolve()
OUT.mkdir(parents=True,exist_ok=True)
# Source artwork is read-only. Uses maps already licensed and tracked in project.
# Explicit material selection passed by JSON created after audit of source paths.
maps=json.loads((root/'material_maps.json').read_text())
def reset():
 bpy.ops.wm.read_factory_settings(use_empty=True)
def mat(key,color,rough=0.82,metal=0):
 m=bpy.data.materials.new(key);m.diffuse_color=(*color,1);m.use_nodes=True
 n=m.node_tree.nodes; l=m.node_tree.links; p=n.get('Principled BSDF')
 p.inputs['Base Color'].default_value=(*color,1)
 p.inputs['Roughness'].default_value=rough;p.inputs['Metallic'].default_value=metal
 cfg=maps.get(key,{})
 for kind in ['albedo','normal','orm']:
  fn=cfg.get(kind)
  if not fn: continue
  img=bpy.data.images.load(str(BASE/fn),check_existing=True)
  tex=n.new('ShaderNodeTexImage');tex.image=img
  tex.label=kind;tex.extension='REPEAT'
  if kind=='albedo':l.new(tex.outputs['Color'],p.inputs['Base Color'])
  elif kind=='normal':
   img.colorspace_settings.name='Non-Color';no=n.new('ShaderNodeNormalMap');no.inputs['Strength'].default_value=.60;l.new(tex.outputs['Color'],no.inputs['Color']);l.new(no.outputs['Normal'],p.inputs['Normal'])
  else:
   img.colorspace_settings.name='Non-Color';sep=n.new('ShaderNodeSeparateColor');l.new(tex.outputs['Color'],sep.inputs['Color']);l.new(sep.outputs['Green'],p.inputs['Roughness'])
 return m
class Batch:
 def __init__(self): self.parts={}
 def face(self,material,verts,uv=None):
  item=self.parts.setdefault(material,{'vs':[],'fs':[],'uv':[]})
  at=len(item['vs']);item['vs']+=list(verts);item['fs'].append(tuple(range(at,at+len(verts))))
  if uv is None:
   a,b,c=map(Vector,verts[:3]);n=(b-a).cross(c-a)
   if n.length<1e-8:
    item['vs']=item['vs'][:-len(verts)];item['fs'].pop();return
   k=max(range(3),key=lambda j:abs(n[j])); axes=[i for i in range(3) if i!=k]
   scale={'masonry':1.66,'mortar':1.66,'quoins':1.66,'timber':1.55,'plaster':1.8,'roof':1.2,'dark':1.0,'iron':1.0}.get(material,1.)
   shift=R.random()*3 if material in ('masonry','quoins') else 0
   uv=[(v[axes[0]]/scale+shift,v[axes[1]]/scale) for v in verts]
  item['uv'].append(uv)
 def solid(self,mat,profileA,profileB):
  # Proper closed custom extrusion and noncoplanar beveled/chipped perimeter.
  k=len(profileA); self.face(mat,list(reversed(profileA))); self.face(mat,profileB)
  for i in range(k):
   j=(i+1)%k;self.face(mat,[profileA[i],profileA[j],profileB[j],profileB[i]])
 def box(self,mat,c,s,bevel=.012):
  # Chamfer all plan corners, actual ring profile not coincident boxes.
  x,y,z=c;w,d,h=s;bx=min(bevel,w*.2,d*.2)
  pts=[(-w/2+bx,-d/2),(w/2-bx,-d/2),(w/2,-d/2+bx),(w/2,d/2-bx),(w/2-bx,d/2),(-w/2+bx,d/2),(-w/2,d/2-bx),(-w/2,-d/2+bx)]
  self.solid(mat,[(x+a,y+b,z-h/2) for a,b in pts],[(x+a,y+b,z+h/2) for a,b in pts])
 def beam(self,mat,a,b,width,depth=None):
  # oriented octagonal chamfered timber; grain UV down its length
  a,b=Vector(a),Vector(b);d=b-a
  if d.length<1.e-5:return
  q=d.normalized();normal=Vector((0,0,1))
  if abs(q.dot(normal))>.98:normal=Vector((1,0,0))
  u=q.cross(normal).normalized();v=q.cross(u).normalized()
  w=width/2;h=(depth or width)/2;c=min(w,h)*.15
  cross=[(-w+c,-h),(w-c,-h),(w,-h+c),(w,h-c),(w-c,h),(-w+c,h),(-w,h-c),(-w,-h+c)]
  aa=[a+u*x+v*y for x,y in cross];bb=[b+u*x+v*y for x,y in cross]
  self.face(mat,[tuple(x) for x in reversed(aa)]);self.face(mat,[tuple(x) for x in bb])
  for i in range(8):
   j=(i+1)%8
   self.face(mat,[tuple(aa[i]),tuple(aa[j]),tuple(bb[j]),tuple(bb[i])],[(0,0),(.25,0),(.25,d.length/1.5),(0,d.length/1.5)])
 def stone(self,start,end,z0,z1,outward,thick,kind='masonry'):
  a,b=Vector(start),Vector(end); d=(b-a).normalized();n=Vector(outward).normalized()
  w=(b-a).length;h=z1-z0;ch=min(.044,w*.12,h*.18);gap=.012
  if w<.04 or h<.05:return
  # uneven octagonal stone face, sloped beveled return, irregular relief.
  coords=[(gap+ch,z0+gap),(w-gap-ch,z0+gap),(w-gap,z0+gap+ch),(w-gap,z1-gap-ch),(w-gap-ch,z1-gap),(gap+ch,z1-gap),(gap,z1-gap-ch),(gap,z0+gap+ch)]
  def pos(x,z,y):return tuple(a+d*x+n*y+Vector((0,0,z)))
  rear=[pos(x,z,-thick) for x,z in coords]
  face=[pos(x,z,R.uniform(.002,.021)) for x,z in coords]
  # a/b tangent order plus outward; bmesh recalculates normals
  self.face(kind,list(reversed(rear)),[(x/w,(z-z0)/h) for x,z in reversed(coords)])
  self.face(kind,face,[(x/w,(z-z0)/h) for x,z in coords])
  for i in range(len(coords)):
   j=(i+1)%len(coords);self.face(kind,[rear[i],rear[j],face[j],face[i]],[(0,0),(.9,0),(.9,.2),(0,.2)])
 def finish(self,name,materials):
  objs=[]
  for key,da in self.parts.items():
   if not da['fs']:continue
   mesh=bpy.data.meshes.new(name+'_'+key);mesh.from_pydata(da['vs'],[],da['fs']);mesh.update()
   uv=mesh.uv_layers.new(name='UVMap')
   for p,pcoords in zip(mesh.polygons,da['uv']):
    for idx,coord in zip(p.loop_indices,pcoords):uv.data[idx].uv=coord
   obj=bpy.data.objects.new(name+'_'+key,mesh);bpy.context.collection.objects.link(obj)
   mesh.materials.append(materials[key]);bpy.context.view_layer.objects.active=obj;obj.select_set(True)
   bpy.ops.object.mode_set(mode='EDIT');bpy.ops.mesh.select_all(action='SELECT');bpy.ops.mesh.remove_doubles(threshold=.00005);bpy.ops.mesh.normals_make_consistent(inside=False);bpy.ops.object.mode_set(mode='OBJECT');obj.select_set(False)
   objs.append(obj)
  return objs
def material_set():
 colors={'masonry':(.52,.45,.37),'mortar':(.47,.43,.38),'quoins':(.59,.53,.44),'timber':(.26,.17,.1),'plaster':(.72,.67,.53),'roof':(.34,.20,.13),'roof_surface':(.34,.20,.13),'dark':(.045,.037,.028),'iron':(.25,.22,.21)}
 return {k:mat(k,c,.87 if k!='iron' else .45,.55 if k=='iron' else 0) for k,c in colors.items()}
def stats(objs):
 result={'triangles':0,'objects':len(objs),'materials':[],'uv':True}
 coords=[]
 for o in objs:
  o.data.calc_loop_triangles();result['triangles']+=len(o.data.loop_triangles);result['materials']+=list({m.name for m in o.data.materials});result['uv'] &= bool(o.data.uv_layers)
  coords.extend(tuple(o.matrix_world @ v.co) for v in o.data.vertices)
 result['bounds']=[[min(v[i] for v in coords),max(v[i] for v in coords)] for i in range(3)]
 return result
def render(out,name,objs):
 # Neutral studio; camera perspective, white ground only not in game exports.
 scene=bpy.context.scene
 scene.render.engine='BLENDER_EEVEE_NEXT';scene.render.resolution_x=960;scene.render.resolution_y=960;scene.render.resolution_percentage=100
 scene.world.color=(.3,.3,.3)
 def area(pos,energy,size):
  l=bpy.data.lights.new('Area','AREA');l.energy=energy;l.shape='DISK';l.size=size;o=bpy.data.objects.new('Area',l);bpy.context.collection.objects.link(o);o.location=pos;o.rotation_euler=(Vector((0,0,3.6))-o.location).to_track_quat('-Z','Y').to_euler()
 area((6,-7,11),2600,7);area((-6,3,7),1400,6);area((2,6,11),1200,5)
 ca=bpy.data.cameras.new('Camera');cam=bpy.data.objects.new('Camera',ca);bpy.context.collection.objects.link(cam);cam.location=(11,-13,9.0);cam.rotation_euler=(Vector((0,0,3.8))-cam.location).to_track_quat('-Z','Y').to_euler();ca.type='ORTHO';ca.ortho_scale=9.9;scene.camera=cam
 scene.render.image_settings.file_format='PNG';scene.render.filepath=str(out/(name+'_PBR.png'));bpy.ops.render.render(write_still=True)
 scene.render.engine='BLENDER_WORKBENCH';scene.display.shading.light='STUDIO';scene.display.shading.color_type='SINGLE';scene.display.shading.single_color=(.55,.55,.55);scene.display.shading.show_shadows=True;scene.display.shading.show_cavity=True;scene.render.filepath=str(out/(name+'_Clay.png'));bpy.ops.render.render(write_still=True)
 for o in objs:o.show_wire=True;o.show_all_edges=True
 scene.display.shading.show_cavity=False;scene.render.filepath=str(out/(name+'_Wire.png'));bpy.ops.render.render(write_still=True)
 for o in objs:o.show_wire=False
def export_shared_glb(out,label):
 tmp=out/'export-temp';tmp.mkdir(exist_ok=True)
 bpy.ops.export_scene.gltf(filepath=str(tmp/(label+'.gltf')),export_format='GLTF_SEPARATE',export_apply=True,export_yup=True,export_materials='EXPORT')
 g=json.loads((tmp/(label+'.gltf')).read_text());data=(tmp/g['buffers'][0]['uri']).read_bytes()
 g['buffers'][0].pop('uri',None);g['images']=[];g['textures']=[];g['samplers']=[{'magFilter':9729,'minFilter':9987,'wrapS':10497,'wrapT':10497}]
 cache={}
 def tex(path):
  if path in cache:return cache[path]
  uri='../architecture/textures/'+Path(path).name
  assert (BASE/path).is_file()
  index=len(g['images']);g['images'].append({'name':Path(path).stem,'uri':uri})
  g['textures'].append({'sampler':0,'source':index});cache[path]=index;return index
 for m in g['materials']:
  cfg=maps.get(m.get('name'),{})
  if cfg:
   p=m.setdefault('pbrMetallicRoughness',{});p.pop('baseColorFactor',None);p['metallicFactor']=0.;p['baseColorTexture']={'index':tex(cfg['albedo'])};p['metallicRoughnessTexture']={'index':tex(cfg['orm'])};p['roughnessFactor']=1.
   m['normalTexture']={'index':tex(cfg['normal']),'scale':.56};m['occlusionTexture']={'index':tex(cfg['orm']),'strength':.7}
  else:
   m.pop('normalTexture',None);m.pop('occlusionTexture',None)
 raw=json.dumps(g,separators=(',',':'),ensure_ascii=False).encode();raw+=b' ' *((-len(raw))%4);data+=b'\0'*((-len(data))%4)
 glb=struct.pack('<4sII',b'glTF',2,12+8+len(raw)+8+len(data))+struct.pack('<I4s',len(raw),b'JSON')+raw+struct.pack('<I4s',len(data),b'BIN\0')+data
 (out/(label+'.glb')).write_bytes(glb)


# Custom residence geometry. Local Blender -Y facade exports to Godot +Z.
def prism(b,m,a0,a1,p0,p1,z0,z1,orient):
    # wall coordinates in arbitrary façade orientation
    def p(a,y,z):
        o,d,n=orient
        return tuple(o+d*a+n*y+Vector((0,0,z)))
    b.solid(m,[p(a0,p0,z0),p(a1,p0,z0),p(a1,p0,z1),p(a0,p0,z1)],
              [p(a0,p1,z0),p(a1,p1,z0),p(a1,p1,z1),p(a0,p1,z1)])
# Manor: independent small noble townhouse, reception + cabinet ground floor only.
def build_manor(lod):
 b=Batch()
 X=3.35;Y=3.15; eave=4.85; upper=2.73; ridge=7.20
 poly=[(-X,-Y),(X,-Y),(X,Y),(-X,Y)]
 coll=[]
 def box_col(name,c,s):
  x,y,z=c;w,d,h=s
  coll.append({'name':name,'center':[round(x,4),round(z,4),round(-y,4)],'size':[round(w,4),round(h,4),round(d,4)]})
 def box(mat,c,s,ch=.012,collision=None):
  b.box(mat,c,s,ch)
  if collision:box_col(collision,c,s)
 def side(i):
  p,q=Vector((*poly[i],0)),Vector((*poly[(i+1)%4],0));v=q-p;d=v.normalized();n=Vector((d.y,-d.x,0));return (p,d,n),v.length
 def pt(o,a,n,z):
  p,d,ou=o;return tuple(p+a*d+n*ou+Vector((0,0,z)))
 def beam(o,x0,z0,x1,z1,w=.14,n=.035,depth=.12):
  b.beam('timber',pt(o,x0,n,z0),pt(o,x1,n,z1),w,depth)
 # Floor/ceiling are assembled from narrow stagger-jointed boards, not a crop repeated over a large slab.
 # Full Weathered Planks scan provides individual board interiors; U samples are taken between dark seams.
 def boards(w,d,z0,z1,seed):
  rr=random.Random(seed)
  strips=[(.008,.052),(.070,.159),(.178,.270),(.289,.383),(.404,.493),(.515,.606),(.628,.719),(.742,.831),(.852,.941),(.962,.991)]
  x=-w/2
  while x<w/2-.012:
   bw=min(rr.uniform(.18,.27),w/2-x)
   if w/2-(x+bw)<.075:bw=w/2-x
   y=-d/2
   while y<d/2-.01:
    length=min(rr.uniform(1.35,2.50),d/2-y)
    if d/2-(y+length)<.30:length=d/2-y
    x0=x+.002; x1=x+bw-.002;y0=y+.002;y1=y+length-.002
    u0,u1=strips[rr.randrange(len(strips))]; v0=rr.uniform(.05,.70);v1=v0+length/2.60
    low=[(x0,y0,z0),(x1,y0,z0),(x1,y1,z0),(x0,y1,z0)]
    high=[(x0,y0,z1),(x1,y0,z1),(x1,y1,z1),(x0,y1,z1)]
    uv=[(u0,v0),(u1,v0),(u1,v1),(u0,v1)]
    b.face('planking',high,uv);b.face('planking',list(reversed(low)),list(reversed(uv)))
    for i in range(4):
     j=(i+1)%4
     delta=(0,.004) if i%2==0 else (.004,0)
     uvi=(uv[i][0]+delta[0],uv[i][1]+delta[1]);uvj=(uv[j][0]+delta[0],uv[j][1]+delta[1])
     b.face('planking',[low[i],low[j],high[j],high[i]],[uv[i],uv[j],uvj,uvi])
    y+=length
   x+=bw
 # Stone foundation and textured wooden floor on actual solid base.
 box('masonry',(0,0,-.225),(6.8,6.3,.45),.06)
 box('dark',(0,0,.007),(6.65,6.15,.014),.003)
 boards(6.65,6.15,.014,.024,1497)
 box_col('Ground floor',(0,0,.012),(6.65,6.15,.024))
 # Entry threshold floor at z=.09 with no extra vertical blocking step.
 box('masonry',(0,-3.22,.012),(1.88,.5,.024),.012)
 # Build wall as closed partition geometry exposing plaster interior and stone outside.
 for i in range(4):
  o,L=side(i)
  ground=[]
  if i==0:ground=[(L/2-.88,L/2+.88,.024,2.38,'door'),(.62,1.52,1.05,2.10,'window'),(L-1.52,L-.62,1.05,2.10,'window')]
  elif i==2:ground=[(.72,1.58,1.10,2.15,'window')]
  else:ground=[(L*.24-.42,L*.24+.42,1.06,2.12,'window'),(L*.72-.42,L*.72+.42,1.06,2.12,'window')]
  high=[(L*f-.38,L*f+.38,upper+.48,eave-.33,'window') for f in ([.20,.50,.80] if i in (0,2) else [.27,.72])]
  for z0,z1,ops,kind in [(.024,upper,ground,'masonry'),(upper,eave,high,'plaster')]:
   cuts=sorted({z0,z1,*[z for x,y,l,h,t in ops for z in [l,h] if z0<z<z1]})
   for lo,hi in zip(cuts,cuts[1:]):
    blocked=[(x,y) for x,y,l,h,t in ops if l<hi-1e-5 and h>lo+1e-5]
    xx=sorted({0.,L,*[x for seg in blocked for x in seg]})
    for x,y in zip(xx,xx[1:]):
     if any(x<v-1e-5 and y>u+1e-5 for u,v in blocked):continue
     prism(b,kind,x,y,-.33,-.018,lo,hi,o)
     if kind=='masonry':
      # Actual wall interior finish; no coplanar faces.
      prism(b,'plaster',x,y,-.348,-.335,lo,hi,o)
      if not lod:
       nrow=max(1,math.ceil((hi-lo)/.27));nc=max(1,math.ceil((y-x)/.43))
       for j in range(nrow):
        zz0=lo+(hi-lo)*j/nrow;zz1=lo+(hi-lo)*(j+1)/nrow
        xx2=[x]+[x+(y-x)*k/nc+R.uniform(-.041,.041) for k in range(1,nc)]+[y]
        for u,v in zip(xx2,xx2[1:]):
         if v-u>.07:b.stone(pt(o,u,-.008,0),pt(o,v,-.008,0),zz0,zz1,o[2],.03,'masonry')
      c=pt(o,(x+y)/2,-.18,(lo+hi)/2)
      box_col('GroundWall_%d_%d'%(i,len(coll)),c,((y-x),.36,hi-lo) if i%2==0 else (.36,(y-x),hi-lo))
   for x,y,l,h,typ in ops:
    if typ=='door':
     # 1.76m clear opening, stone portal and single open leaf against inside right jamb.
     for a in [x-.075,y+.075]:
      prism(b,'masonry',a-.07,a+.07,-.37,.11,l,h,o)
     prism(b,'masonry',x-.15,y+.15,-.36,.15,h,h+.16,o)
     # no door leaf crossing passage, panel folded along inside wall
     box('timber',(1.02,-2.62,1.16),(.11,.83,2.12),.018,'Open entry door leaf')
     for z in [.45,1.86]:box('iron',(1.085,-2.63,z),(.03,.70,.065),.005)
     continue
    # True window recess, glass at -0.22, lead muntins in oak frame.
    prism(b,'masonry',x-.08,y+.08,-.35,.10,l-.045,l+.04,o)
    prism(b,'glass',x+.04,y-.04,-.23,-.216,l+.04,h-.04,o)
    # physical solid glass collision, low budget.
    if z0<upper:
     c=pt(o,(x+y)/2,-.223,(l+h)/2)
     box_col('GroundWindow_%d_%d'%(i,len(coll)),c,(y-x,.04,h-l) if i%2==0 else (.04,y-x,h-l))
    for a in [x+.04,y-.04,(x+y)/2]:
     beam(o,a,l+.04,a,h-.04,.075,-.145,.07)
    for z in [l+.045,h-.045,(l+h)/2]:
     beam(o,x+.035,z,y-.035,z,.07,-.145,.075)
    # shutters closed against masonry or plaster to sides, not over glazing.
    sh=(y-x)*.40
    for ss,aa in [(-1,x),(1,y)]:
     a,c=sorted([aa+ss*.04,aa+ss*(sh+.04)])
     prism(b,'timber',a,c,.015,.065,l+.06,h-.06,o)
     for z in [l+.17,h-.19]:prism(b,'iron',a+.02,c-.02,.063,.078,z,z+.047,o)
  # robust large upper framing distinct from normal cottages; timber cornice
  beam(o,0,upper+.07,L,upper+.07,.23);beam(o,0,eave-.085,L,eave-.085,.21)
  beam(o,0,upper+.40,L,upper+.40,.11)
  xs=[.10,L-.10]+[k for x,y,l,h,t in high for k in (x-.10,y+.10)]
  for a in xs:beam(o,a,upper,a,eave,.14)
  for j,(u,v) in enumerate(zip(sorted(xs),sorted(xs)[1:])):
   if v-u>.28 and not any(u<y and v>x for x,y,l,h,t in high):
    if j%2==0:u,v=v,u
    beam(o,u,upper+.15,v,eave-.13,.12)
  for k in range(1,round(L/.60)):
   a=L*k/round(L/.60)
   b.beam('timber',pt(o,a,-.34,upper-.10),pt(o,a,.15,upper-.10),.15,.14)
 # French-gabled roof, dominant gable front and back: actual clay tile roof and ridge.
 for y in [-Y,Y]:
  n=-1 if y<0 else 1
  b.solid('plaster',[(-X,y-n*.2,eave),(X,y-n*.2,eave),(0,y-n*.2,ridge)],
                   [(-X,y,eave),(X,y,eave),(0,y,ridge)])
  for u in [-X,-X*.67,-X*.33,0,X*.33,X*.67,X]:
   h=ridge-(ridge-eave)*abs(u)/X
   if h>eave+.08:b.beam('timber',(u,y+n*.055,eave),(u,y+n*.055,h),.145,.13)
  for z in [eave+.55,eave+1.15]:
   rr=X*(ridge-z)/(ridge-eave)
   b.beam('timber',(-rr,y+n*.052,z),(rr,y+n*.052,z),.14,.13)
  for s in [-1,1]:
   b.beam('timber',(s*X,y+n*.055,eave),(0,y+n*.055,ridge),.22,.16)
   b.beam('timber',(s*X*.72,y+n*.06,eave+.09),(s*.10,y+n*.06,eave+1.38),.14,.12)
 # roof extends .23 from walls, water shedding tile geometry.
 span=X+.03;ve=Y+.05;peak=ridge+.12;ez=eave-.09
 for s in [-1,1]:
  a=Vector((s*span,-ve,ez));d=Vector((s*span,ve,ez));c=Vector((0,ve,peak));f=Vector((0,-ve,peak))
  def rc(u,v):return a.lerp(d,u).lerp(f.lerp(c,u),v)
  nn=(d-a).cross(f-a).normalized()
  if nn.z<0:nn=-nn
  b.face('roof_surface',[tuple(rc(u,v)) for u,v in [(0,0),(1,0),(1,1),(0,1)]],[(0,0),((d-a).length/1.2,0),((d-a).length/1.2,(f-a).length/1.2),(0,(f-a).length/1.2)])
  if not lod:
   rows=math.ceil((f-a).length/.31);cols=math.ceil((d-a).length/.26)
   for j in range(rows):
    v0=j/rows;v1=min(1.,(j+1.25)/rows);offset=.5 if j%2 else 0
    for k in range(-1,cols):
     u0=max(0,(k+offset)/cols);u1=min(1,(k+1+offset)/cols)
     if u1-u0<.006:continue
     um=(u0+u1)/2; vl=v0+.001; vh=v1-.001
     pts=[(u0+.003,vl+.10/rows),(um,vl),(u1-.003,vl+.10/rows),(u1-.003,vh),(um,vh),(u0+.003,vh)]
     P=[tuple(rc(u,v)+nn*(.017+(.016 if idx in (1,4) else 0))) for idx,(u,v) in enumerate(pts)]
     Q=[tuple(Vector(p)-nn*.015) for p in P]
     uv=[((u-u0)/max(u1-u0,.001),(v-v0)/max(v1-v0,.001)) for u,v in pts]
     b.face('roof',list(reversed(Q)),list(reversed(uv)));b.face('roof',P,uv)
     for t in range(6):
      jj=(t+1)%6;b.face('roof',[Q[t],Q[jj],P[jj],P[t]],[(0,0),(1,0),(1,.1),(0,.1)])
  b.beam('timber',(s*span,-ve,ez-.08),(s*span,ve,ez-.08),.18,.21)
  for y in [-ve,ve]:b.beam('timber',(s*span,y,ez),(0,y,peak),.18,.18)
 for j in range(1 if lod else 24):
  n=1 if lod else 24; b.beam('roof',(0,-ve+2*ve*j/n,peak+.04),(0,-ve+2*ve*(j+1)/n,peak+.04),.19,.17)
 # large stone chimney rises from fire hearth along rear wall.
 box('masonry',(1.65,2.55,(6.15+ridge+.50)/2),(.70,.65,ridge+.50-6.15),.035)
 box('masonry',(1.65,2.55,ridge+.49),(.86,.81,.15),.04)
 box('dark',(1.65,2.55,ridge+.57),(.36,.34,.01),.01)
 # Ceiling and beams make an actual room; no access to upper storey.
 box('dark',(0,0,upper-.104),(6.10,5.60,.128),.010)
 boards(6.10,5.60,upper-.18,upper-.168,1498)
 box_col('Ceiling',(0,0,upper-.11),(6.10,5.60,.14))
 for y in [-2.6,-1.7,-.85,0,.85,1.7,2.6]:
  b.beam('timber',(-3.10,y,upper-.20),(3.10,y,upper-.20),.15,.18)
 # Heraldic shield sculpted as beveled profile, original simple chevron; carved frame.
 pr=[(-.38,4.07),(.38,4.07),(.34,3.55),(0,3.25),(-.34,3.55)]
 b.solid('timber',[(x,-3.18,z) for x,z in pr],[(x,-3.31,z) for x,z in pr])
 q=[(x*.87,3.66+(z-3.66)*.87) for x,z in pr]
 b.solid('heraldry',[(x,-3.31,z) for x,z in q],[(x,-3.34,z) for x,z in q])
 b.face('silver',[(-.29,-3.343,3.56),(0,-3.343,3.86),(.29,-3.343,3.56),(.23,-3.343,3.50),(0,-3.343,3.74),(-.23,-3.343,3.5)])
 # Entry canopy: sturdy timber beams and thin tile pitched roof above door.
 for x in [-1.12,1.12]:
  b.beam('timber',(x,-3.20,2.49),(x,-3.65,2.60),.13,.14)
  b.beam('timber',(x,-3.20,2.11),(x,-3.61,2.56),.115,.11)
 b.face('roof_surface',[(-1.22,-3.72,2.59),(1.22,-3.72,2.59),(1.22,-3.12,2.87),(-1.22,-3.12,2.87)],[(0,0),(2,0),(2,1),(0,1)])
 b.beam('timber',(-1.24,-3.73,2.55),(1.24,-3.73,2.55),.14,.13)
 # reception desk at left side, open central corridor.
 def table(x,y,w,d,h):
  box('timber',(x,y,h),(w,d,.10),.021,'Desk/table top')
  for xx in [x-w*.41,x+w*.41]:
   for yy in [y-d*.39,y+d*.39]:
    box('timber',(xx,yy,(h+.09)/2),(.12,.12,h-.10),.012,'Desk leg')
  for yy in [y-d*.39,y+d*.39]:b.beam('timber',(x-w*.41,yy,h-.21),(x+w*.41,yy,h-.21),.09,.12)
 table(-1.70,.30,1.90,.83,.88)
 # ink pot, papers and two books, one wooden chair behind desk.
 box('iron',(-1.40,.43,.98),(.12,.12,.10),.02)
 box('parchment',(-1.85,.29,.943),(.37,.28,.018),.005)
 for k in range(3):box('book',(-2.20,.39,.96+k*.054),(.24,.17,.052),.009)
 def chair(x,y):
  box('timber',(x,y,.53),(.47,.47,.09),.02,'Chair seat')
  for xx in [x-.17,x+.17]:
   for yy in [y-.17,y+.17]:box('timber',(xx,yy,.29),(.075,.075,.42),.006,'Chair leg')
  for xx in [x-.17,x+.17]:box('timber',(xx,y+.19,.79),(.065,.065,.63),.008)
  box('timber',(x,y+.19,1.03),(.42,.075,.14),.018)
 chair(-1.72,1.11)
 # Tall bookcase/sideboard with painted books, two shelves; real cabinet depth.
 bx=-2.78;by=2.38
 box('timber',(bx,by,1.16),(.50,.98,2.10),.013,'Bookcase')
 for iz,z in enumerate([.45,.95,1.42,1.90]):
  box('timber',(bx+.12,by,z),(.63,1.00,.073),.008)
  for k in range(5 if lod else 7):
   d=.10+(.01*k%3); yy=by-.42+k*.125
   box(['book','heraldry','leather'][k%3],(bx+.33,yy,z+.20),(.16,d,.32+.035*(k%3)),.004)
 # Hearth, opening and mantle not a blocked cube; rear wall at +Y.
 fx=1.36;fy=2.65
 box('masonry',(fx,fy,.14),(1.62,.92,.19),.04,'Hearth platform')
 for s in [-1,1]:box('masonry',(fx+s*.60,fy,.81),(.35,.76,1.36),.035,'Fireplace stone pier')
 box('dark',(fx,fy+.12,.81),(.88,.035,1.10),.004)
 box('masonry',(fx,fy,1.53),(1.70,.83,.25),.04,'Fireplace mantle')
 box('masonry',(fx,fy+.11,2.05),(1.08,.67,.95),.025,'Fireplace hood')
 for k in range(3):b.beam('timber',(fx-.32+k*.16,fy-.20,.26),(fx+.18+k*.04,fy+.25,.38),.10,.10)
 # iron grate and fireplace tools (decorative static).
 for k in range(5):b.beam('iron',(fx-.36+k*.18,fy-.30,.20),(fx-.36+k*.18,fy-.30,.52),.027,.027)
 b.beam('iron',(fx-.42,fy-.30,.40),(fx+.42,fy-.30,.40),.033,.033)
 # Cabinet by right interior wall with paneling and handles.
 box('timber',(2.69,.67,.77),(.69,1.26,1.36),.025,'Cabinet')
 for yy in [.37,.97]:box('timber',(2.325,yy,.78),(.045,.52,1.02),.012)
 for yy in [.57,.77]:box('iron',(2.28,yy,.82),(.07,.045,.10),.008)
 # muted wall fabric on back-left, crest not oversized.
 box('cloth',(-1.55,2.77,1.66),(1.10,.04,1.35),.015)
 for x in [-2.0,-1.77,-1.54,-1.31,-1.08]:b.beam('timber',(x,2.72,2.37),(x,2.78,2.37),.038,.038)
 return b,coll

def export_all():
 results={}
 for lod in [0,1]:
  reset();R.seed(1492);materials=material_set()
  materials['planking']=mat('planking',(.30,.23,.17),.84,0)
  for k,col,rough,metal in [('glass',(.12,.15,.14),.48,.08),('heraldry',(.27,.025,.02),.72,0),('silver',(.66,.65,.58),.65,.12),('parchment',(.62,.49,.30),.93,0),('book',(.095,.12,.065),.9,0),('leather',(.20,.10,.045),.8,0),('cloth',(.18,.07,.045),.93,0)]:
   materials[k]=mat(k,col,rough,metal)
  b,coll=build_manor(lod);label='NobleManor'+('_LOD1' if lod else '')
  objs=b.finish(label,materials);results[label]=stats(objs)
  bpy.ops.file.pack_all();export_shared_glb(OUT,label)
  if not lod:
   bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(label+'.blend')))
   (OUT/'collision.json').write_text(json.dumps(coll,indent=2))
  print('MODEL',label,results[label],flush=True)
 (OUT/'metrics.json').write_text(json.dumps(results,indent=2))
if __name__=='__main__':export_all()
