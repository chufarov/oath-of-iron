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
	var specs = {"WestHomeA":25774,"WestHomeA_LOD1":9420,"WestHomeB":24890,"WestHomeB_LOD1":7480}
	var ranges:Dictionary={}
	for label in specs:
		var p = load("res://assets/residences/"+label+".glb") as PackedScene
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
		check(mats==8 and textures==5,label+" mapped material count "+str(textures)+"/"+str(mats))
		check(abs(bound.position.y)<.001 and bound.size.y>7.0 and bound.size.y<7.6,label+" floor origin & height")
		ranges[label]=bound
		await physics_frame
		await physics_frame
		var is_a=label.begins_with("WestHomeA")
		var x = -1.62 if is_a else -1.404
		var y = 3.2 if is_a else 2.94
		var z = 2.5 if is_a else 2.4
		var state=m.get_world_3d().direct_space_state
		var gap_hit=state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x+.13,y,z+.80),Vector3(x+.13,y,z-.5)))
		var adjacent=state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x+.65,y,z+.80),Vector3(x+.65,y,z-.5)))
		check(not gap_hit.is_empty() and not adjacent.is_empty(),label+" recess and adjacent surface")
		if not gap_hit.is_empty() and not adjacent.is_empty():
			print(label," recess=",gap_hit.position.z," front=",adjacent.position.z)
			check(adjacent.position.z-gap_hit.position.z>.12,label+" genuine reveal depth")
		# Four-sided shell closure at representative points between ground and eaves.
		var half_w=2.7 if is_a else 2.6
		var half_d=2.5 if is_a else 2.4
		for side in range(4):
			var yaw=side*PI/2.0
			var outward=Vector3(sin(yaw),0,cos(yaw))
			var lateral=Vector3(cos(yaw),0,-sin(yaw))
			var distance=half_d if side%2==0 else half_w
			var lateral_half=half_w if side%2==0 else half_d
			var all_closed=true
			for floor_height in [.27,1.34,2.64,3.54]:
				for f in [-.73,-.37,0.0,.37,.73]:
					var anchor=lateral*lateral_half*f+Vector3.UP*floor_height
					var hit=state.intersect_ray(PhysicsRayQueryParameters3D.create(anchor+outward*(distance+.6),anchor+outward*(distance-.6)))
					if hit.is_empty(): all_closed=false
			check(all_closed,label+" shell coverage side "+str(side)+" (20 rays)")
		m.queue_free()
		await process_frame
	for stem in ["WestHomeA","WestHomeB"]:
		check(ranges.has(stem) and ranges.has(stem+"_LOD1") and ranges[stem].position.distance_to(ranges[stem+"_LOD1"].position)<.003 and ranges[stem].size.distance_to(ranges[stem+"_LOD1"].size)<.003,stem+" consistent LOD AABB")
	print("RESIDENCE_TEST ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
