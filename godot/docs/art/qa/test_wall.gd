extends SceneTree
var checks:=0
var failures:=0
func _initialize()->void:
	call_deferred("run")
func ck(ok:bool,label:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	else:print("PASS ",label)
func run()->void:
	var variants={"FortWall":Vector3(6,3.8,1.25),"FortWall_LOD1":Vector3(6,3.8,1.25),"FortWallShort":Vector3(3.6,3.8,1.25),"FortWallShort_LOD1":Vector3(3.6,3.8,1.25)}
	var tri_count={}
	for id in variants:
		var sc:=load("res://assets/fortifications/"+id+".glb") as PackedScene
		ck(sc!=null,id+" imported")
		if not sc:continue
		var ob:=sc.instantiate() as Node3D
		root.add_child(ob)
		var meshes:=ob.find_children("*","MeshInstance3D",true,false)
		ck(meshes.size()==3,id+" three actual meshes")
		var combined:=AABB()
		var first:=true
		var tri:=0
		var surface_count:=0
		var have=[]
		for n in meshes:
			var m:MeshInstance3D=n
			var a:=m.global_transform*m.get_aabb()
			if first:combined=a;first=false
			else:combined=combined.merge(a)
			for i in m.mesh.get_surface_count():
				surface_count+=1
				var arr:=m.mesh.surface_get_arrays(i)
				ck(arr[Mesh.ARRAY_VERTEX]!=null and arr[Mesh.ARRAY_VERTEX].size()>0,id+" geometry")
				ck(arr[Mesh.ARRAY_TEX_UV]!=null and arr[Mesh.ARRAY_TEX_UV].size()==arr[Mesh.ARRAY_VERTEX].size(),id+" UV")
				ck(arr[Mesh.ARRAY_NORMAL]!=null and arr[Mesh.ARRAY_NORMAL].size()==arr[Mesh.ARRAY_VERTEX].size(),id+" normals")
				tri+=arr[Mesh.ARRAY_INDEX].size()/3 if arr[Mesh.ARRAY_INDEX]!=null else arr[Mesh.ARRAY_VERTEX].size()/3
				var mat:=m.mesh.surface_get_material(i) as StandardMaterial3D
				ck(mat!=null and mat.albedo_texture!=null and mat.normal_enabled and mat.normal_texture!=null and mat.roughness_texture!=null,id+" PBR")
				ck(mat!=null and mat.ao_enabled and mat.ao_texture!=null,id+" AO")
				if mat and mat.resource_name not in have:have.append(mat.resource_name)
		ck(combined.size.distance_to(variants[id])<.006,id+" exact modular bounds "+str(combined))
		ck(absf(combined.position.y)<.003,id+" ground origin")
		ck(have.size()==3,id+" three distinct materials")
		ck(surface_count<=6,id+" bounded surfaces "+str(surface_count))
		tri_count[id]=tri
		print("WALL_TRI ",id," ",tri," surfaces=",surface_count)
		ob.queue_free()
		await process_frame
	ck(tri_count.FortWall_LOD1<float(tri_count.FortWall)*.5,"long LOD <50% geometry")
	ck(tri_count.FortWallShort_LOD1<float(tri_count.FortWallShort)*.5,"short LOD <50% geometry")
	print("WALL_QA_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
