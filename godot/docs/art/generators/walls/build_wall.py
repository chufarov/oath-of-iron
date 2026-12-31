import bpy, math, random, json, os, sys
from pathlib import Path
from mathutils import Vector
from math import sin,cos,pi

ROOT=Path(__file__).resolve().parent
BASE=ROOT.parent/'base'
ARGS=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
if ARGS: BASE=Path(ARGS[0]).resolve()
ROOT.mkdir(exist_ok=True,parents=True)
rng=random.Random(1487)
bpy.ops.object.select_all(action='SELECT');bpy.ops.object.delete(use_global=False)
for mat in list(bpy.data.materials): bpy.data.materials.remove(mat)

def find_tex(name):
    for p in (BASE/'assets').rglob(name):
        if p.is_file():return p
    raise FileNotFoundError(name)

def mat_pbr(name, paths, color=(.5,.5,.5,1), rough=.92, metallic=0, normalstrength=1.0):
    m=bpy.data.materials.new(name);m.use_nodes=True;m.diffuse_color=color
    t=m.node_tree;t.nodes.clear()
    out=t.nodes.new('ShaderNodeOutputMaterial');out.location=(550,100)
    bs=t.nodes.new('ShaderNodeBsdfPrincipled');bs.location=(240,100)
    bs.inputs['Base Color'].default_value=color;bs.inputs['Roughness'].default_value=rough;bs.inputs['Metallic'].default_value=metallic
    t.links.new(bs.outputs['BSDF'],out.inputs['Surface'])
    for k,path in paths.items():
        n=t.nodes.new('ShaderNodeTexImage');n.image=bpy.data.images.load(str(path),check_existing=True);n.interpolation='Linear';n.extension='REPEAT'
        if k!='base': n.image.colorspace_settings.name='Non-Color'
        n.location=(-550,{'base':350,'rough':80,'normal':-190,'ao':-470}.get(k,-470))
        if k=='base': t.links.new(n.outputs['Color'],bs.inputs['Base Color'])
        elif k=='rough': t.links.new(n.outputs['Color'],bs.inputs['Roughness'])
        elif k=='orm':
            sep=t.nodes.new('ShaderNodeSeparateColor');sep.mode='RGB';sep.location=(-100,80)
            t.links.new(n.outputs['Color'],sep.inputs['Color']);t.links.new(sep.outputs['Green'],bs.inputs['Roughness']);t.links.new(sep.outputs['Blue'],bs.inputs['Metallic'])
        elif k=='normal':
            no=t.nodes.new('ShaderNodeNormalMap');no.inputs['Strength'].default_value=normalstrength;no.location=(-70,-180)
            t.links.new(n.outputs['Color'],no.inputs['Color']);t.links.new(no.outputs['Normal'],bs.inputs['Normal'])
        elif k=='ao':
            # glTF exporter recognizes glTF Material Output node input Occlusion.
            group=bpy.data.node_groups.get('glTF Material Output')
            if group is None:
                group=bpy.data.node_groups.new('glTF Material Output','ShaderNodeTree')
                group.interface.new_socket(name='Occlusion',in_out='INPUT',socket_type='NodeSocketFloat')
                group.nodes.new('NodeGroupInput');group.nodes.new('NodeGroupOutput')
            gn=t.nodes.new('ShaderNodeGroup');gn.node_tree=group;gn.location=(240,-300)
            t.links.new(n.outputs['Color'],gn.inputs['Occlusion'])
    return m

# Material files provided as relative paths, existing project's CC0 images. No synthetic noise substitute.
CONFIG=ROOT/'materials.json'
cfg=json.loads(CONFIG.read_text())
materials=[]
for v in cfg['materials']:
    paths={k:BASE/p for k,p in v['maps'].items()}
    assert all(p.exists() for p in paths.values()),str(paths)
    materials.append(mat_pbr(v['name'],paths,tuple(v.get('color',[.5,.5,.5,1])),v.get('roughness',.9),v.get('metallic',0),v.get('normal_strength',1)))
STONE,MORTAR,WOOD=range(3)
WALL_HALF=3.

