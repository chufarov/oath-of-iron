extends SceneTree
# Loaded actual world and original GLB tankards. No additional prop art.
func _initialize():call_deferred("test")
func test():
	var folder:String=get_script().resource_path.get_base_dir()
	var module:=GDScript.new()
	module.source_code=FileAccess.get_file_as_string(folder+"/physical_carry.gd")
	assert(module.reload()==OK)
	var world:Node3D=load("res://world.gd").new()
	root.add_child(world)
	await world.assemble(2,false)
	await physics_frame
	await physics_frame
	var hero:=CharacterBody3D.new()
	world.add_child(hero)
	hero.collision_mask=3
	var col:=CollisionShape3D.new()
	var cap:=CapsuleShape3D.new()
	cap.radius=.32
	cap.height=1.70
	col.shape=cap
	col.position.y=.87
	hero.add_child(col)
	hero.position=Vector3(-1.40,.055,7.582)
	# Choose the existing edge mug without moving or duplicating it.
	var accessible:Array[Node3D]=[]
	for child in world.get_children():
		if child is Node3D and child.get_meta("asset_key","")=="OakTankard" and child.position.z<9.:
			accessible.append(child)
	assert(accessible.size()==3)
	accessible.sort_custom(func(a:Node3D,b:Node3D):return a.position.x>b.position.x)
	var cup:=accessible[0]
	assert(absf(cup.position.x+1.88)<.015)
	await physics_frame
	await physics_frame
	var carry:RefCounted=module.new()
	carry.setup(world,hero)
	await physics_frame
	await physics_frame
	assert(carry.list_ids().size()==6)
	var eye:=hero.global_position+Vector3.UP*1.60
	var gaze:=(cup.global_position+Vector3.UP*.085-eye).normalized()
	var id:String=carry.target(eye,gaze)
	assert(not id.is_empty() and carry.get_node(id)==cup)
	var initial:Transform3D=cup.global_transform
	assert(carry.pickup(id,eye,initial))
	assert(cup.global_transform.is_equal_approx(initial))
	var held_save:Dictionary=carry.save_state()
	assert(held_save.normalized_held==id)
	assert(Vector3(held_save.objects[id].position[0],held_save.objects[id].position[1],held_save.objects[id].position[2]).is_equal_approx(initial.origin))
	var grip:=initial
	grip.origin.y+=.30
	for i in range(12):
		var sample:Dictionary=carry.tick(grip,1./60.)
		assert(sample.status=="held")
	assert(cup.global_position.distance_to(grip.origin)<.005)
	# Deliberately drive a grip into the player's actual collider; it must
	# not enter the body or push/teleport the hero.
	var bad_grip:=grip
	bad_grip.origin=Vector3(hero.global_position.x,grip.origin.y,hero.global_position.z)
	var rejected:=false
	for i in range(10):
		var blocked:Dictionary=carry.tick(bad_grip,1./60.)
		if blocked.status=="blocked":rejected=true;break
	assert(rejected and carry._clear(id,cup.global_transform))
	for i in range(12):carry.tick(grip,1./60.)
	assert(cup.global_position.distance_to(grip.origin)<.005)
	# Real carry grip outside body capsule. Move only along existing clear
	# central aisle, maintaining the same tankard and sampled swept pose.
	var hold_offset:=Vector3(-.55,1.13-hero.global_position.y,-.24)
	grip.origin=hero.global_position+hold_offset
	for i in range(12):carry.tick(grip,1./60.)
	assert(cup.global_position.distance_to(grip.origin)<.015)
	var original_hero:=hero.global_position
	for i in range(40):
		hero.global_position.x+=.016
		await physics_frame
		grip.origin=hero.global_position+hold_offset
		var carry_step:Dictionary=carry.tick(grip,1./60.)
		assert(carry_step.status=="held")
	for i in range(40):
		hero.global_position.x-=.016
		await physics_frame
		grip.origin=hero.global_position+hold_offset
		assert(carry.tick(grip,1./60.).status=="held")
	assert(hero.global_position.distance_to(original_hero)<.001)
	eye=hero.global_position+Vector3.UP*1.6
	var surface:=Vector3(-1.92,.885,7.69)
	gaze=(surface-eye).normalized()
	var placement:Variant=carry.placement_target(eye,gaze)
	assert(placement is Transform3D)
	assert(not carry.place_at(placement,eye))
	var above:Transform3D=placement
	above.origin.y+=.25
	for i in range(18):carry.tick(above,1./60.)
	for i in range(18):carry.tick(placement,1./60.)
	assert(carry.place_at(placement,eye))
	assert(carry.held_id().is_empty())
	assert(carry.get_node(id)==cup)
	assert(cup.global_position.distance_to(placement.origin)<.003)
	# Verify real inn wall collision while actually carrying the same mug
	# around the table along the open front aisle. Body motion is swept too.
	assert(carry.pickup(id,eye,cup.global_transform))
	var walk_grip:=cup.global_transform
	walk_grip.origin.y+=.30
	for i in range(12):carry.tick(walk_grip,1./60.)
	walk_grip.origin=hero.global_position+Vector3(-.55,1.13-hero.global_position.y,-.24)
	for i in range(14):carry.tick(walk_grip,1./60.)
	# Follow an arc outside the torso; a straight chord cuts into the capsule.
	walk_grip.origin=hero.global_position+Vector3(-.53,1.13-hero.global_position.y,-.59)
	for i in range(14):carry.tick(walk_grip,1./60.)
	var forward_hold:=Vector3(0.,1.13-hero.global_position.y,-.62)
	walk_grip.origin=hero.global_position+forward_hold
	for i in range(14):carry.tick(walk_grip,1./60.)
	assert(cup.global_position.distance_to(walk_grip.origin)<.02)
	for axis in [Vector3(0,0,-1),Vector3(-1,0,0)]:
		var target_coord:=6.02 if axis.z<0. else -4.02
		var dimension:=2 if axis.z<0. else 0
		while absf(hero.position[dimension]-target_coord)>.022:
			var move:Vector3=axis*minf(.022,absf(hero.position[dimension]-target_coord))
			assert(hero.move_and_collide(move)==null)
			await physics_frame
			walk_grip.origin=hero.global_position+forward_hold
			assert(carry.tick(walk_grip,1./60.).status=="held")
	var wall_grip:=walk_grip
	wall_grip.origin.x=-4.58
	var blocked_by_wall:=false
	for i in range(12):
		var sample:Dictionary=carry.tick(wall_grip,1./60.)
		if sample.status=="blocked":
			blocked_by_wall=true
			assert(sample.reason=="solid_clearance")
			break
	assert(blocked_by_wall and cup.position.x> -4.42 and carry._clear(id,cup.global_transform))
	print("REAL_INN_WALL_BLOCK_PASS hero=",hero.position," cup=",cup.position)
	world.queue_free()
	await process_frame
	await process_frame
	quit()