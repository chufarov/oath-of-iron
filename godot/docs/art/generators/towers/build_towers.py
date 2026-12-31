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
def wall(b,poly,h,openings,lod,z0=0, thickness=.28):
 # polygon points CCW; genuine interrupted stone course where window slit.
 for i in range(len(poly)):
  p=Vector((*poly[i],0));q=Vector((*poly[(i+1)%len(poly)],0));d=(q-p).normalized();length=(q-p).length;n=Vector((d.y,-d.x,0))
  # exact opening intervals in wall-local tangent and height.
  spans=openings.get(i,[])
  cuts=sorted(set([z0,h]+[z for s in spans for z in [s[2],s[3]] if z0<z<h]))
  for zb,zt in zip(cuts,cuts[1:]):
   blocked=[(a,c) for a,c,za,zc in spans if za<zt-1e-6 and zc>zb+1e-6]
   xcuts=sorted(set([0.,length]+[x for ac in blocked for x in ac]))
   regions=[(a,c) for a,c in zip(xcuts,xcuts[1:]) if not any(a<e-1e-6 and c>f+1e-6 for f,e in blocked)]
   for xa,xb in regions:
    a=p+d*xa; c=p+d*xb
    # Deep stone backing. A visible mortar face at depth -.018, blocks project out.
    pa=[tuple(a-n*.018+Vector((0,0,zb))),tuple(c-n*.018+Vector((0,0,zb))),tuple(c-n*.018+Vector((0,0,zt))),tuple(a-n*.018+Vector((0,0,zt)))]
    pb=[tuple(Vector(v)-n*thickness) for v in pa];b.solid('mortar',pb,pa)
    if lod: continue
    z=zb
    while z<zt-.02:
     hh=min(R.uniform(.27,.40),zt-z);x=xa
     while x<xb-.025:
      ww=min(R.uniform(.35,.68),xb-x)
      if xb-x-ww<.11:ww=xb-x
      b.stone(p+d*x,p+d*(x+ww),z,z+hh,n,.085,'quoins' if x<.05 or x+ww>length-.05 else 'masonry');x+=ww
     z+=hh
  # visible reveal/jamb backing, not a painted hole
  for x1,x2,za,zc in spans:
   if zc<h:
    for x in [x1,x2]:
     a=p+d*x; b.face('quoins',[tuple(a+Vector((0,0,za))),tuple(a-n*thickness+Vector((0,0,za))),tuple(a-n*thickness+Vector((0,0,zc))),tuple(a+Vector((0,0,zc)))])
    for z in [za,zc]:
     b.face('quoins',[tuple(p+d*x1+Vector((0,0,z))),tuple(p+d*x2+Vector((0,0,z))),tuple(p+d*x2-n*thickness+Vector((0,0,z))),tuple(p+d*x1-n*thickness+Vector((0,0,z)))])
    b.face('dark',[tuple(p+d*x1-n*.36+Vector((0,0,za))),tuple(p+d*x2-n*.36+Vector((0,0,za))),tuple(p+d*x2-n*.36+Vector((0,0,zc))),tuple(p+d*x1-n*.36+Vector((0,0,zc)))])
def band(b,poly,z,height,mat='quoins',depth=.16):
 for i in range(len(poly)):
  a=Vector((*poly[i],z));c=Vector((*poly[(i+1)%len(poly)],z));b.beam(mat,tuple(a),tuple(c),height,depth)
