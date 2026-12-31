extends SceneTree
const Scene=preload("res://world.gd")
func _initialize()->void:call_deferred("run")
func run()->void:
	var world:=Scene.new();root.add_child(world)
	await world.assemble(2,false)
	await physics_frame
	var checks:Dictionary={}
	var absent:=true
	for path in ["Cottage.glb","Cottage_LOD1.glb","Merchant.glb","Merchant_LOD1.glb"]:
		var cached:=ResourceLoader.has_cached("res://assets/architecture/"+path)
		print("CACHE_PROOF ",path," cached=",cached)
		absent=absent and not cached
	checks["unused_closed_variants_absent"]=absent
	checks["current_rooms_present"]=world.architecture_art.size()==3 and is_instance_valid(world.cottage_room) and is_instance_valid(world.merchant_room) and world.residence_set.valid() and world.landmarks.valid()
	var watch:Node3D=world.watch
	var ctl:Node3D=watch.get_meta("innkeeper_controller",null)
	checks["guard_hidden_manual"]=not watch.visible and is_instance_valid(ctl) and ctl.animation_tree.callback_mode_process==AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	checks["story_can_reveal"]=false
	if is_instance_valid(ctl):
		watch.show()
		ctl.step_npc_pose(1./60.,&"Idle_Breathing",0.,0.,0.)
		checks["story_can_reveal"]=watch.visible and ctl.animation_tree.active and ctl.animation_tree.callback_mode_process==AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var n:=0
	for k in checks:
		if checks[k]:n+=1
		print("PERF_CACHE ",k,"=",checks[k])
	print("PERF_CACHE_RESULT ",n,"/",checks.size())
	world.queue_free();await process_frame
	quit(0 if n==checks.size() else 1)
