extends SceneTree
# Loaded actual project, not reconstructed collision fixture.
class Settings extends RefCounted:
	var mouse_x:=.0024
	var mouse_y:=.0024
	var invert_x:=false
	var invert_y:=false
	var fp_fov:=72.
	var tp_fov:=66.
	var distance:=3.2
	var height:=1.55
	var shoulder:=1
	var smoothing:=12.
	var bob:=false
	var shake:=false
	var dynamic_fov:=true
	var auto_correction:=true
	var gamepad_x:=2.2
	var gamepad_y:=1.7
	var deadzone:=.23
	var transition_seconds:=.3
class Host extends Node3D:
	var hero:=CharacterBody3D.new()
	var camera:=Camera3D.new()
	var third:=false
	var yaw:=0.
	var pitch:=0.
	var crouch_amount:=0.
	var hero_controller:Node3D
	var locomotion:RefCounted
	func _ready():
		add_child(hero)
		add_child(camera)
		camera.near=.08
		camera.current=true
		var shape:=CapsuleShape3D.new()
		shape.radius=.32
		shape.height=1.70
		var collision:=CollisionShape3D.new()
		collision.shape=shape
		collision.position.y=.87
		hero.add_child(collision)

func _initialize():call_deferred("test")
func test():
	var folder:String=get_script().resource_path.get_base_dir()
	var module:=GDScript.new()
	module.source_code=FileAccess.get_file_as_string(folder+"/camera_rig.gd")
	assert(module.reload()==OK)
	root.size=Vector2i(1280,720)
	var host:=Host.new()
	root.add_child(host)
	var world:Node3D=load("res://world.gd").new()
	host.add_child(world)
	await world.assemble(2,false)
	await physics_frame
	await physics_frame
	host.hero_controller=load("res://assets/characters/hero/Hero.tscn").instantiate()
	host.add_child(host.hero_controller)
	await process_frame
	var settings:=Settings.new()
	var rig:RefCounted=module.new()
	rig.setup(host,settings)
	var positions: Array[Vector3]=[
		Vector3(0,.07,7.50),Vector3(1,.07,5.55),Vector3(3.95,.07,5.50),
		Vector3(0,.07,2.85),Vector3(2.15,world.surface_height(2.15,-1.1)+.02,-1.1),
		Vector3(0,.055,-17.0),Vector3(-.2,world.surface_height(-.2,-4.)+.025,-4.)]
	var cases:=0
	var clips:=0
	for p in positions:
		host.hero.position=p
		host.hero_controller.position=p
		await physics_frame
		await physics_frame
		for mode in [true,false]:
			host.third=mode
			rig.reset()
			for i in range(24):
				host.yaw=TAU*float(i)/24.
				for pitch in [-1.10,0.,1.10]:
					host.pitch=pitch
					rig.update(0.,true)
					assert(rig._clear_at(host.camera.global_position),"Camera overlap "+str(p))
					assert(host.camera.global_position.distance_to(p)<6.)
					assert(host.hero.position==p)
					if mode and rig.get_collision_distance()<2.8:clips+=1
					if not mode:
						assert(rig.wants_first_person_mask())
						var expected:=Vector3(0,sin(host.pitch),-cos(host.pitch)).rotated(Vector3.UP,host.yaw)
						assert((-host.camera.global_transform.basis.z).dot(expected)>.99999)
					cases+=1
		print("CAMERA_REAL_LOCATION ",p," cases ",cases)
	# Continuous orbit with normal physics and optional render presentation
	# around a wall-constrained position (not just isolated immediate poses).
	host.hero.position=Vector3(3.95,.07,5.50)
	host.hero_controller.position=host.hero.position
	host.third=true
	host.yaw=0.
	host.pitch=0.
	await physics_frame
	await physics_frame
	rig.reset()
	rig.update(0.,true)
	for i in range(120):
		host.yaw=TAU*float(i)/120.
		rig.update(1./60.)
		for j in range(3):
			rig.present(1./144.)
			assert(rig._clear_at(host.camera.global_position))
	print("CAMERA_CONTINUOUS_ORBIT_PASS 120 physics + 360 presentations")
	# Exact smoothing equivalence on a genuinely open street for distance
	# setting step; measure in actual Godot transforms.
	host.hero.position=Vector3(0,world.surface_height(0,-7.)+.035,-7.)
	host.hero_controller.position=host.hero.position
	host.third=true
	host.yaw=0.
	host.pitch=0.
	await physics_frame
	await physics_frame
	var distances:Array[Vector3]=[]
	for fps in [30,60,90,120,144]:
		settings.distance=2.
		rig.reset()
		rig.update(0.,true)
		settings.distance=3.
		for i in range(fps/2):rig.update(1./float(fps))
		distances.append(host.camera.global_position)
	for p in distances:assert(p.distance_to(distances[0])<.001)
	print("CAMERA_REAL_EQUIVALENCE ",distances)
	# Cinematic return request: path is clear or cuts to the physically safe
	# standard view. Every intermediate frame must remain overlap-free.
	host.third=false
	rig.reset()
	rig.update(0.,true)
	var endpoint:=host.camera.global_position
	var cinematic:=Transform3D(Basis.IDENTITY,endpoint+Vector3(1.,.04,0.))
	rig.restore_from(cinematic,48.)
	for i in range(25):
		rig.update(1./60.)
		assert(rig._clear_at(host.camera.global_position))
	assert(host.camera.global_position.distance_to(endpoint)<.03)
	# Deliberately blocked cinematic return segment through solid tavern wall.
	host.hero.position=Vector3(3.95,.07,5.50)
	host.hero_controller.position=host.hero.position
	await physics_frame
	await physics_frame
	rig.reset()
	rig.update(0.,true)
	endpoint=host.camera.global_position
	cinematic=Transform3D(Basis.IDENTITY,Vector3(5.2,1.8,5.5))
	assert(rig._clear_at(cinematic.origin))
	rig.restore_from(cinematic,48.)
	rig.update(1./60.)
	assert(rig._clear_at(host.camera.global_position))
	assert(host.camera.global_position.distance_to(endpoint)<.05)
	print("CAMERA_BLOCKED_CINEMATIC_RETURN_SAFE_CUT")
	print("CAMERA_REAL_WORLD_PASS cases=",cases," constrained_orbits=",clips," screen=",root.get_visible_rect().size)
	host.queue_free()
	await process_frame
	await process_frame
	quit()
