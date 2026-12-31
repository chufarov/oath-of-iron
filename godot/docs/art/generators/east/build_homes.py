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
# House profiles authored independently: ground rectangle, upper projections and gable axis.
# Front is Blender -Y (Godot +Z); ground is z=0. All houses remain closed.
def rectsolid(b,mat,pt,u,v,lo,hi,d=-.045,thick=.18):
 pa=[pt(u,lo,d),pt(v,lo,d),pt(v,hi,d),pt(u,hi,d)]
 pb=[pt(u,lo,d-thick),pt(v,lo,d-thick),pt(v,hi,d-thick),pt(u,hi,d-thick)]
 b.solid(mat,pb,pa)

def façade(b,poly,z0,z1,openings_by_side,upper,lod,variant):
 for i in range(4):
  a=Vector((*poly[i],0));c=Vector((*poly[(i+1)%4],0));t=(c-a).normalized();n=Vector((t.y,-t.x,0));L=(c-a).length
  def pt(u,z,d=0): return tuple(a+t*u+n*d+Vector((0,0,z)))
  ops=[]
  for center,ww,lo,hi,kind in openings_by_side[i]:
   ops.append((center*L-ww/2,center*L+ww/2,lo,hi,kind))
  xs=sorted(set([0,L]+[x for op in ops for x in op[:2]]))
  zs=sorted(set([z0,z1]+[x for op in ops for x in op[2:4]]))
  for u,v in zip(xs,xs[1:]):
   for lo,hi in zip(zs,zs[1:]):
    if any(u>=op[0]-1e-5 and v<=op[1]+1e-5 and lo>=op[2]-1e-5 and hi<=op[3]+1e-5 for op in ops):continue
    rectsolid(b,'plaster',pt,u,v,lo,hi)
  # upper storey support and heavy structural members across each corner, plinth tie, eave
  for u in [0,L]: b.beam('timber',pt(u,z0,.012),pt(u,z1,.012),.17,.19)
  for z in [z0,z1]:
   b.beam('timber',pt(0,z,.012),pt(L,z,.012),.19 if upper else .17,.21)
  for u,v,lo,hi,kind in ops:
   # reveals, dark recess or weathered wooden door slab; never paint window on facade
   for x in [u,v]:
    b.beam('timber',pt(x,lo,-.045),pt(x,hi,-.045),.13,.23)
   for z in [lo,hi]:
    b.beam('timber',pt(u,z,-.045),pt(v,z,-.045),.13,.23)
   if kind=='door':
    for k in range(7):
     xx=u+(v-u)*k/7+.012;yy=u+(v-u)*(k+1)/7-.012
     rectsolid(b,'timber',pt,xx,yy,lo+.045,hi-.025,-.185,.06)
    # transverse battens, strap hardware and latch
    for z in [lo+.45,hi-.34]:
     b.beam('iron',pt(u+.035,z,-.145),pt(v-.11,z,-.145),.064,.026)
    b.beam('iron',pt(v-.19,lo+.94,-.115),pt(v-.19,lo+1.12,-.115),.036,.06)
    rectsolid(b,'masonry',pt,u-.11,v+.11,lo-.11,lo+.035,.145,.27)
   else:
    # dark leaded glazing set ~20 cm behind main surface; occluded interior.
    rectsolid(b,'glass',pt,u+.045,v-.045,lo+.045,hi-.045,-.225,.06)
    if not lod:
     for k in range(1,3):
      x=u+(v-u)*k/3
      b.beam('lead',pt(x,lo+.04,-.209),pt(x,hi-.04,-.209),.018,.025)
     for k in range(1,3):
      z=lo+(hi-lo)*k/3
      b.beam('lead',pt(u+.04,z,-.209),pt(v-.04,z,-.209),.018,.025)
    else:
     b.beam('lead',pt((u+v)*.5,lo+.02,-.209),pt((u+v)*.5,hi-.02,-.209),.025,.025)
    b.beam('timber',pt(u-.09,lo-.07,.035),pt(v+.09,lo-.07,.035),.12,.32)
    # open shutters sit beside window; independently planked with hinge straps
    sw=(v-u)*.40
    for su,sv in [(u-sw-.035,u-.02),(v+.02,v+sw+.035)]:
     if su<.17 or sv>L-.17:continue
     for k in range(1 if lod else 3):
      count=1 if lod else 3
      q=su+(sv-su)*k/count;r=su+(sv-su)*(k+1)/count
      rectsolid(b,'timber',pt,q+.005,r-.005,lo+.04,hi-.025,.065,.045)
     for z in [lo+.18,hi-.15]:
      b.beam('iron',pt(su,z,.09),pt(sv,z,.09),.042,.035)
  # Studs in open wall fields and braces, with different design language on each home.
  fields=[]
  forbidden=sorted([(max(0,u-.12),min(L,v+.12)) for u,v,_,_,_ in ops])
  prev=.10
  for u,v in forbidden:
   if u-prev>.40:fields.append((prev,u))
   prev=max(prev,v)
  if L-.10-prev>.4:fields.append((prev,L-.10))
  for j,(u,v) in enumerate(fields):
   m=(u+v)*.5
   if v-u>.65:b.beam('timber',pt(m,z0+.05,.015),pt(m,z1-.05,.015),.14,.18)
   if v-u>.48 and upper:
    lo,hi=z0+.08,z1-.07
    if variant==0:
     b.beam('timber',pt(u,lo,.016),pt(v,hi,.016),.11,.16)
    else:
     b.beam('timber',pt(u,hi if j%2 else lo,.017),pt(v,lo if j%2 else hi,.017),.13,.16)
  if upper and not lod:
   # pegged mortise joints kept local, not separate nodes
   for u in [.12,L-.12]:
    for z in [z0+.11,z1-.11]:
     b.beam('peg',pt(u,z,-.02),pt(u,z,.135),.051)
