extends SceneTree
const Profiles=preload("res://physics/material_profiles.gd")
func _initialize():call_deferred("test")
func test():
	var world:=Node3D.new()
	root.add_child(world)
	var floor_body:=StaticBody3D.new()
	var floor_col:=CollisionShape3D.new()
	var floor_box:=BoxShape3D.new()
	floor_box.size=Vector3(10.,.15,10.)
	floor_col.shape=floor_box
	floor_body.add_child(floor_col)
	world.add_child(floor_body)
	floor_body.position.y=-.075
	var neutral:=PhysicsMaterial.new()
	neutral.friction=.5
	neutral.bounce=.0
	neutral.rough=false
	floor_body.physics_material_override=neutral
	var bodies:Dictionary={}
	for i in range(2):
		var key:="oak_tankard" if i==0 else "forged_iron"
		var body:=RigidBody3D.new()
		Profiles.apply_rigid(body,key)
		var c:=CollisionShape3D.new()
		var shape:=BoxShape3D.new()
		shape.size=Vector3(.158,.165,.158)
		c.shape=shape
		body.add_child(c)
		body.freeze=true
		world.add_child(body)
		body.position=Vector3(-1.,.75,-1.2+2.4*i)
		body.freeze=false
		body.linear_velocity=Vector3(1.0,0.,0.)
		bodies[key]=body
	var metrics:Dictionary={}
	for key in bodies:metrics[key]={"mass":bodies[key].mass,"rebound_mps":0.,"peak_down_mps":0.,"travel_m":0.,"settle_s":0.}
	for i in range(360):
		await physics_frame
		var all_sleep:=true
		for key in bodies:
			var body:RigidBody3D=bodies[key]
			var v:=body.linear_velocity
			metrics[key].rebound_mps=maxf(float(metrics[key].rebound_mps),v.y)
			metrics[key].peak_down_mps=maxf(float(metrics[key].peak_down_mps),-v.y)
			metrics[key].travel_m=body.position.x+1.
			if not body.sleeping:metrics[key].settle_s=float(i+1)/60.
			all_sleep=all_sleep and body.sleeping
		if all_sleep and i>40:break
	print("MATERIAL_PROFILE_COMPARISON ",metrics)
	assert(float(metrics.forged_iron.travel_m)>float(metrics.oak_tankard.travel_m))
	print("MATERIAL_PROFILE_PASS")
	quit()
