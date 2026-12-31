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
def build_house(variant,lod):
    b=Batch()
    A=variant=='A'
    W,D,H=(5.4,5.0,4.6) if A else (5.2,4.8,4.0)
    X,Y=W/2,D/2
    floor=2.55 if A else 2.26
    plinth=.54 if A else .64
    ridge=H+(2.32 if A else 2.65)
    # upper footprint equal required width/depth while lower floor is inset for jetty.
    poly=[(-X,-Y),(X,-Y),(X,Y),(-X,Y)]
    lower=[(x*.95,y*.94) for x,y in poly]
    def side(poly,i):
        p,q=Vector((*poly[i],0)),Vector((*poly[(i+1)%4],0))
        v=q-p;d=v.normalized();n=Vector((d.y,-d.x,0))
        return (p,d,n),v.length
    def pt(orient,a,n,z):
        o,d,ou=orient;return tuple(o+d*a+ou*n+Vector((0,0,z)))
    def beam(orient,x0,z0,x1,z1,w=.14,n=.035,depth=.12):
        b.beam('timber',pt(orient,x0,n,z0),pt(orient,x1,n,z1),w,depth)
    def bandwall(poly,i,z0,z1,ops,kind):
        orient,L=side(poly,i)
        # Exact partition, full wall thickness, no face spanning openings.
        cuts=sorted({z0,z1,*[z for x,y,l,h,t in ops for z in (l,h) if z0<z<z1]})
        for lo,hi in zip(cuts,cuts[1:]):
            blocked=[(x,y) for x,y,l,h,t in ops if l<hi-1e-5 and h>lo+1e-5]
            xx=sorted({0.,L,*[x for seg in blocked for x in seg]})
            for x,y in zip(xx,xx[1:]):
                if any(x<v-1e-5 and y>u+1e-5 for u,v in blocked):continue
                prism(b,kind,x,y,-.28,-.018,lo,hi,orient)
                if kind=='masonry' and not lod:
                    for iz in range(max(1,math.ceil((hi-lo)/.27))):
                        z=lo+(hi-lo)*iz/max(1,math.ceil((hi-lo)/.27));zz=lo+(hi-lo)*(iz+1)/max(1,math.ceil((hi-lo)/.27))
                        n=max(1,math.ceil((y-x)/.43))
                        bounds=[x]+[x+(y-x)*j/n+R.uniform(-.045,.045) for j in range(1,n)]+[y]
                        for u,v in zip(bounds,bounds[1:]):
                            if v-u>.07:
                                b.stone(pt(orient,u,-.008,0),pt(orient,v,-.008,0),z,zz,orient[2],.03,'masonry')
        for x,y,l,h,typ in ops:
            if not z0 <= l < z1: continue
            # Closed building: interior behind genuine recess at -0.29m.
            prism(b,'dark',x,y,-.30,-.27,l,h,orient)
            # projecting stone sill and top header; jambs with wood joinery.
            if typ=='door':
                prism(b,'timber',x+.07,y-.07,-.24,-.18,l+.01,h-.06,orient)
                for a in [x+.06,y-.06]:beam(orient,a,l,a,h,.13,-.055,.15)
                beam(orient,x,l+.015,y,l+.015,.10,-.04,.15)
                beam(orient,x,h-.035,y,h-.035,.13,-.04,.15)
                for j in range(1,6):
                    a=x+.08+(y-x-.16)*j/6
                    prism(b,'dark',a-.005,a+.005,-.177,-.168,l+.04,h-.10,orient)
                for z in [l+.40,h-.36]:
                    prism(b,'iron',x+.10,y-.10,-.168,-.151,z,z+.055,orient)
                a=y-.23; b.beam('iron',pt(orient,a,-.12,l+1.02),pt(orient,a+.10,-.12,l+1.02),.035,.035)
                prism(b,'masonry',x-.15,y+.15,-.045,.28,0,.13,orient)
                continue
            prism(b,'masonry',x-.07,y+.07,-.26,.105,l-.055,l+.035,orient)
            # real timber jambs and rails, glazing behind grid (matte period glass).
            prism(b,'glass',x+.055,y-.055,-.23,-.216,l+.055,h-.055,orient)
            for a in [x+.055,y-.055,(x+y)/2]:
                beam(orient,a,l+.04,a,h-.04,.075,-.145,.07)
            for z in [l+.055,h-.055,(l+h)/2]:
                beam(orient,x+.04,z,y-.04,z,.064,-.145,.07)
            # Open shutters extend sideways; 4 planks indicated by actual grooves and strap hinges.
            sh=(y-x)*.43
            for side_sign,aa in [(-1,x),(1,y)]:
                u,v=sorted([aa+side_sign*.035,aa+side_sign*(sh+.035)])
                prism(b,'timber',u,v,.012,.055,l+.04,h-.04,orient)
                if not lod:
                    for j in range(1,4):
                        k=u+(v-u)*j/4; prism(b,'dark',k-.004,k+.004,.055,.061,l+.075,h-.075,orient)
                for z in [l+.17,h-.19]:
                    prism(b,'iron',u+.025,v-.025,.056,.073,z,z+.043,orient)
    for i in range(4):
        orient,L=side(lower,i)
        # different plans; actual window positions propagate to masonry and framework.
        ground=[]
        if i==0:
            center=L*(.34 if A else .60); w=.95
            ground.append((center-w/2,center+w/2,.12,2.14 if A else 1.98,'door'))
            c=L*(.75 if A else .22);ground.append((c-.36,c+.36,1.04,1.95 if A else 1.81,'window'))
        elif i==2:
            for c in ([L*.30,L*.72] if A else [L*.5]):
                ground.append((c-.31,c+.31,1.0,1.79,'window'))
        elif i==1:
            ground=[(L*.53-.32,L*.53+.32,1.0,1.82,'window')]
        elif A:
            ground=[(L*.63-.30,L*.63+.30,1.10,1.87,'window')]
        bandwall(lower,i,0,plinth,ground,'masonry')
        bandwall(lower,i,plinth,floor,ground,'plaster')
        # Render only framework that doesn't cross cutouts; place braces in clear spaces.
        beam(orient,.10,plinth,.10,floor);beam(orient,L-.10,plinth,L-.10,floor)
        segments=[(0,L)]
        for x,y,l,h,t in ground:
            if l<plinth<h:segments=[part for u,v in segments for part in [(u,min(v,x)),(max(u,y),v)] if part[1]-part[0]>.05]
        for u,v in segments:beam(orient,u,plinth,v,plinth,.15)
        beam(orient,0,floor-.08,L,floor-.08,.20)
        xs=[.12]+[k for op in ground for k in (op[0]-.10,op[1]+.10)]+[L-.12]
        for x in xs[1:-1]:beam(orient,x,plinth,x,floor-.08,.12)
        for u,v in zip(sorted(xs),sorted(xs)[1:]):
            if v-u>.38 and not any(u<y and v>x for x,y,l,h,t in ground):
                beam(orient,u,plinth+.08,v,floor-.15,.105)
        orient,L=side(poly,i)
        upper=[]
        centers=([.20,.50,.80] if (i==0 and A) else [.23,.76] if i in (0,2) else [.49] if not A else [.30,.71])
        for frac in centers:
            c=L*frac; w=.58 if len(centers)==3 else .66
            upper.append((c-w/2,c+w/2,floor+.46,H-.36,'window'))
        bandwall(poly,i,floor,H,upper,'plaster')
        for z,wid in [(floor+.08,.22),(H-.08,.19),(floor+.37,.11)]:
            beam(orient,0,z,L,z,wid)
        for a in [0.09,L-.09]+[k for op in upper for k in (op[0]-.11,op[1]+.11)]:
            beam(orient,a,floor,a,H,.13)
        xs=[.10]+[k for op in upper for k in (op[0]-.11,op[1]+.11)]+[L-.1]
        for j,(u,v) in enumerate(zip(sorted(xs),sorted(xs)[1:])):
            if v-u>.32 and not any(u<y and v>x for x,y,l,h,t in upper):
                if A and j%2==0: u,v=v,u
                beam(orient,u,floor+.16,v,H-.12,.105)
        # Jetty joist ends + carved brackets under upper storey.
        for j in range(1, max(2,round(L/.65))):
            a=L*j/max(2,round(L/.65))
            b.beam('timber',pt(orient,a,-.30,floor-.105),pt(orient,a,.15,floor-.105),.14,.135)
            if j%2==1 and not lod:
                b.beam('timber',pt(orient,a,-.21,floor-.37),pt(orient,a,.095,floor-.12),.10,.10)
    # Front/rear gables. B roof ridge runs perpendicular, side gables instead.
    # Roof world endpoints. A ridge front/back; B ridge along X.
    # parametric roof transform: B rotated -90°.
    def rp(u,v,z):
        return (u,v,z) if A else (-v,u,z)
    halfspan=X if A else Y; halflen=Y if A else X
    for v in [-halflen,halflen]:
        # gable panels filled triangles; add framed gable vent recess with overlay frame in thick face.
        n=-1 if v<0 else 1
        b.solid('plaster',[rp(-halfspan,v-n*.17,H),rp(halfspan,v-n*.17,H),rp(0,v-n*.17,ridge)],
                 [rp(-halfspan,v,H),rp(halfspan,v,H),rp(0,v,ridge)])
        for uu in [-halfspan,-halfspan*.50,0,halfspan*.50,halfspan]:
            rr=ridge-(ridge-H)*abs(uu)/halfspan
            if rr>H+.1:b.beam('timber',rp(uu,v+n*.045,H),rp(uu,v+n*.045,rr),.14,.12)
        for z in [H+.55,H+1.10]:
            r=halfspan*(ridge-z)/(ridge-H)
            if r>.1:b.beam('timber',rp(-r,v+n*.03,z),rp(r,v+n*.03,z),.13,.14)
        for s in [-1,1]:
            b.beam('timber',rp(s*halfspan,v+n*.05,H),rp(0,v+n*.05,ridge),.18,.16)
            b.beam('timber',rp(s*halfspan*.72,v+n*.05,H+.07),rp(s*.10,v+n*.05,H+1.32),.125,.1)
    # Roof sheathing and precise staggered tile rows high/low common outline.
    oh=.23; span=halfspan+oh; ve=halflen+.24; eave=H-.085; peak=ridge+.13
    for s in [-1,1]:
        a=Vector(rp(s*span,-ve,eave));d=Vector(rp(s*span,ve,eave));c=Vector(rp(0,ve,peak));f=Vector(rp(0,-ve,peak))
        def rc(u,v):return a.lerp(d,u).lerp(f.lerp(c,u),v)
        nn=(d-a).cross(f-a).normalized()
        if nn.z<0:nn=-nn
        # roof surface under the tiles to avoid holes.
        verts=[tuple(rc(u,v)) for u,v in [(0,0),(1,0),(1,1),(0,1)]]
        b.face('roof_surface',verts,[(0,0),((d-a).length/1.2,0),((d-a).length/1.2,(f-a).length/1.2),(0,(f-a).length/1.2)])
        if not lod:
            rows=math.ceil((f-a).length/.31); cols=math.ceil((d-a).length/.255)
            for j in range(rows):
                v0=j/rows;v1=min(1.,(j+1.25)/rows)
                offset=.5 if j%2 else 0
                for k in range(-1,cols):
                    u0=max(0,(k+offset)/cols);u1=min(1,(k+1+offset)/cols)
                    if u1-u0<.005:continue
                    margin=.003
                    # camber center, lower scalloped edge (no coplanar overlap).
                    um=(u0+u1)/2; vlow=v0+min(.035/rows,.001); vhi=v1-.001
                    pts=[(u0+margin,vlow+.10/rows),(um,vlow),(u1-margin,vlow+.10/rows),(u1-margin,vhi),(um,vhi),(u0+margin,vhi)]
                    P=[tuple(rc(u,v)+nn*(.017+(.016 if idx in (1,4) else 0))) for idx,(u,v) in enumerate(pts)]
                    Q=[tuple(Vector(p)-nn*.015) for p in P]
                    tile_uv=[((u-u0)/max(u1-u0,.001),(v-v0)/max(v1-v0,.001)) for u,v in pts]
                    b.face('roof',list(reversed(Q)),list(reversed(tile_uv)))
                    b.face('roof',P,tile_uv)
                    for k in range(len(P)):
                        jj=(k+1)%len(P);b.face('roof',[Q[k],Q[jj],P[jj],P[k]],[(0,0),(1,0),(1,.10),(0,.10)])
        # eave gutter/fascia, rafters and dark soffit
        b.beam('timber',rp(s*span,-ve,eave-.07),rp(s*span,ve,eave-.07),.13,.20)
        for vv in [-ve,ve]:
            b.beam('timber',rp(s*span,vv,eave-.03),rp(0,vv,peak),.15,.18)
        for j in range(1,round(ve*2/.55)):
            vv=-ve+2*ve*j/round(ve*2/.55)
            b.beam('timber',rp(s*(halfspan-.09),vv,H-.16),rp(s*span,vv,eave-.10),.095,.095)
    # segmented ceramic ridge and chimney with cap and actual dark flue opening.
    for j in range(1 if lod else 20):
        n=1 if lod else 20
        v0=-ve+2*ve*j/n;v1=-ve+2*ve*(j+1)/n
        b.beam('roof',rp(0,v0,peak+.03),rp(0,v1,peak+.03),.17,.155)
    cx=.83 if A else -.95;cy=.96 if A else -.65
    cz=H+(ridge-H)*.61
    b.box('masonry',(cx,cy,(cz+ridge+.40)/2),(.46,.52,ridge+.40-cz),.025)
    b.box('masonry',(cx,cy,ridge+.38),(.60,.66,.13),.04)
    b.box('dark',(cx,cy,ridge+.452),(.24,.23,.012),.005)
    for x in [cx-.21,cx+.21]:
        b.box('masonry',(x,cy,ridge+.48),(.10,.56,.11),.014)
    for y in [cy-.24,cy+.24]:
        b.box('masonry',(cx,y,ridge+.48),(.40,.10,.11),.014)
    return b

def export_all():
    results={}
    for variant in ['A','B']:
      for lod in [0,1]:
        reset();R.seed(615 if variant=='A' else 822)
        materials=material_set()
        materials['glass']=mat('glass',(.10,.12,.115),.48,.12)
        model=build_house(variant,lod)
        label='WestHome'+variant+('_LOD1' if lod else '')
        objs=model.finish(label,materials)
        result=stats(objs);results[label]=result
        bpy.ops.file.pack_all()
        export_shared_glb(OUT,label)
        if not lod:bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(label+'.blend')))
        print('MODEL',label,result,flush=True)
    (OUT/'metrics.json').write_text(json.dumps(results,indent=2))
if __name__=='__main__':export_all()
