extends SceneTree
const World=preload("res://world.gd")
const Move=preload("res://movement_dynamics.gd")
const Surfaces=preload("res://physics/surface_physics.gd")
const Contacts=preload("res://physics/contact_monitor.gd")
const Perception=preload("res://npc/perception_memory.gd")
var checks:=0
var failed:=0
func check(ok:bool,label:String):
	checks+=1
	if not ok:failed+=1;printerr("FAIL surface/contact ",label)
func _initialize():call_deferred("run")
func run():
	var stone:=Surfaces.profile(&"exterior",Vector3(0,0,-6),0.)
	var mud:=Surfaces.profile(&"exterior",Vector3(-6,0,-5),1.)
	check(stone.material=="stone" and is_equal_approx(stone.traction,1.),"dry actual street")
	check(mud.traction<.9 and mud.traction>=.74,"rainy edge reduced traction")
	check(Surfaces.profile(&"tavern",Vector3.ZERO,1.).traction==1.,"roof protects wooden floor")
	var dry:=Move.new();var wet:=Move.new();wet.surface_traction=mud.traction
	var v:=Vector3.ZERO;var u:=Vector3.ZERO
	for i in range(8):
		v=dry.step(Vector2(0,-1),0.,false,false,v,true,Vector3.UP,1./60.)
		u=wet.step(Vector2(0,-1),0.,false,false,u,true,Vector3.UP,1./60.)
	check(u.z<0. and absf(u.z)<absf(v.z),"responsive yet lower acceleration")
	for i in range(180):
		v=dry.step(Vector2(0,-1),0.,false,false,v,true,Vector3.UP,1./60.)
		u=wet.step(Vector2(0,-1),0.,false,false,u,true,Vector3.UP,1./60.)
	check(absf(u.z-v.z)<.001 and absf(v.z+Move.WALK_FORWARD)<.001,"unchanged maximum speed")
	var dry_stop:=dry.step(Vector2.ZERO,0.,false,false,v,true,Vector3.UP,1./60.)
	var wet_stop:=wet.step(Vector2.ZERO,0.,false,false,u,true,Vector3.UP,1./60.)
	check(absf(wet_stop.z)>absf(dry_stop.z),"wet braking slightly longer")
	var world:=World.new();root.add_child(world)
	await world.assemble(1,false)
	await physics_frame
	var surface:=Surfaces.new()
	for i in range(60):surface.tick(world,Vector3(0,.01,-6.),0.,1./60.)
	check(surface.material=="stone" and surface.traction>.99,"city pavement sampled")
	for i in range(60):surface.tick(world,Vector3(-6,.01,-5.),1.,1./60.)
	check(surface.traction<.9 and surface.traction>=.74,"city edge sampled")
	for i in range(60):surface.tick(world,Vector3(0,.055,7.),1.,1./60.)
	check(surface.material=="wood" and surface.traction>.99,"real inn floor sampled")
	var player:=CharacterBody3D.new();world.add_child(player)
	player.collision_mask=3
	var cap:=CapsuleShape3D.new();cap.radius=.32;cap.height=1.70
	var col:=CollisionShape3D.new();col.shape=cap;col.position.y=.87;player.add_child(col)
	var target:Node3D=world.life.actors["porter"]
	var end:=target.global_position
	var begin:=end+Vector3(0,0,1.30)
	# Search an actual open approach direction; don't move the real resident.
	for i in range(8):
		var angle:=TAU*float(i)/8.
		var p:=end+Vector3(cos(angle)*1.30,0.,sin(angle)*1.30)
		var ray:=PhysicsRayQueryParameters3D.create(p+Vector3.UP,end+Vector3.UP,1,[player.get_rid()])
		if world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():begin=p;break
	player.global_position=begin
	var dir:=(end-begin).normalized()
	var contact:=Contacts.new()
	var old_trust:=Perception.relationship(world.life.states["porter"],"player")
	var old_other:int=world.life.states["cooper"].memory.size() if world.life.states["cooper"].has("memory") else 0
	var last:Dictionary={}
	var peak:=0.
	var rig:Skeleton3D=target.get_meta("rig")
	var count_before:=rig.get_bone_count()
	for i in range(80):
		await physics_frame
		var forward:=dir*3.2+Vector3.DOWN*.3
		player.velocity=forward
		player.move_and_slide()
		var result:=contact.update(1./60.,player,forward,world)
		if not result.is_empty():last=result
		for mod in contact.body_impact.active.values():
			if is_instance_valid(mod):peak=maxf(peak,float(mod.peak))
	check(not last.is_empty() and last.get("npc_id","")=="porter","actual nearest NPC collider")
	check(contact.events==1,"continuous wall-of-body contact debounced")
	check(float(last.get("speed",0.))>2.65 and float(last.get("impulse_estimate",0.))>50.,"mass-adjusted physical contact estimate")
	check(Perception.relationship(world.life.states["porter"],"player")<old_trust,"only strong contact affects trust")
	check((world.life.states["cooper"].memory.size() if world.life.states["cooper"].has("memory") else 0)==old_other,"no global NPC omniscience")
	check(player.global_position.distance_to(end)>.45,"actual physical body cannot overlap center")
	check(peak>.005 and peak<=Contacts.Impact.MAX_ANGLE+.0001,"real 57-bone spine modifier reacts")
	check(rig.get_bone_count()==count_before,"no skeleton changes")
	for i in range(120):
		await physics_frame
		contact.body_impact.prune()
	check(contact.body_impact.active.is_empty(),"event-driven spring settles and releases")
	print("IMPACT_PEAK_RADIANS ",peak)
	print("SURFACE_CONTACT_RESULT ",checks-failed,"/",checks," last=",last)
	world.queue_free();await process_frame
	quit(0 if failed==0 else 1)