class Builder:
    def __init__(self,name):
        self.name=name;self.v=[];self.f=[];self.uvs=[];self.mi=[]
    def face(self,points,material,scale=1.0,offset=(0,0)):
        # points are indices, projected in world-space per dominant side, one UV per loop.
        p=[Vector(self.v[i]) for i in points]
        norm=(p[1]-p[0]).cross(p[2]-p[0])
        if norm.length<1e-8:return
        axis=max(range(3),key=lambda j:abs(norm[j]))
        dims=tuple(j for j in range(3) if j!=axis)
        if material==WOOD:
            # Beam crop has aspect 1:8. Keep longitudinal grain aligned to the longest projected axis.
            ds=[max(v[j] for v in p)-min(v[j] for v in p) for j in dims]
            long=dims[0] if ds[0]>=ds[1] else dims[1];short=dims[1] if long==dims[0] else dims[0]
            uv=[(x[short]*5.0+offset[0], x[long]*.72+offset[1]) for x in p]
        elif material==STONE:
            uv=[(x[dims[0]]*scale*.72+offset[0],x[dims[1]]*scale*1.44+offset[1]) for x in p]
        else:uv=[(x[dims[0]]*scale+offset[0],x[dims[1]]*scale+offset[1]) for x in p]
        self.f.append(tuple(points));self.uvs.append(uv);self.mi.append(material)
    def cuboid(self,lo,hi,material,scale=.65):
        # Continuous core, coping and platform, not the dressed masonry.
        x0,y0,z0=lo;x1,y1,z1=hi; i=len(self.v)
        self.v += [(x0,y0,z0),(x1,y0,z0),(x1,y1,z0),(x0,y1,z0),
                   (x0,y0,z1),(x1,y0,z1),(x1,y1,z1),(x0,y1,z1)]
        for q in [(0,3,2,1),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]:self.face([i+j for j in q],material,scale)
    def stone(self,cx,cz,w,h,near,far,material=STONE,jitter=.033,slant=0,seed=None):
        # Convex chamfered hand-dressed field stones, actual 3D silhouette, three rings.
        # y spans inward to outward (can be positive or negative); front is far.
        local=random.Random(seed if seed is not None else rng.randrange(1<<30))
        hw=w*.5;hh=h*.5
        cutx=min(w*.16,.07);cutz=min(h*.19,.053)
        outline=[(-hw+cutx,-hh),(hw-cutx,-hh),(hw,-hh+cutz),(hw,hh-cutz),
                 (hw-cutx,hh),(-hw+cutx,hh),(-hw,hh-cutz),(-hw,-hh+cutz)]
        # Keep a convex-ish contour with restrained irregular chiseling.
        outline=[(x+local.uniform(-jitter,jitter)*.48,z+local.uniform(-jitter,jitter)*.40) for x,z in outline]
        # Edge depth variance, distinct surface planes in masonry.
        idx=len(self.v);off=(local.uniform(0,5),local.uniform(0,5))
        sign=1 if far>near else -1
        face_depth=min(abs(far-near)*.34,.04)
        for nr,(y,fac) in enumerate([(near,.92),(far-sign*face_depth,1.0),(far,.86)]):
            for x,z in outline:
                xx=cx+x*fac+slant*z
                zz=cz+z*fac
                yy=y+local.uniform(-.009,.009) if nr==2 else y
                self.v.append((max(-WALL_HALF,min(WALL_HALF,xx)),max(-.625,min(.625,yy)),max(0.,min(3.8,zz))))
        # This outline CCW in x/z (normal -Y). Reorient negative/positive.
        def oriented(ids):
            return ids if sign<0 else ids[::-1]
        self.face(oriented([idx+7-j for j in range(8)]),material,.8,off)
        for ring in range(2):
            for j in range(8):
                k=(j+1)%8
                self.face(oriented([idx+ring*8+j,idx+ring*8+k,idx+(ring+1)*8+k,idx+(ring+1)*8+j]),material,.8,off)
        # Nonplanar front tessellation through a restrained raised center.
        c=len(self.v);self.v.append((cx,max(-.625,min(.625,far+sign*local.uniform(.003,.017))),cz+local.uniform(-.025,.025)))
        for j in range(8):self.face(oriented([idx+16+j,idx+16+(j+1)%8,c]),material,.8,off)
    def object(self):
        mesh=bpy.data.meshes.new(self.name);mesh.from_pydata(self.v,[],self.f);mesh.update()
        for mat in materials:mesh.materials.append(mat)
        uv=mesh.uv_layers.new(name='UVMap')
        for p,loops,mi in zip(mesh.polygons,self.uvs,self.mi):
            p.material_index=mi
            for li,xy in zip(p.loop_indices,loops):uv.data[li].uv=xy
        # validate topology and consistent normals with a connected component per stone.
        import bmesh
        bm=bmesh.new();bm.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
        bm.to_mesh(mesh);bm.free();mesh.update()
        mesh.validate(verbose=False)
        ob=bpy.data.objects.new(self.name,mesh);bpy.context.scene.collection.objects.link(ob)
        return ob

