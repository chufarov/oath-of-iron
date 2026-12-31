extends SceneTree
const Work=preload("res://npc/gerd_work.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	else:print("PASS ",label)
func _initialize():
	call_deferred("run")
func run():
	var actor:=Node3D.new()
	root.add_child(actor)
	var controller:Node3D=(load("res://assets/characters/innkeeper/Innkeeper.tscn") as PackedScene).instantiate()
	actor.add_child(controller)
	controller.set_process(false)
	actor.set_meta("innkeeper_controller",controller)
	var last:=StaticBody3D.new()
	actor.add_child(last)
	var holder:=Work.new()
	check(holder.configure(actor),"configure existing Gerd")
	check(not holder.update() and not holder.is_visible(),"inactive initially")
	holder.set_active(true)
	check(not holder.update(),"idle clip still hides tankard")
	for lod in range(4):
		check(controller.set_lod(lod),"actual Gerd LOD "+str(lod))
		var sk:Skeleton3D=controller.get_character_skeleton()
		check(sk.get_bone_count()==57,"57 bones preserved LOD "+str(lod))
		controller.step_npc_pose(.02,&"Idle_Breathing",0.0,0.2)
		check(not holder.update(),"idle remains hidden LOD "+str(lod))
		controller.step_npc_pose(.02,&"Clean_Mug",0.0,0.2)
		check(not holder.update(),"crossfade does not flash tool LOD "+str(lod))
		for i in range(32):
			controller.step_npc_pose(.02,&"Clean_Mug",0.0,0.2)
			holder.update()
		check(holder.is_visible(),"real authored working grip after blend LOD "+str(lod))
		var one:Node3D=holder._mug
		var left:=sk.find_bone(&"LeftHand")
		var finite:=true
		var exact:=true
		var no_advance:=true
		var stable_visible:=true
		for i in range(32):
			controller.step_npc_pose(2.6333333/32.0,&"Clean_Mug",.1,0.2)
			var before:float=controller.get_current_phase()
			holder.update()
			stable_visible=stable_visible and holder.is_visible()
			no_advance=no_advance and is_equal_approx(before,controller.get_current_phase())
			finite=finite and one.transform.is_finite()
			exact=exact and one.transform.is_equal_approx(sk.get_bone_global_pose(left)*Work.GRIP)
		check(finite and exact,"all 32 poses exact real hand transform LOD "+str(lod))
		check(no_advance,"never advances existing scheduler LOD "+str(lod))
		check(stable_visible,"no prop flicker at clip loop boundary LOD "+str(lod))
		check(one.get_parent()==sk and actor.get_child(-1)==last,"attachment under current rig only LOD "+str(lod))
		var meshes:=one.find_children("*","MeshInstance3D",true,false)
		check(meshes.size()==1 and (meshes[0] as MeshInstance3D).mesh.get_surface_count()>=2,"real textured tankard mesh LOD "+str(lod))
		check((meshes[0] as MeshInstance3D).cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_ON,"held tankard casts normal shadows LOD "+str(lod))
		check(sk.find_children("GerdWorkTankard","Node3D",true,false).size()==1,"only one prop current visual LOD "+str(lod))
		holder.set_active(false)
		check(not holder.is_visible() and not holder.update(),"dialogue focus hides immediately LOD "+str(lod))
		holder.set_active(true)
		# Caller requests work on travel/idle incorrectly: visual still hides.
		controller.step_npc_pose(.04,&"Walk",0.0,0.2)
		check(not holder.update(),"never shows tool while walking LOD "+str(lod))
	holder.reset()
	check(not holder.is_active() and not holder.is_visible(),"cleanup reset")
	await process_frame
	check(controller.get_character_skeleton().find_child("GerdWorkTankard",true,false)==null and actor.get_child(-1)==last,"no orphan prop or changed root collider")
	actor.queue_free()
	await process_frame
	print("GERD_WORK_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
