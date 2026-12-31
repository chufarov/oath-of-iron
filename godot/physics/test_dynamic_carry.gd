extends SceneTree
const Carry=preload("res://interaction/physical_carry.gd")
func _initialize():call_deferred("test")
func collect(carry:RefCounted,id:String,surface_height:float)->Dictionary:
	var start:Transform3D=carry.dynamics.pose(id)
	var peak:=0.
	var lowest:=start.origin.y
	var impact:=-1.
	var settle_ticks:=0
	var prev_v:=0.
	for i in range(600):
		await physics_frame
		carry.tick_dynamics(1./60.)
		var rb:RigidBody3D=carry.dynamics.body(id)
		peak=maxf(peak,rb.linear_velocity.length())
		lowest=minf(lowest,rb.global_position.y)
		if impact<0. and prev_v<-.15 and rb.linear_velocity.y>=-.15:impact=float(i+1)/60.
		prev_v=rb.linear_velocity.y
		settle_ticks=i+1
		if i%120==0:print("DYNAMIC_SAMPLE ",i," p=",rb.global_position," v=",rb.linear_velocity," w=",rb.angular_velocity," sleep=",rb.sleeping," quiet=",carry.dynamics._entries[id].quiet)
		if carry.dynamics_settled(id) and i>40:break
	if not carry.dynamics_settled(id):
		var rb:RigidBody3D=carry.dynamics.body(id)
		print("UNSETTLED FINAL ",rb.global_transform," v=",rb.linear_velocity," w=",rb.angular_velocity," sleep=",rb.sleeping," quiet=",carry.dynamics._entries[id].quiet)
	assert(carry.dynamics_settled(id))
	var p:Transform3D=carry.dynamics.pose(id)
	return {"height":start.origin.y-surface_height,"peak_mps":peak,"impact_s":impact,"settle_s":float(settle_ticks)/60.,"lowest_y":lowest,"final":p.origin,"up_dot":p.basis.y.dot(Vector3.UP),"horizontal":Vector2(p.origin.x-start.origin.x,p.origin.z-start.origin.z).length()}

func test():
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
	var carry:=Carry.new()
	carry.setup(world,hero)
	await physics_frame
	await physics_frame
	assert(carry.list_ids().size()==6)
	assert(carry.dynamics.surface_count()==8)
	var before_save:=carry.save_state()
	assert(before_save.objects.size()==6)
	var eye:=hero.global_position+Vector3.UP*1.6
	var cup:Node3D=carry.get_node("tankard_01")
	var gaze:=(cup.global_position+Vector3.UP*.085-eye).normalized()
	var id:=carry.target(eye,gaze)
	assert(id=="tankard_01")
	assert(carry.pickup(id,eye,cup.global_transform))
	var raised:=cup.global_transform
	raised.origin.y+=.30
	for i in range(12):assert(carry.tick(raised,1./60.).status=="held")
	var hero_fixed:=hero.global_position
	assert(carry.release_dynamic())
	assert(carry.held_id().is_empty() and not carry.can_save_state())
	assert(carry.save_state().is_empty())
	var rb:RigidBody3D=carry.dynamics.body(id)
	assert(is_equal_approx(rb.mass,.38) and rb.continuous_cd and rb.can_sleep)
	assert(rb.collision_layer==4 and rb.collision_mask==5 and hero in rb.get_collision_exceptions())
	assert(cup.get_node("CarryQueryBody").collision_layer==0)
	assert((hero.collision_mask & rb.collision_layer)==0)
	var table_metrics:Dictionary=await collect(carry,id,.885)
	print("ACTUAL_TABLE_RELEASE ",table_metrics)
	assert(hero.global_position==hero_fixed)
	assert(table_metrics.peak_mps>1.5 and table_metrics.final.y>.82 and table_metrics.final.y<.94 and table_metrics.up_dot>.94)
	assert(carry.can_save_state() and carry.can_standing_pickup(id))
	var table_save:=carry.save_state()
	assert(table_save.objects[id].dynamic and table_save.objects[id].rotation.size()==4)
	assert(carry.restore_state(table_save))
	for i in range(150):
		await physics_frame
		carry.tick_dynamics(1./60.)
		if carry.dynamics_settled(id) and i>15:break
	assert(carry.get_node(id)==cup and carry.can_standing_pickup(id))
	# Existing E-style pickup can re-grab an upright dynamic mug on the
	# tabletop, including the native 10mm solver contact recovery.
	assert(carry.pickup(id,eye,cup.global_transform))
	raised=cup.global_transform
	raised.origin.y+=.30
	for i in range(20):carry.tick(raised,1./60.)
	assert(cup.global_position.distance_to(raised.origin)<.015)
	var hold_offset:=Vector3(-.55,1.13-hero.global_position.y,-.24)
	var grip:=raised
	grip.origin=hero.global_position+hold_offset
	for i in range(15):carry.tick(grip,1./60.)
	assert(cup.global_position.distance_to(grip.origin)<.015)
	for i in range(48):
		assert(hero.move_and_collide(Vector3(.016,0.,0.))==null)
		await physics_frame
		grip.origin=hero.global_position+hold_offset
		assert(carry.tick(grip,1./60.).status=="held")
	hero_fixed=hero.global_position
	assert(carry.release_dynamic(Vector3(.05,0.,0.),Vector3(0.,0.,2.8)))
	assert(not carry.can_save_state() and carry.save_state().is_empty())
	var floor_metrics:Dictionary=await collect(carry,id,.055)
	print("ACTUAL_FLOOR_RELEASE ",floor_metrics)
	assert(hero.global_position==hero_fixed)
	assert(floor_metrics.peak_mps>3.5 and floor_metrics.final.y<.25 and absf(floor_metrics.up_dot)<.8)
	assert(not carry.can_standing_pickup(id))
	var stable:Transform3D=cup.global_transform
	var saved:=carry.save_state()
	assert(saved.objects.size()==6 and saved.objects[id].dynamic)
	assert(carry.restore_state(saved))
	for i in range(20):
		await physics_frame
		carry.tick_dynamics(1./60.)
	assert(cup.global_position.distance_to(stable.origin)<.015)
	assert(cup.global_basis.get_rotation_quaternion().angle_to(stable.basis.get_rotation_quaternion())<.05)
	assert(carry.get_node(id)==cup and carry.list_ids().size()==6)
	var corrupted:=saved.duplicate(true)
	corrupted.objects[id].position[1]+=1.
	assert(not carry.restore_state(corrupted))
	assert(cup.global_position.distance_to(stable.origin)<.015)
	# Original save rows yaw only remain valid; no dynamic duplicates survive.
	assert(carry.restore_state(before_save))
	await physics_frame
	await physics_frame
	assert(not carry.is_dynamic(id) and carry.get_node(id)==cup and carry.list_ids().size()==6)
	print("ACTUAL_DYNAMIC_CARRY_PASS surfaces=",carry.dynamics.surface_count()," mass=",rb.mass if is_instance_valid(rb) else .38," table+floor+tilted restore+legacy schema")
	world.queue_free()
	await process_frame
	await process_frame
	quit()
