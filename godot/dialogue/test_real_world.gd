extends SceneTree
# Run from exact, fully imported project via --path BASE --script absolute/test_real_world.gd.
# No source changes/asset imports by this standalone test itself.
class Host extends Node3D:
	var hero:=CharacterBody3D.new()
	var camera:=Camera3D.new()
	var prefs={"reduced_motion":false}
	var restore_calls:=0
	var eye_height:=1.68
	func _ready():
		add_child(hero)
		add_child(camera)
		camera.current=true
		var shape:=CapsuleShape3D.new()
		shape.radius=.32
		shape.height=1.70
		var collision:=CollisionShape3D.new()
		collision.shape=shape
		collision.position.y=.87
		hero.add_child(collision)
	func hero_eye()->Vector3:return hero.global_position+Vector3.UP*eye_height
	func update_view():restore_calls+=1

func _initialize():call_deferred("test")
func test():
	var folder:String=get_script().resource_path.get_base_dir()
	var module:=GDScript.new()
	module.source_code=FileAccess.get_file_as_string(folder+"/dialogue_camera.gd")
	assert(module.reload()==OK)
	var host:=Host.new()
	root.add_child(host)
	var world:Node3D=load("res://world.gd").new()
	host.add_child(world)
	await world.assemble(2,false)
	await physics_frame
	await physics_frame
	# Use the actual imported hero calibration where available.
	var controller:Node3D=load("res://assets/characters/hero/Hero.tscn").instantiate()
	host.add_child(controller)
	var eye:Vector3=controller.get_eye_local()
	host.eye_height=eye.y
	assert(host.eye_height>1.3 and host.eye_height<2.)
	var accepted:=0
	for entry in [[Vector3(1,.07,5.55),world.ger],[Vector3(2.75,.07,7.50),world.ger],[Vector3(4.05,.07,5.6),world.ger],[Vector3(2.15,world.surface_height(2.15,-1.1)+.02,-1.1),world.vendor]]:
		host.hero.position=entry[0]
		var npc:Node3D=entry[1]
		var head:Node3D=npc.get_meta("head")
		host.camera.position=host.hero_eye()
		host.camera.look_at(head.global_position)
		var original=host.camera.global_transform
		await physics_frame
		await physics_frame
		var rig:RefCounted=module.new()
		if not rig.begin(host,npc):
			print("SAFE_DECLINE ",entry[0])
			continue
		var npc_before:=npc.global_position
		var hero_before:=host.hero.global_position
		var s:float=rig.side
		for i in range(90):rig.tick(1./60.)
		if not rig.active:
			print("SAFE_RESTORE NPC ",entry[0])
			continue
		var screen_size:=host.camera.get_viewport().get_visible_rect().size
		var npc_face:=host.camera.unproject_position(head.global_position)/screen_size
		assert(not host.camera.is_position_behind(head.global_position))
		assert(npc_face.y<.5 and npc_face.y>.12)
		assert(rig._clear_sphere(host.camera.global_position) and rig._face_clear(host.camera.global_position,head.global_position))
		rig.set_speaker(true)
		for i in range(90):rig.tick(1./60.)
		if not rig.active:
			print("SAFE_RESTORE HERO ",entry[0])
			continue
		assert(rig.side==s)
		var hero_face:=host.camera.unproject_position(host.hero_eye())/screen_size
		assert(hero_face.y<.5 and hero_face.y>.12)
		assert(rig._clear_sphere(host.camera.global_position) and rig._face_clear(host.camera.global_position,host.hero_eye()))
		assert(host.hero.global_position==hero_before and npc.global_position==npc_before)
		rig.end()
		assert(host.camera.global_transform.is_equal_approx(original))
		print("REAL_SCENE_DIALOGUE_PASS ",entry[0]," NPC face=",npc_face," HERO face=",hero_face)
		accepted+=1
	assert(accepted>=3)
	print("REAL_WORLD_PASS ",accepted,"/4")
	quit()
