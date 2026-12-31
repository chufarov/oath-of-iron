extends SceneTree
var checks := 0
var failures := 0
func verify(ok:bool, msg:String):
 checks += 1
 if not ok:
  failures += 1
  printerr("FAIL: ",msg)
func _initialize():
 call_deferred("test")
func test():
 var bounds := {}
 var expected := {"EastHomeA":17930,"EastHomeB":17174,"EastHomeA_LOD1":8932,"EastHomeB_LOD1":8876}
 for name in ["EastHomeA","EastHomeB","EastHomeA_LOD1","EastHomeB_LOD1"]:
  var p:String = "res://assets/residences/"+name+".glb"
  var packed := load(p) as PackedScene
  verify(packed!=null,name+" loaded")
  if packed==null:continue
  var inst:=packed.instantiate()
  root.add_child(inst)
  var tris := 0
  var box := AABB()
  var got := false
  var mapped := 0
  for mi in inst.find_children("*","MeshInstance3D",true,false):
   var mesh:Mesh=mi.mesh
   mi.create_trimesh_collision()
   for i in mesh.get_surface_count():
    var arr:=mesh.surface_get_arrays(i)
    verify(arr[Mesh.ARRAY_VERTEX].size()>0,name+" vertices")
    verify(arr[Mesh.ARRAY_TEX_UV].size()==arr[Mesh.ARRAY_VERTEX].size(),name+" UV")
    verify(arr[Mesh.ARRAY_NORMAL].size()==arr[Mesh.ARRAY_VERTEX].size(),name+" normals")
    var indexes = arr[Mesh.ARRAY_INDEX]
    tris += (arr[Mesh.ARRAY_VERTEX].size() if indexes==null else indexes.size())/3
    var m=mesh.surface_get_material(i) as StandardMaterial3D
    verify(m!=null,name+" material")
    if m!=null and m.albedo_texture!=null:
     mapped += 1
     verify(m.normal_enabled and m.normal_texture!=null,name+" normal")
     verify(m.roughness_texture!=null,name+" roughness")
     verify(m.ao_enabled and m.ao_texture!=null,name+" AO")
   var bb: AABB = mi.global_transform*mesh.get_aabb()
   box=box.merge(bb) if got else bb
   got=true
  verify(mapped>=4,name+" mapped materials")
  verify(tris==expected[name],name+" exact triangles")
  bounds[name]=box
  verify(absf(box.position.y)<.13,name+" ground origin")
  verify(box.size.x>4.9 and box.size.x<6.0,name+" width extras")
  verify(box.size.z>4.8 and box.size.z<6.3,name+" depth extras")
  print(name," triangles=",tris," textured_surfaces=",mapped," AABB=",box)
  await physics_frame
  await physics_frame
  var w:=4.9
  var d:=5.2 if name.begins_with("EastHomeA") else 4.8
  var side_pts := [Vector3(-w/2+w*.73,1.48,d/2),Vector3(w/2,1.48,d/2-d*.30),Vector3(w/2-w*.29,1.48,-d/2),Vector3(-w/2,1.48,-d/2+d*.52)]
  var normals := [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]
  var tangents := [Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT,Vector3.BACK]
  for j in range(4):
   var pos:Vector3=side_pts[j]
   var n:Vector3=normals[j]
   var t:Vector3=tangents[j]
   var space=inst.get_world_3d().direct_space_state
   var h=space.intersect_ray(PhysicsRayQueryParameters3D.create(pos+n*.8,pos-n*.7))
   var a=space.intersect_ray(PhysicsRayQueryParameters3D.create(pos+t*.68+n*.8,pos+t*.68-n*.7))
   verify(not h.is_empty() and not a.is_empty(),name+" side "+str(j)+" closed wall and window")
   if not h.is_empty() and not a.is_empty():
    var recess:float=(a.position-h.position).dot(n)
    print(name," façade ",j," reveal=",recess)
    verify(recess>.11,name+" side "+str(j)+" actual reveal")
  inst.queue_free()
  await process_frame
 for name in ["EastHomeA","EastHomeB"]:
  verify(bounds[name].is_equal_approx(bounds[name+"_LOD1"]),name+" equal LOD AABB")
 print("QA checks ",checks," failures ",failures)
 quit(failures)
