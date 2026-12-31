import bpy,math,json,bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from pathlib import Path
R=Path(__file__).parent
bpy.ops.wm.open_mainfile(filepath=str(R/'Forge.blend'))
out={}
for l in ['LOD0_','LOD1_']:
 objs=[o for o in bpy.data.objects if o.type=='MESH' and o.name.startswith(l)]
 vv=[];ff=[];nonmanifold=0;bad=0;zeros=0;tris=0
 for o in objs:
  m=o.data;m.calc_loop_triangles();tris+=len(m.loop_triangles)
  bm=bmesh.new();bm.from_mesh(m);nonmanifold+=sum(not e.is_manifold for e in bm.edges);zeros+=sum(f.calc_area()<1e-10 for f in bm.faces);bm.free()
  bad+=sum(not math.isfinite(float(x)) for uv in m.uv_layers.active.data for x in uv.uv)
  off=len(vv);vv.extend([o.matrix_world@v.co for v in m.vertices]);ff.extend([tuple(off+k for k in f.vertices) for f in m.polygons])
 tree=BVHTree.FromPolygons(vv,ff)
 results={}
 # open axial passage: x ±.85, shoulder & standing head, through to rear before bellows
 for x in [-.85,-.65,-.3,0,.3,.65,.85]:
  for z in [.18,.75,1.3,1.85]:
   hit=tree.ray_cast(Vector((x,-2.9,z)),Vector((0,1,0)),3.9)
   results[f'clear:{x}:{z}']=hit[0] is None
 # rear wall, left/right walls
 for x in [-.75,0,.75]:
  for z in [.50,1.35,2.2]:
   results[f'rear:{x}:{z}']=tree.ray_cast(Vector((x,3,z)),Vector((0,-1,0)),1.0)[0] is not None
 for side in [-1,1]:
  for y in [-1.4,0,1.4]:
   for z in [.55,1.5,2.2]:
    results[f'side:{side}:{y}:{z}']=tree.ray_cast(Vector((side*3.1,y,z)),Vector((-side,0,0)),.7)[0] is not None
 out[l]={'meshes':len(objs),'triangles':tris,'bounds_blender':[[min(p[k] for p in vv),max(p[k] for p in vv)] for k in range(3)],'nonmanifold':nonmanifold,'zero_faces':zeros,'nonfinite_uv':bad,'passed':sum(results.values()),'total':len(results),'failures':[k for k,v in results.items() if not v]}
 print(l,out[l])
(R/'blender_qa.json').write_text(json.dumps(out,indent=2))