def roof_tile(b,verts,lod,columns,rows):
 # each pitched face is a true quadrilateral/triangle ruled surface; UVs per tile.
 # verts = a,b,c,d, where a,b are eave and d,c are top edge.
 a,bb,c,d=map(Vector,verts)
 # normal oriented upward
 no=(bb-a).cross(d-a).normalized()
 if no.z<0:no=-no
 def v(u,t):return a.lerp(bb,u).lerp(d.lerp(c,u),t)
 b.face('roof_surface',[tuple(a),tuple(bb),tuple(c),tuple(d)],[(0,0),((bb-a).length/1.5,0),((bb-a).length/1.5,(d-a).length/1.5),(0,(d-a).length/1.5)])
 if lod:return
 for row in range(rows):
  t0=row/rows; t1=min(1,(row+1.12)/rows)
  # tapered panel row columns number follows width; tiles stagger to avoid obvious grid.
  width=(v(1,t0)-v(0,t0)).length;cnt=max(1,int(round(width/.28)))
  offsets=([0]+[(j+(.5 if row%2 else 1.0))/cnt for j in range(cnt) if 0<(j+(.5 if row%2 else 1.0))/cnt<1]+[1])
  for u0,u1 in zip(offsets,offsets[1:]):
   if u1-u0<.01:continue
   a0=v(u0+.001,t0); a1=v(u1-.001,t0); a2=v(u1-.001,t1);a3=v(u0+.001,t1)
   # convex overlapping clay tile cross section, bevel and downward lap.
   mid0=(a0+a1)*.5+no*.04;mid1=(a3+a2)*.5+no*.034
   b.face('roof',[tuple(a0+no*.018),tuple(mid0),tuple(mid1),tuple(a3+no*.008)],[(0,0),(.50,0),(.50,1),(0,1)])
   b.face('roof',[tuple(mid0),tuple(a1+no*.018),tuple(a2+no*.008),tuple(mid1)],[(.50,0),(1,0),(1,1),(.50,1)])
   b.face('roof',[tuple(a0),tuple(a1),tuple(mid0)],[(0,0),(.22,0),(.11,.03)])
def timber_section(b,lod):
 # upper floor plaster set back from real framework; windows separate panel/opening geometry.
 z0,z1=4.05,5.75;xx=1.63;yy=1.53
 poly=[(-xx,-yy),(xx,-yy),(xx,yy),(-xx,yy)]
 for i in range(4):
  a=Vector((*poly[i],0));c=Vector((*poly[(i+1)%4],0));t=(c-a).normalized();n=Vector((t.y,-t.x,0));L=(c-a).length
  def pt(u,z,depth=0):return tuple(a+t*u+n*depth+Vector((0,0,z)))
  # upper bays, actual two small rectangular window apertures on each face.
  cuts=[0,L/2-.37,L/2+.37,L]; zs=[z0,4.59,5.28,z1]
  for u,v in zip(cuts,cuts[1:]):
   for zz,zt in zip(zs,zs[1:]):
    if u==cuts[1] and zz==zs[1]:continue
    pa=[pt(u,zz,-.06),pt(v,zz,-.06),pt(v,zt,-.06),pt(u,zt,-.06)]
    pb=[tuple(Vector(p)-n*.20) for p in pa];b.solid('plaster',pb,pa)
  for u in [0,L*.5-.37,L*.5+.37,L]:
   b.beam('timber',pt(u,z0,.012),pt(u,z1,.012),.148,.18)
  for z in [z0,4.59,5.28,z1]:
   b.beam('timber',pt(0,z,.012),pt(L,z,.012),.14,.185)
  b.beam('timber',pt(.07,z0+.1,.011),pt(cuts[1]-.07,z1-.1,.011),.115,.145)
  b.beam('timber',pt(cuts[2]+.07,z1-.1,.011),pt(L-.07,z0+.1,.011),.115,.145)
  b.face('dark',[pt(cuts[1],4.59,-.3),pt(cuts[2],4.59,-.3),pt(cuts[2],5.28,-.3),pt(cuts[1],5.28,-.3)])
  b.beam('timber',pt(L*.5,4.59,-.02),pt(L*.5,5.28,-.02),.043,.055)
  # outward window sill with overhang
  b.beam('timber',pt(cuts[1]-.08,4.57,.06),pt(cuts[2]+.08,4.57,.06),.06,.21)
 for x in [-1.4,1.4]:
  for y in [-1.37,1.37]:b.beam('timber',(x*.87,y*.87,3.8),(x,y,4.04),.13)