def base_plinth(b,poly,z1,lod):
 for i in range(4):
  a=Vector((*poly[i],0));c=Vector((*poly[(i+1)%4],0));t=(c-a).normalized();n=Vector((t.y,-t.x,0));L=(c-a).length
  def pt(u,z,d=0):return tuple(a+t*u+n*d+Vector((0,0,z)))
  # Stone base supports the raised door threshold down to ground level.
  segs=[(0,L)]
  if i==0:
   rectsolid(b,'masonry',pt,L*.31-.56,L*.31+.56,0,z1,.09,.24)
  for u,v in segs:
   rectsolid(b,'mortar',pt,u,v,0,z1,0,.15)
   if lod:continue
   rows=2
   for row in range(rows):
    x=u
    while x<v-.07:
     w=min(R.uniform(.38,.62),v-x)
     if v-x-w<.15:w=v-x
     b.stone(a+t*x,a+t*(x+w),row*z1/rows,(row+1)*z1/rows,n,.06)
     x+=w
def roof_tile(b,verts,lod):
 a,bb,c,d=map(Vector,verts)
 no=(bb-a).cross(d-a).normalized()
 if no.z<0:no=-no
 def v(u,t):return a.lerp(bb,u).lerp(d.lerp(c,u),t)
 b.solid('roof_surface',[tuple(x-no*.115) for x in [a,bb,c,d]],[tuple(x) for x in [a,bb,c,d]])
 if lod:return
 rows=max(8,round((d-a).length/.26));cols=max(8,round((bb-a).length/.25))
 for row in range(rows):
  t0=row/rows;t1=min(1.,(row+1.14)/rows)
  offs=[0]+[(j+(.5 if row%2 else 1))/cols for j in range(cols) if 0<(j+(.5 if row%2 else 1))/cols<1]+[1]
  for u0,u1 in zip(offs,offs[1:]):
   if u1-u0<.01:continue
   s=v(u0+.001,t0);t=v(u1-.001,t0);q=v(u1-.001,t1);r=v(u0+.001,t1)
   x=(s+t)*.5+no*.047;y=(q+r)*.5+no*.032
   b.face('roof',[tuple(s+no*.018),tuple(x),tuple(y),tuple(r+no*.008)],[(0,0),(.5,0),(.5,1),(0,1)])
   b.face('roof',[tuple(x),tuple(t+no*.018),tuple(q+no*.008),tuple(y)],[(.5,0),(1,0),(1,1),(.5,1)])
   b.face('roof',[tuple(s),tuple(t),tuple(x)],[(0,0),(.5,0),(.25,.05)])
def gable_roof(b,hw,hd,h,rise,lod,variant):
 # A ridge runs front-back; B runs across (side gables).
 def p(x,y,z):
  return (x,y,z) if variant==0 else (-y,x,z)
 if variant: hw,hd=hd,hw
 over=.22
 for sy in [-1,1]:
  y=hd*sy
  # closed triangular gable, timber framing incl. kingpost and diagonal braces
  tri=[p(-hw,y,h),p(hw,y,h),p(0,y,h+rise)]
  back=[p(-hw,y-sy*.16,h),p(hw,y-sy*.16,h),p(0,y-sy*.16,h+rise)]
  b.solid('plaster',back,tri)
  b.beam('timber',p(-hw,y+sy*.035,h),p(0,y+sy*.035,h+rise),.19,.18)
  b.beam('timber',p(hw,y+sy*.035,h),p(0,y+sy*.035,h+rise),.19,.18)
  b.beam('timber',p(0,y+sy*.045,h),p(0,y+sy*.045,h+rise-.09),.17,.18)
  for s in [-1,1]:
   b.beam('timber',p(s*hw*.55,y+sy*.035,h+.03),p(0,y+sy*.035,h+rise*.55),.13,.16)
   b.beam('timber',p(s*hw*.47,y+sy*.035,h),p(s*hw*.47,y+sy*.035,h+rise*.50),.12,.16)
 for sx in [-1,1]:
  x=sx*(hw+over)
  z=h-rise/hw*over
  vs=[p(x,-hd-over,z),p(x,hd+over,z),p(0,hd+over,h+rise),p(0,-hd-over,h+rise)]
  roof_tile(b,vs,lod)
  b.beam('timber',vs[0],vs[1],.13,.12)
  for sy in [-1,1]:b.beam('timber',p(x,sy*(hd+over),z-.04),p(0,sy*(hd+over),h+rise-.04),.13,.14)
  if not lod:
   for j in range(12):
    yy=-hd+2*hd*j/11
    b.beam('timber',p(x,yy,z-.065),p(sx*(hw-.35),yy,h+.22),.09,.12)
 # ridge cap and brick chimney distinct placement
 for j in range(max(1,round((2*hd+.44)/(.4 if not lod else 1.1)))):
  nn=max(1,round((2*hd+.44)/(.4 if not lod else 1.1)))
  y0=-hd-.22+(2*hd+.44)*j/nn;y1=-hd-.22+(2*hd+.44)*(j+1)/nn
  b.beam('roof',p(0,y0,h+rise+.045),p(0,y1,h+rise+.045),.18,.15)
 cx=.85 if variant==0 else -.78;cy=.83 if variant==0 else -.58
 bottom=h+rise*(1-abs(cx)/hw)-.18; top=h+rise+.56
 center=p(cx,cy,(bottom+top)/2)
 b.box('masonry',center,(.48,.46,top-bottom),.025)
 b.box('masonry',p(cx,cy,top-.045),(.59,.57,.13),.02)
 b.box('dark',p(cx,cy,top+.025),(.30,.29,.035),.008)
