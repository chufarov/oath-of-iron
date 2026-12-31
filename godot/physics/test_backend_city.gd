extends SceneTree
# Diagnostic, no final asset or gameplay data. Every backend gets identical
# existing city, colliders, capsule and deterministic synthetic body load.
const World=preload("res://world.gd")
const Move=preload("res://movement_dynamics.gd")
func _initialize():call_deferred("run")
func percentile(values:Array[float],p:float)->float:
	var sorted:=values.duplicate()
	sorted.sort()
	return sorted[clampi(ceili(float(sorted.size())*p)-1,0,sorted.size()-1)]
func run():
	var world:=World.new()
	root.add_child(world)
	await world.assemble(1,false)
	await physics_frame
	var bodies:=0;var shapes:Dictionary={};var layers:Dictionary={}
	for n in world.find_children("*","CollisionObject3D",true,false):
		bodies+=1
		var b:=n as CollisionObject3D
		layers[str(b.collision_layer)]=int(layers.get(str(b.collision_layer),0))+1
	for n in world.find_children("*","CollisionShape3D",true,false):
		var c:=n as CollisionShape3D
		if c.shape!=null:
			var kind:=c.shape.get_class()
			shapes[kind]=int(shapes.get(kind,0))+1
	print("CITY_PHYSICS ",ProjectSettings.get_setting("physics/3d/physics_engine")," bodies=",bodies," layers=",layers," shapes=",shapes," ticks=",Engine.physics_ticks_per_second)
	var rng:=RandomNumberGenerator.new()
	rng.seed=1234
	var collider:=BoxShape3D.new();collider.size=Vector3(.20,.20,.20)
	var mat:=PhysicsMaterial.new();mat.friction=.58;mat.bounce=.08
	for count in [0,24,96,192]:
		var holder:=Node3D.new();world.add_child(holder)
		var samples:Array[float]=[]
		var times:Array[float]=[]
		var peak_active:=0;var peak_pairs:=0;var peak_ram:=0.
		var actual_peak_awake:=0;var escaped:=0;var initial_y:Dictionary={};var moved:=0
		# City courtyard; no topology change, deterministic low-energy drop.
		for i in range(count):
			var body:=RigidBody3D.new()
			body.mass=.5+float(i%7)*.15
			body.collision_layer=8;body.collision_mask=9
			body.physics_material_override=mat
			body.continuous_cd=true
			var col:=CollisionShape3D.new();col.shape=collider
			body.add_child(col);holder.add_child(body)
			body.position=Vector3(-3.2+float(i%16)*.42,1.10+float(i/16)*.22,-9.6+float((i/16)%4)*.43)
			initial_y[body.get_instance_id()]=body.position.y
			body.angular_velocity=Vector3(rng.randf_range(-1.,1.),rng.randf_range(-1.,1.),rng.randf_range(-1.,1.))
		var last:=Time.get_ticks_usec()
		for i in range(270):
			await physics_frame
			var now:=Time.get_ticks_usec()
			if i>=60:
				samples.append(float(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))*1000.)
				times.append(float(now-last)/1000.)
			last=now
			var direct_awake:=0
			for body in holder.get_children():
				if not body.sleeping:direct_awake+=1
			actual_peak_awake=maxi(actual_peak_awake,direct_awake)
			peak_active=maxi(peak_active,int(PhysicsServer3D.get_process_info(PhysicsServer3D.INFO_ACTIVE_OBJECTS)))
			peak_pairs=maxi(peak_pairs,int(PhysicsServer3D.get_process_info(PhysicsServer3D.INFO_COLLISION_PAIRS)))
			peak_ram=maxf(peak_ram,float(Performance.get_monitor(Performance.MEMORY_STATIC))/1048576.)
		for body in holder.get_children():
			if not body.global_position.is_finite() or body.global_position.y<-.3:escaped+=1
			if absf(body.position.y-float(initial_y[body.get_instance_id()]))>.08:moved+=1
		var awake_end:int=PhysicsServer3D.get_process_info(PhysicsServer3D.INFO_ACTIVE_OBJECTS)
		var actual_end_awake:=0
		for body in holder.get_children():
			if not body.sleeping:actual_end_awake+=1
		print("CITY_LOAD ",count," physics_ms=",snappedf(samples.reduce(func(a,b):return a+b,0.)/float(samples.size()),.001)," p95=",snappedf(percentile(samples,.95),.001)," frame_wall_p95=",snappedf(percentile(times,.95),.001)," direct_peak_awake=",actual_peak_awake," direct_end_awake=",actual_end_awake," moved=",moved," server_peak_active=",peak_active," server_end_active=",awake_end," pairs=",peak_pairs," RAM_engine_MiB=",snappedf(peak_ram,.01)," escaped=",escaped)
		holder.queue_free();await process_frame
	world.queue_free()
	await process_frame
	quit(0)