def courses(builder,zlo,zhi,din,dout,seed,lo=False,x0=None,x1=None,lower=False):
    x0=-WALL_HALF if x0 is None else x0;x1=WALL_HALF if x1 is None else x1
    r=random.Random(seed)
    y=zlo;row=0
    while y<zhi-.001:
        nominal=.31 if lower else .38
        rh=min(zhi-y,r.uniform(nominal*.84,nominal*1.14))
        if zhi-y-rh<.12:rh=zhi-y
        mid=y+rh*.5
        # alternating bond less regular than running bond; no vertical seam stack.
        x=x0;ix=0
        while x<x1-.001:
            maxw=1.16 if lower else .86
            wd=min(x1-x,r.uniform(.39,maxw))
            if ix==0 and row%2:wd=min(x1-x,.34+r.uniform(.02,.14))
            if x1-x-wd<.20:wd=x1-x
            cx=x+wd*.5
            edge=.012 if x==x0 or x+wd>=x1-.001 else .022
            # thin true recessed joints; front face depth variation <=3cm.
            if not lo or r.random()<.25:
                depth=dout+(1 if dout>din else -1)*r.uniform(-.016,.018)
                builder.stone(cx,mid,wd-edge*2,rh-.025,din,depth,jitter=.033,slant=r.uniform(-.08,.08),seed=r.randrange(1<<30))
            x+=wd;ix+=1
        y+=rh;row+=1

def build(level,half=3.,prefix='FortWall'):
    global WALL_HALF
    WALL_HALF=half
    low=level==1
    core=Builder(prefix+'_Core')
    # tapered plinth: thick lower foundation, recessed continuous mortar core.
    core.cuboid((-half,-.610,0),(half,.610,.31),MORTAR,.78)
    core.cuboid((-half,-.565,.31),(half,.565,.64),MORTAR,.78)
    core.cuboid((-half,-.503,.64),(half,.503,3.10),MORTAR,.64)
    core.cuboid((-half,-.590,3.10),(half,.590,3.22),STONE,.8)
    # Continuous wooden wall-walk deck on town side, narrow inside envelope.
    core.cuboid((-half,-.54,3.22),(half,.05,3.265),WOOD,.9)
    blocks=Builder(prefix+'_Masonry')
    for sgn in [-1,1]:
        courses(blocks,0,.32,sgn*.59,sgn*.614,42+sgn,low,lower=True)
        courses(blocks,.32,.64,sgn*.54,sgn*.568,65+sgn,low,lower=True)
        courses(blocks,.64,3.10,sgn*.485,sgn*.55,1487+sgn,low)
        # Individual coping strips along both faces read as large worn capping stones.
        r=random.Random(105+sgn)
        nc=round(half*2/.75);cw=half*2/nc
        for i in range(nc):
            blocks.stone(-half+cw*(i+.5),3.16,cw-.025,.15,sgn*.53,sgn*.613,jitter=.015,seed=r.randrange(1<<30))
    # Merlons on outward +Y side, actual open crenels, masonry brick bonding.
    for i in range(math.ceil((half*2-1.)/2.0)):
        cx=-half+.5+i*2.
        x0=cx-.5;x1=cx+.5
        core.cuboid((x0,.15,3.22),(x1,.57,3.71),MORTAR,.65)
        # cap preserves diagonal bevels at near camera, coping seam expressed geometry.
        blocks.stone(cx,3.745,.98,.11,.15,.60,jitter=.01,seed=155+i)
        # 2 individual courses each face on high; 1 low.
        for sgn in [-1,1]:
            aa=.18 if sgn==-1 else .53
            bb=.125 if sgn==-1 else .60
            courses(blocks,3.24,3.68,aa,bb,320+i*8+sgn,low,x0+.015,x1-.015)
    wood=Builder(prefix+'_Timber')
    # Interior safety rail with physically modeled posts and cap (visual only).
    posts=max(2,math.ceil(half*2/1.5))
    for i in range(posts+1):
        x=-half+.06+(half*2-.12)*i/posts
        wood.cuboid((x-.055,-.57,3.23),(x+.055,-.46,3.69),WOOD,1.25)
    wood.cuboid((-half,-.58,3.60),(half,-.45,3.70),WOOD,1.25)
    # Visible parallel strip board edges (high only).
    if not low:
        nboards=round(half*2/.6);bw=half*2/nboards
        for i in range(nboards):
            x=-half+bw*(i+.5)
            wood.cuboid((x-bw*.475,-.41,3.265),(x+bw*.475,-.03,3.283),WOOD,1.25)
    obs=[core.object(),blocks.object(),wood.object()]
    return obs

