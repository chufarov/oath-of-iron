extends SceneTree
# Loaded actual Godot scene and colliders, not a reconstruction.
func _initialize():call_deferred("test")
func test():
	var folder:String=get_script().resource_path.get_base_dir()
	var module:=GDScript.new()
	module.source_code=FileAccess.get_file_as_string(folder+"/navigation.gd")
	assert(module.reload()==OK)
	var world:Node3D=load("res://world.gd").new()
	root.add_child(world)
	await world.assemble(2,false)
	await physics_frame
	await physics_frame
	var nav:RefCounted=module.new()
	nav.setup(world)
	var actors:Dictionary={"ger":world.ger,"vendor":world.vendor,"watch":world.watch,"rup":world.rup}
	for person in world.locals:actors[person.key]=person.actor
	var valid_spots:=0
	var total_spots:=0
	for role in actors:
		var actor:Node3D=actors[role]
		for key in nav.spots_for(role):
			var spot:Dictionary=nav.get_spot(key)
			var pos:Vector3=spot.position
			total_spots+=1
			var path:PackedVector3Array=nav.find_path(actor,pos)
			var stand:bool=nav.can_stand(actor,pos)
			if not stand or path.is_empty():
				print("INVALID SPOT ",key," stand=",stand," route=",path," at=",pos," orig=",actor.position)
			else:
				valid_spots+=1
				print("SPOT ",key," path_nodes=",path.size())
	print("SPOT_TEST ",valid_spots,"/",total_spots)
	var schedule:Dictionary={
		"ger":["ger.supplies","ger.social","ger.meal","ger.rest","ger.work_alt"],"vendor":["vendor.break","vendor.supplies","vendor.meal","vendor.rest"],
		"watch":["watch.patrol","watch.break","watch.meal","watch.rest","watch.patrol_gate"],"rup":["rup.supplies","rup.rest","rup.meal"],
		"porter":["porter.work","porter.supplies","porter.shelter"],"cooper":["cooper.break","shared.inn_shelter_e","cooper.supplies"],
		"baker":["baker.work","shared.inn_shelter_w","baker.supplies"]}
	assert(nav.reserve(actors.cooper,"shared.inn_shelter_w"))
	assert(nav.reserve(actors.baker,"shared.inn_shelter_e"))
	assert(not nav.reserve(actors.baker,"shared.inn_shelter_w"))
	assert(not nav.available(actors.porter,"shared.inn_shelter_e"))
	nav.release(actors.cooper)
	nav.release(actors.baker)
	var reached:=0
	var max_step:=0.
	var physics_steps:=0
	for key in schedule:
		var actor:Node3D=actors[key]
		# Watch only participates here in a separate test scene once visible.
		actor.show()
		for spot in schedule[key]:
			var pos:Vector3=nav.get_spot(spot).position
			assert(nav.reserve(actor,spot))
			var arrived:=false
			var last_reason:=""
			for i in range(2400):
				var before:=actor.global_position
				var sample:Dictionary=nav.advance(actor,pos,1.,1./60.,Vector3.INF,actors.values())
				last_reason=sample.reason
				var step:=Vector2(actor.global_position.x-before.x,actor.global_position.z-before.z).length()
				max_step=maxf(max_step,step)
				assert(step<.018,"Teleport "+str(key))
				physics_steps+=1
				if sample.status=="arrived":
					arrived=true
					break
			if arrived:
				reached+=1
				assert(nav.can_stand(actor,actor.global_position))
				print("ARRIVED ",key," -> ",spot," pos=",actor.global_position)
			else:print("UNREACHED ",key," -> ",spot," pos=",actor.global_position," reason=",last_reason)
			nav.release(actor)
			nav.cancel(actor)
	print("REAL_NAV_RESULTS reached=",reached,"/26 spots=",valid_spots,"/",total_spots," max_step=",max_step," physics_steps=",physics_steps)
	# Test first route of porter independently; original smoke expects >.32m
	# within a 1.26 second run with no player/crowd block.
	var porter:Node3D=actors.porter
	porter.position=Vector3(-3.8,world.surface_height(-3.8,-10.7)+.02,-10.7)
	nav.cancel(porter)
	var origin:=porter.position
	for i in range(76):nav.advance(porter,nav.get_spot("porter.work").position,.93,1./60.,Vector3.INF,[])
	assert(porter.position.distance_to(origin)>.32)
	print("PORTER_START_MOVEMENT ",porter.position.distance_to(origin))
	porter.position=origin
	nav.cancel(porter)
	for i in range(76):nav.advance(porter,nav.get_spot("porter.load").position,.93,1./60.,Vector3.INF,[])
	assert(porter.position.distance_to(origin)>.32)
	print("PORTER_NEAREST_WORK_MOVEMENT ",porter.position.distance_to(origin))
	assert(valid_spots==total_spots)
	assert(reached==26)
	world.queue_free()
	await process_frame
	await process_frame
	print("REAL_NAV_PASS")
	quit()