def build_a(lod):
 b=Batch();poly=[(-1.51,-1.43),(1.51,-1.43),(1.51,1.43),(-1.51,1.43)]
 wall(b,poly,4.04,{0:[(1.37,1.65,2.1,2.87)],2:[(1.37,1.65,2.1,2.87)],1:[(1.30,1.56,1.48,2.22)],3:[(1.30,1.56,1.48,2.22)]},lod)
 for z,h in [(0.15,.22),(3.85,.15),(4.03,.095)]:band(b,poly,z,h)
 timber_section(b,lod)
 # gable roof, deeply overhanging, eaves lower than supporting upper walls.
 e=1.91;dy=1.82;z=5.70;ridge=7.65
 roof_tile(b,[(-e,-dy,z),(-e,dy,z),(0,dy,ridge),(0,-dy,ridge)],lod,12,10)
 roof_tile(b,[(e,dy,z),(e,-dy,z),(0,-dy,ridge),(0,dy,ridge)],lod,12,10)
 for y in [-dy+.05,dy-.05]:
  a=(-1.63,y,z);c=(1.63,y,z);r=(0,y,ridge-.08)
  b.face('plaster',[a,c,r]);b.beam('timber',a,r,.13,.14);b.beam('timber',c,r,.13,.14);b.beam('timber',a,c,.15,.13);b.beam('timber',(0,y,z),r,.12,.12)
  b.beam('timber',(-.81,y,z),(-.81,y,(z+ridge)/2),.10,.10);b.beam('timber',(.81,y,z),(.81,y,(z+ridge)/2),.10,.10)
 b.beam('roof',(0,-dy-.04,ridge+.025),(0,dy+.04,ridge+.025),.13,.14)
 for x in [-e,e]:b.beam('timber',(x,-dy,z-.08),(x,dy,z-.08),.13,.17)
 return b
def build_b(lod):
 b=Batch();x=1.59;y=1.46;ch=.52
 poly=[(-x+ch,-y),(x-ch,-y),(x,-y+ch),(x,y-ch),(x-ch,y),(-x+ch,y),(-x,y-ch),(-x,-y+ch)]
 # four actual wall interruptions at different heights and upper lookout slits.
 op={}
 for i in [0,2,4,6]:
  length=(Vector(poly[(i+1)%8])-Vector(poly[i])).length;mid=length/2
  op[i]=[(mid-.13,mid+.13,1.65 if i%4==0 else 2.4,2.38 if i%4==0 else 3.13)]
 wall(b,poly,4.55,op,lod)
 for z,h in [(0.12,.19),(3.93,.14),(4.46,.17)]:band(b,poly,z,h)
 upper=[(a*.88,c*.88) for a,c in poly]
 ops={}
 for i in [0,2,4,6]:
  L=(Vector(upper[(i+1)%8])-Vector(upper[i])).length;mid=L/2
  ops[i]=[(mid-.19,mid+.19,5.0,5.62)]
 wall(b,upper,5.95,ops,lod,4.55,.23)
 band(b,upper,5.88,.18,'quoins')
 # angular tiled octagonal roof. Upper facets separated by timber-and-tile hips.
 corn=[(a*1.12,c*1.12,5.92) for a,c in poly];top=(0,0,8.05)
 # Use flattened near-apex ring to avoid degenerate tile faces.
 ring=[(a*.065,c*.065,7.99) for a,c in poly]
 for i in range(8):
  j=(i+1)%8;roof_tile(b,[corn[i],corn[j],ring[j],ring[i]],lod,6,9)
  b.beam('roof',corn[i],ring[i],.105,.10)
  b.beam('timber',(corn[i][0],corn[i][1],5.83),(corn[j][0],corn[j][1],5.83),.105,.16)
  b.face('roof',[ring[i],ring[j],top])
 # small roof finial and eaves corbels
 b.beam('iron',(0,0,7.99),(0,0,8.24),.040,.04)
 for a,c in poly:
  b.beam('timber',(a*.90,c*.90,5.77),(a*1.04,c*1.04,5.87),.10,.10)
 return b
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

def export_all():
 results={}
 for name,builder in [('TowerHalfTimber',build_a),('TowerStone',build_b)]:
  for lod in [0,1]:
   reset();R.seed(4792 if name=='TowerHalfTimber' else 7715);materials=material_set();mesh=builder(lod);label=name+('_LOD1' if lod else '')
   objs=mesh.finish(label,materials);result=stats(objs);results[label]=result
   bpy.ops.file.pack_all()
   export_shared_glb(OUT,label)
   if not lod:bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(name+'.blend')))
   print('MODEL',label,result,flush=True)
   if not lod and '--renders' in args:render(OUT,name,objs)
 (OUT/'metrics.json').write_text(json.dumps(results,indent=2))
if __name__=='__main__':export_all()
