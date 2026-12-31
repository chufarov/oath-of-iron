extends SceneTree
const World := preload("res://world.gd")
const Movement := preload("res://movement_dynamics.gd")
var failures:=0
var checks:=0

func check(ok:bool,what:String)->void:
	checks+=1
	if not ok:
		failures+=1
		printerr("ENV_FAIL ",what)

func _initialize()->void:
	call_deferred("run")

func ray(world:Node3D,x:float,z:float)->Dictionary:
	var query:=PhysicsRayQueryParameters3D.create(Vector3(x,.45,z),Vector3(x,-1.0,z),1)
	return world.get_world_3d().direct_space_state.intersect_ray(query)

func run()->void:
	var city:=World.new()
	root.add_child(city)
	var started:=Time.get_ticks_msec()
	await city.assemble(1,false)
	print("ENV_ASSEMBLE_MS ",Time.get_ticks_msec()-started)
	for i in range(3):await physics_frame
	check(is_instance_valid(city.quarter_ground),"terrain installed")
	check(is_instance_valid(city.quarter_props),"props installed")
	check(is_instance_valid(city.quarter_green),"vegetation installed")
	var first_area:=city.surface_height(0,0)
	var max_error:=0.
	var min_y:=999.
	var max_y:=-999.
	for z in [-12.0,-10.0,-8.0,-6.0,-4.0,-2.0,0.,1.5]:
		for x in [-2.5,-1.3,0.,1.3,2.5]:
			var hit:=ray(city,x,z)
			check(not hit.is_empty(),"street floor collision %s:%s"%[x,z])
			if not hit.is_empty():
				var y:=float(hit.position.y)
				max_error=maxf(max_error,absf(y-city.surface_height(x,z)))
				min_y=minf(min_y,y);max_y=maxf(max_y,y)
				check(absf(y-city.surface_height(x,z))<.055,"physical surface matches grade")
	check(max_y-min_y>.02 and max_y-min_y<.15,"mild real grade variation")
	check(absf(city.surface_height(0,7.5)+.01)<.015,"inn foundation preserved")
	check(absf(city.surface_height(0,-17)+.01)<.015,"warehouse foundation preserved")
	for row in city.locals:
		for pt in row.route:
			check(absf(pt.y-city.surface_height(pt.x,pt.z)-.02)<.015,"NPC route grounded "+String(row.key))
	var ids:={}
	for row in city.quarter_props.instances:
		ids[row.id]=true
		check(is_instance_valid(row.visual),"authored prop "+String(row.id))
	check(ids.size()>=7,"7 prop types integrated")
	check(city.quarter_green.woody.size()>=8,"trees and shrub count")
	check(city.quarter_green.grass_chunks.size()>=4,"clustered grass, not global mesh")
	city.apply_quality(0)
	city.quarter_props.tick(.5,Vector3(0,1.68,-5))
	for row in city.quarter_props.instances:
		check(row.low,"low setting uses budget visual")
	city.apply_quality(2)
	city.quarter_props.tick(.5,Vector3(0,1.68,-5))
	check(city.quarter_props.instances.size()>=15,"quarter props present")
	# Real CharacterBody3D movement along main road from inn front to market.
	var body:=CharacterBody3D.new()
	var shape:=CapsuleShape3D.new()
	shape.radius=.32;shape.height=1.70
	var c:=CollisionShape3D.new()
	c.shape=shape;c.position.y=.87
	body.add_child(c);root.add_child(body)
	body.position=Vector3(0,.15,1.5);body.collision_mask=3
	var move:=Movement.new()
	move.configure_body(body)
	var grounded:=0
	for i in range(265):
		await physics_frame
		body.velocity=move.step(Vector2(0,-1),0,false,false,body.velocity,body.is_on_floor(),body.get_floor_normal(),1./60.)
		body.move_and_slide()
		move.observe(body.get_real_velocity(),0,1./60.,body.is_on_floor(),body.get_floor_normal())
		if body.is_on_floor():grounded+=1
	check(body.position.z < -10.0,"hero crosses full market street without new obstruction")
	check(grounded>=245,"hero remains grounded over terrain")
	check(absf(body.position.x)<.10,"central route preserved")
	print("ENV_GROUND_RANGE ",min_y,"..",max_y," ray_error=",max_error," grounded_frames=",grounded," final=",body.position)
	print("ENV_RESULT ",checks-failures,"/",checks," props=",city.quarter_props.instances.size()," vegetation=",city.quarter_green.woody.size())
	city.queue_free();body.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)
