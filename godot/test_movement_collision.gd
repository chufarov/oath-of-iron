extends SceneTree
const Movement := preload("res://movement_dynamics.gd")
var failures := 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ",what)

func box(parent: Node3D, size: Vector3, pos: Vector3, rotation_x := 0.0) -> StaticBody3D:
	var b := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size=size
	var c:=CollisionShape3D.new()
	c.shape=shape
	b.add_child(c)
	parent.add_child(b)
	b.position=pos
	b.rotation.x=rotation_x
	return b

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	box(world,Vector3(10,1,10),Vector3(0,-0.5,0))
	box(world,Vector3(10,4,.2),Vector3(0,1.5,-2))
	box(world,Vector3(5,1,12),Vector3(16,-.5,0),deg_to_rad(20))
	var b:=CharacterBody3D.new()
	var shape:=CapsuleShape3D.new()
	shape.radius=.32
	shape.height=1.70
	var c:=CollisionShape3D.new()
	c.shape=shape
	c.position.y=.87
	b.add_child(c)
	world.add_child(b)
	b.position=Vector3(0,.1,0)
	var m:=Movement.new()
	m.configure_body(b)
	var dt := 1.0/60
	for i in range(120):
		await physics_frame
		b.velocity=m.step(Vector2(0,-1),0,false,false,b.velocity,b.is_on_floor(),b.get_floor_normal(),dt)
		b.move_and_slide()
		m.observe(b.get_real_velocity(),0,dt,b.is_on_floor(),b.get_floor_normal())
	check(b.position.z > -1.60 and b.position.z < -1.40,"wall collision position")
	check(m.actual_planar_speed < .01,"wall blocked actual speed")
	check(b.is_on_floor(),"body remains grounded at wall")
	b.position=Vector3(16,0.65,0)
	b.velocity=Vector3.ZERO
	m.reset()
	for i in range(60):
		await physics_frame
		b.velocity=m.step(Vector2.ZERO,0,false,false,b.velocity,b.is_on_floor(),b.get_floor_normal(),dt)
		b.move_and_slide()
	check(b.is_on_floor(),"body lands on slope")
	var reached := b.position
	var mean_slope_speed:=0.0
	for i in range(55):
		await physics_frame
		b.velocity=m.step(Vector2(0,-1),0,false,false,b.velocity,b.is_on_floor(),b.get_floor_normal(),dt)
		b.move_and_slide()
		m.observe(b.get_real_velocity(),0,dt,b.is_on_floor(),b.get_floor_normal())
		if i>=30: mean_slope_speed+=m.actual_surface_speed/25.0
	check(b.is_on_floor(),"body remains on uphill")
	check(b.position.y > reached.y+.20,"body follows slope upward")
	check(absf(mean_slope_speed-Movement.WALK_FORWARD)<.15,"constant surface speed uphill")

	# Real CharacterBody3D movement under five engine physics rates. Camera
	# orbit and input are independent of body yaw; collision remains the
	# only authority for animation velocity. Wall and floor stay unchanged.
	for hz in [30,60,90,120,144]:
		Engine.physics_ticks_per_second=hz
		dt=1.0/hz
		b.position=Vector3(0,.1,1.0)
		b.velocity=Vector3.ZERO
		m.reset()
		var facing:=0.0
		for i in range(hz/4):
			await physics_frame
			b.velocity=m.step(Vector2.ZERO,1.7,false,false,b.velocity,b.is_on_floor(),b.get_floor_normal(),dt,false,0.0,true,facing)
			b.move_and_slide()
			facing=m.facing_yaw(facing,1.7,true,dt,b.get_real_velocity(),true)
		check(b.is_on_floor() and absf(facing)<.0001,"idle orbit with real body "+str(hz))
		for i in range(hz):
			await physics_frame
			b.velocity=m.step(Vector2(1,0),0,false,false,b.velocity,b.is_on_floor(),b.get_floor_normal(),dt,false,0.0,true,facing)
			b.move_and_slide()
			var actual:=b.get_real_velocity()
			facing=m.facing_yaw(facing,0,true,dt,actual,true)
			m.observe(actual,facing,dt,b.is_on_floor(),b.get_floor_normal())
		check(b.position.x>2.0 and b.position.x<3.36 and absf(angle_difference(facing,-PI/2))<.03,"real side travel faces forward gait "+str(hz))
		check(m.forward_speed>3.25 and absf(m.strafe_speed)<.12,"actual signed forward blend "+str(hz))
		# Reset to wall route, run into the existing physical obstacle.
		b.position=Vector3(0,.1,0)
		b.velocity=Vector3.ZERO
		m.reset()
		facing=0.0
		for i in range(int(hz*1.25)):
			await physics_frame
			b.velocity=m.step(Vector2(0,-1),0,false,false,b.velocity,b.is_on_floor(),b.get_floor_normal(),dt,false,0.0,true,facing)
			b.move_and_slide()
			var actual:=b.get_real_velocity()
			facing=m.facing_yaw(facing,0,true,dt,actual,true)
			m.observe(actual,facing,dt,b.is_on_floor(),b.get_floor_normal())
		check(b.position.z > -1.60 and b.position.z < -1.40 and m.actual_planar_speed<.02,"free movement wall block, actual animation idle "+str(hz))
	Engine.physics_ticks_per_second=60
	print("MOVEMENT_COLLISION_TEST: ",failures," failures; uphill mean ",mean_slope_speed," pos=",b.position)
	world.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