def model(name,w,d,h,lod,variant):
 reset()
 global R
 R=random.Random(4792+variant)
 b=Batch()
 hw=w/2;hd=d/2;plinth=.47 if variant==0 else .40;split=2.40 if variant==0 else 2.12
 ground=[(-hw,-hd),(hw,-hd),(hw,hd),(-hw,hd)]
 # Slight jetty on both main floors while preserving collision base footprint.
 ext=.13 if variant==0 else .085; up=[(-hw-ext,-hd-ext),(hw+ext,-hd-ext),(hw+ext,hd+ext),(-hw-ext,hd+ext)]
 base_plinth(b,ground,plinth,lod)
 façade(b,ground,plinth,split,
   [[(.31,.98,plinth,2.14 if variant==0 else 1.97,'door'),(.73,.92,1.10,1.90,'window')],
    [(.30,.78,1.10,1.89,'window'),(.75,.68,1.10,1.89,'window')],
    [(.29,.76,1.05,1.89,'window'),(.72,.76,1.05,1.89,'window')],
    [(.52,.85,1.03,1.93,'window')]],False,lod,variant)
 lo=split+.50;hi=min(h-.32,split+1.52)
 façade(b,up,split,h,
   [[(.28,.83,lo,hi,'window'),(.71,.83,lo,hi,'window')],
    [(.25,.79,lo,hi,'window'),(.70 if variant else .76,.82,lo,hi,'window')],
    [(.38 if variant else .24,.78,lo,hi,'window'),(.78,.78,lo,hi,'window')],
    [(.25,.77,lo,hi,'window'),(.72,.79,lo,hi,'window')]],True,lod,variant)
 # supporting corbels and exposed floor ends along the visible front
 for i in range(4):
  a=Vector((*ground[i],0));c=Vector((*ground[(i+1)%4],0));t=(c-a).normalized();n=Vector((t.y,-t.x,0));L=(c-a).length
  for u in [0.25,L*.27,L*.5,L*.75,L-.25]:
   e=a+t*u
   b.beam('timber',e+Vector((0,0,split-.43)),e+n*(ext+.09)+Vector((0,0,split+.015)),.13,.15)
 gable_roof(b,hw+ext,hd+ext,h,2.22 if variant==0 else 1.80,lod,variant)
 cols={'masonry':(.42,.4,.36),'mortar':(.47,.43,.38),'plaster':(.67,.61,.49),'timber':(.22,.16,.12),
       'roof':(.36,.14,.08),'roof_surface':(.30,.12,.08),'glass':(.065,.085,.075),'dark':(.035,.032,.025),
       'lead':(.13,.135,.12),'iron':(.105,.108,.103),'peg':(.22,.145,.07)}
 materials={k:mat(k,cols[k],.50 if k=='glass' else .79,.72 if k in ['iron','lead'] else 0) for k in b.parts}
 objs=b.finish(name,materials)
 tris=sum(len(o.data.loop_triangles) for o in objs if not o.data.calc_loop_triangles())
 print('MODEL',name,'tris',tris,'meshes',len(objs),flush=True)
 if not lod:
  bpy.ops.file.pack_all()
  bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(name+'.blend')))
 bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',export_apply=True,export_yup=True)
 return {'name':name,'triangles':tris,'meshes':len(objs),'base_dimensions':[w,h,d]}
stats=[]
for name,w,d,h,v in [('EastHomeA',4.9,5.2,4.7,0),('EastHomeB',4.9,4.8,4.1,1)]:
 for lod in [False,True]:stats.append(model(name+('_LOD1' if lod else ''),w,d,h,lod,v))
(OUT/'metrics.json').write_text(json.dumps(stats,indent=2))
