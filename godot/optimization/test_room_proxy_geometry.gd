extends SceneTree
var count:=0
var passed:=0
var stage:Node3D
func _initialize():
 call_deferred("_test")
func check(v:bool,msg:String)->void:
 count+=1
 if v:passed+=1
 else:push_error(msg)
func _faces(inst:Node3D)->PackedVector3Array:
 var faces:=PackedVector3Array()
 for mi:MeshInstance3D in inst.find_children("*","MeshInstance3D",true,false):
  var rel:Transform3D=inst.global_transform.affine_inverse()*mi.global_transform
  for i in mi.mesh.get_surface_count():
   var a=mi.mesh.surface_get_arrays(i)
   var vv:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var ids:PackedInt32Array=a[Mesh.ARRAY_INDEX]
   if ids.is_empty():
    for v in vv:faces.append(rel*v)
   else:
    for id in ids:faces.append(rel*vv[id])
 return faces
func _body(faces:PackedVector3Array)->StaticBody3D:
 var body:=StaticBody3D.new();body.collision_layer=1;body.collision_mask=0
 var c:=CollisionShape3D.new();var sh:=ConcavePolygonShape3D.new()
 sh.backface_collision=true;sh.set_faces(faces);c.shape=sh;body.add_child(c);stage.add_child(body);return body
func _surface_info(inst:Node3D)->Dictionary:
 var mats:Dictionary={};var total:=0;var bounds:=AABB();var first:=true
 for mi:MeshInstance3D in inst.find_children("*","MeshInstance3D",true,false):
  var b:=inst.global_transform.affine_inverse()*mi.global_transform*mi.mesh.get_aabb()
  bounds=b if first else bounds.merge(b);first=false
  for i in mi.mesh.get_surface_count():
   var a=mi.mesh.surface_get_arrays(i);var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX];var ids:PackedInt32Array=a[Mesh.ARRAY_INDEX]
   total+=ids.size()/3 if not ids.is_empty() else v.size()/3
   check(a[Mesh.ARRAY_TEX_UV]!=null and a[Mesh.ARRAY_TEX_UV].size()==v.size(),"UV "+mi.name)
   check(a[Mesh.ARRAY_NORMAL]!=null and a[Mesh.ARRAY_NORMAL].size()==v.size(),"normal "+mi.name)
   var mat:=mi.mesh.surface_get_material(i) as StandardMaterial3D
   check(mat!=null,"PBR material "+mi.name)
   if mat==null:continue
   var paths:Array=[]
   for tx in [mat.albedo_texture,mat.normal_texture,mat.roughness_texture,mat.ao_texture,mat.metallic_texture,mat.emission_texture]:
    paths.append(tx.resource_path if tx!=null else "")
   mats[mat.resource_name]=[paths,mat.albedo_color,mat.roughness,mat.metallic,mat.transparency,mat.normal_enabled,mat.ao_enabled,mat.emission_enabled]
 return {"total":total,"materials":mats,"bounds":bounds}
func _grid(rays:Array,id:String,axis:int,along0:float,along1:float,y0:float,y1:float,cross0:float,cross1:float)->void:
 var other:=2 if axis==0 else 0
 for i in range(9):
  for j in range(7):
   var a:=Vector3.ZERO;a[axis]=cross0;a[other]=lerpf(along0,along1,float(i)/8.);a.y=lerpf(y0,y1,float(j)/6.)
   var b:=a;b[axis]=cross1
   rays.append([id,a,b])
func _rays(kind:String)->Array:
 var r:Array=[]
 if kind=="cottage":
  _grid(r,"door",2,-1.80,-1.03,.55,2.1,2.75,2.02)
  _grid(r,"front window",2,-.10,1.39,1.24,1.90,2.75,2.02)
  _grid(r,"rear window",2,-.58,.28,1.27,1.83,-2.72,-1.98)
  _grid(r,"left window",0,-.01,.85,1.27,1.80,-2.75,-1.98)
  _grid(r,"right window",0,.43,1.03,1.32,1.80,2.75,1.98)
 else:
  _grid(r,"door",2,-2.08,-.78,.30,2.1,2.45,1.65)
  _grid(r,"front window",2,-.08,2.16,.83,2.20,2.45,1.70)
  _grid(r,"rear window",2,-1.84,-.24,.90,2.00,-2.48,-1.70)
  _grid(r,"left window",0,-1.00,-.05,1.05,1.88,-2.72,-2.08)
  _grid(r,"right small window",0,-1.35,-.78,.43,.98,2.72,2.08)
  _grid(r,"right window",0,.55,1.57,1.05,1.88,2.72,2.08)
 # Reverse every segment to verify inside-outside as well.
 for row in r.duplicate():
  r.append([row[0]+" reverse",row[2],row[1]])
 return r
func _test():
 stage=Node3D.new();root.add_child(stage)
 for kind in ["cottage","merchant"]:
  var name_="CottageRoom" if kind=="cottage" else "MerchantRoom"
  var path="res://assets/interiors/"+kind+"/"+name_
  var rays:=_rays(kind);var prior:Array=[];var high_stats:Dictionary={}
  var clear_count:=0;var matched:=0
  for low in [false,true]:
   var packed=load(path+("_LOD1" if low else "")+".glb") as PackedScene
   check(packed!=null,kind+" import")
   if packed==null:continue
   var inst:=packed.instantiate() as Node3D;stage.add_child(inst)
   var info:=_surface_info(inst)
   var body:=_body(_faces(inst));await physics_frame;await physics_frame
   var space:=stage.get_world_3d().direct_space_state
   for i in rays.size():
    var row:Array=rays[i]
    var q=PhysicsRayQueryParameters3D.create(row[1],row[2],1);q.hit_back_faces=true
    var hit:=space.intersect_ray(q)
    if not low:
     prior.append(null if hit.is_empty() else hit.position)
     if hit.is_empty():clear_count+=1
    else:
     var same:bool=(prior[i]==null and hit.is_empty()) or (prior[i]!=null and not hit.is_empty() and (prior[i] as Vector3).distance_to(hit.position)<.003)
     if same:matched+=1
     check(same,kind+" aperture "+str(row))
   if not low:high_stats=info
   else:
    check(info.materials==high_stats.materials,kind+" exact imported material/texture identities")
    check(info.total<high_stats.total,kind+" lower triangle budget")
    check(info.bounds.position.distance_to(high_stats.bounds.position)<.008 and info.bounds.end.distance_to(high_stats.bounds.end)<.008,kind+" AABB unchanged")
    print("ROOM_PROXY ",kind," high=",high_stats.total," low=",info.total," materials=",info.materials.size()," aperture=",matched,"/",rays.size()," actual_clear_high=",clear_count)
   body.queue_free();inst.queue_free();await physics_frame
 print("ROOM_PROXY_GEOMETRY_RESULT ",passed,"/",count)
 quit(0 if count==passed else 1)
