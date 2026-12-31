extends SceneTree
const Move := preload("res://movement_dynamics.gd")
var failures:=0
var checks:=0
func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	else:print("PASS ",label)
func _initialize():
	call_deferred("run")
func run():
	var world:=Node3D.new()
	root.add_child(world)
	var floor_body:=StaticBody3D.new()
	world.add_child(floor_body)
	var floor_shape:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=Vector3(40,1,40)
	floor_shape.shape=shape
	floor_body.add_child(floor_shape)
	floor_body.position.y=-.5
	var body:=CharacterBody3D.new()
	world.add_child(body)
	var capsule:=CollisionShape3D.new()
	capsule.position.y=.87
	var cap:=CapsuleShape3D.new()
	cap.radius=.32
	cap.height=1.70
	capsule.shape=cap
	body.add_child(capsule)
	var hero:Node3D=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	hero.initial_lod=0
	world.add_child(hero)
	hero.bind_movement_body(body)
	hero.set_first_person(false)
	var m:=Move.new()
	m.configure_body(body)
	for hz in [30,60,90,120,144]:
		Engine.physics_ticks_per_second=hz
		var dt:float=1.0/hz
		body.position=Vector3(0,.1,0)
		body.velocity=Vector3.ZERO
		hero.position=body.position
		hero.rotation.y=0.0
		hero.reset_contacts()
		m.reset()
		var solved:=false
		for i in range(hz+int(hz*.25)):
			await physics_frame
			var axes:=Vector2.ZERO if i<int(hz*.25) else Vector2(1,0)
			body.velocity=m.step(axes,0,false,false,body.velocity,body.is_on_floor(),body.get_floor_normal(),dt,false,0.0,true,hero.rotation.y)
			body.move_and_slide()
			var actual:=body.get_real_velocity()
			hero.position=body.position
			hero.rotation.y=m.facing_yaw(hero.rotation.y,0,true,dt,actual,true)
			m.observe(actual,hero.rotation.y,dt,body.is_on_floor(),body.get_floor_normal())
			var measured:=Vector2(m.strafe_speed,m.forward_speed)
			if m.actual_planar_speed>.01 and body.is_on_floor():
				measured*=m.actual_surface_speed/m.actual_planar_speed
			hero.update_motion(measured,dt,false,body.is_on_floor(),m.turn_rate)
			var feet=hero.get_grounding_modifier()
			if feet.solved_count>0:solved=true
		var sk:=hero.get_character_skeleton() as Skeleton3D
		var finite:=true
		for b in range(sk.get_bone_count()):
			finite=finite and sk.get_bone_global_pose(b).is_finite()
		check(body.is_on_floor() and solved,"real body grounded and Foot IK solved "+str(hz))
		check(sk.get_bone_count()==57 and finite,"57 bones finite "+str(hz))
		check(hero.get_current_state()==&"Locomotion" and hero.get_directional_blend().y>3.1 and absf(hero.get_directional_blend().x)<.20,"actual forward locomotion blend "+str(hz))
		check(hero.get_gait_info().dominant==&"Run","authored run dominant "+str(hz))
	Engine.physics_ticks_per_second=60
	world.queue_free()
	await process_frame
	print("EXPLORATION_RIG_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