def stats(obs):
    ret={'objects':len(obs),'triangles':0,'vertices':0,'uv_layers':0,'materials':set(),'bounds_min':[999.]*3,'bounds_max':[-999.]*3,'zero_area_faces':0}
    for ob in obs:
        m=ob.data;m.calc_loop_triangles()
        ret['triangles']+=len(m.loop_triangles);ret['vertices']+=len(m.vertices);ret['uv_layers']+=len(m.uv_layers)
        ret['materials'].update(m.materials[p.material_index].name for p in m.polygons)
        for v in m.vertices:
            for i,n in enumerate(v.co):
                ret['bounds_min'][i]=min(ret['bounds_min'][i],float(n));ret['bounds_max'][i]=max(ret['bounds_max'][i],float(n))
        ret['zero_area_faces']+=sum(p.area<1e-10 for p in m.polygons)
    ret['materials']=sorted(ret['materials'])
    return ret

def export(obs,name):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs:o.select_set(True)
    bpy.context.view_layer.objects.active=obs[0]
    bpy.ops.export_scene.gltf(filepath=str(ROOT/name),export_format='GLB',use_selection=True,export_yup=True,export_apply=True,export_normals=True,export_texcoords=True,export_materials='EXPORT',export_image_format='AUTO')


records={}
all_obs=[]
for prefix,half in [('FortWall',3.),('FortWallShort',1.8)]:
    high=build(0,half,prefix);records[prefix]=stats(high);export(high,prefix+'.glb')
    for ob in high:ob.hide_set(True);ob.hide_render=True
    low=build(1,half,prefix+'_LOD1');records[prefix+'_LOD1']=stats(low);export(low,prefix+'_LOD1.glb')
    for ob in low:ob.hide_set(True);ob.hide_render=True
    all_obs.extend(high+low)
    if prefix=='FortWall':
        render_obs=high
for ob in render_obs:ob.hide_set(False);ob.hide_render=False
# Pack all PBR images into editable scene. Both short and long LOD variants are kept, hidden except standard high for inspection.
bpy.ops.file.pack_all()
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'FortWall.blend'))
out={'variants':records,'materials':cfg,'textures':[{'name':i.name,'width':i.size[0],'height':i.size[1],'packed':bool(i.packed_file)} for i in bpy.data.images if i.source=='FILE'],'note':'Bounds listed Blender x,y,z; glTF y-up gives x/z depth and y height.'}
(ROOT/'metrics.json').write_text(json.dumps(out,indent=2,ensure_ascii=False))
print('WALL_METRICS',json.dumps(out,ensure_ascii=False))
