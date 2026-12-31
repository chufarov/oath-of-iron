extends SceneTree
var checks := 0
var failures := 0
func _initialize() -> void: call_deferred("_test")
func check(ok:bool, label:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	else:print("PASS ",label)
func _test()->void:
	var specs = {"TowerHalfTimber":13172,"TowerHalfTimber_LOD1":2778,"TowerStone":16194,"TowerStone_LOD1":2180}
	var ranges:Dictionary={}
	for label in specs:
		var p = load("res://assets/fortifications/"+label+".glb") as PackedScene
		if p==null:
			check(false,label+" import")
			continue
		var m=p.instantiate()
		root.add_child(m)
		var total:=0
		var mats:=0
		var textures:=0
		var bound:=AABB()
		for o in m.find_children("*","MeshInstance3D",true,false):
			var mesh:Mesh=o.mesh
			bound=bound.merge(o.transform*mesh.get_aabb())
			for i in range(mesh.get_surface_count()):
				var a=mesh.surface_get_arrays(i)
				total+=a[Mesh.ARRAY_INDEX].size()/3 if a[Mesh.ARRAY_INDEX].size()>0 else a[Mesh.ARRAY_VERTEX].size()/3
				check(a[Mesh.ARRAY_TEX_UV].size()==a[Mesh.ARRAY_VERTEX].size(),label+" UV")
				var mat=mesh.surface_get_material(i) as StandardMaterial3D
				if mat:
					mats+=1
					if mat.albedo_texture and mat.normal_texture and mat.roughness_texture:textures+=1
			o.create_trimesh_collision()
		check(total==specs[label],label+" triangle count "+str(total))
		check(mats==({"TowerHalfTimber":8,"TowerHalfTimber_LOD1":7,"TowerStone":8,"TowerStone_LOD1":7}[label]) and textures==({"TowerHalfTimber":7,"TowerHalfTimber_LOD1":6,"TowerStone":6,"TowerStone_LOD1":5}[label]),label+" expected mapped materials "+str(textures)+"/"+str(mats))
		check(abs(bound.position.y)<.001 and bound.size.y>7.5 and bound.size.y<8.5,label+" floor origin & height")
		ranges[label]=bound
		await physics_frame
		await physics_frame
		var h = 2.45 if label.begins_with("TowerHalf") else 2.0
		var origin = Vector3(0,h,3.0)
		var gap_hit= m.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(origin,Vector3(0,h,0.2)))
		var adjacent= m.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(.45,h,3),Vector3(.45,h,.2)))
		check(not gap_hit.is_empty() and not adjacent.is_empty(),label+" recess and adjacent surface")
		if not gap_hit.is_empty() and not adjacent.is_empty():
			print(label," recess=",gap_hit.position.z," front=",adjacent.position.z)
			check(adjacent.position.z-gap_hit.position.z>.27,label+" genuine reveal depth")
		m.queue_free()
		await process_frame
	for stem in ["TowerHalfTimber","TowerStone"]:
		check(ranges.has(stem) and ranges.has(stem+"_LOD1") and ranges[stem].position.distance_to(ranges[stem+"_LOD1"].position)<.003 and ranges[stem].size.distance_to(ranges[stem+"_LOD1"].size)<.003,stem+" consistent LOD AABB")
	print("TOWER_TEST ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
