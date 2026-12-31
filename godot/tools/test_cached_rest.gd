extends SceneTree
var checks := 0
var failures := 0
func check(ok:bool,label:String):
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
func _initialize():
	call_deferred("run")
func run():
	var paths := ["res://assets/characters/innkeeper/Innkeeper.tscn"]
	for id in ["Ruprecht","Marta","Guard","Porter","Cooper","Agnes"]:
		paths.append("res://assets/characters/citizens/"+id+".tscn")
	for path in paths:
		var sc:=load(path) as PackedScene
		var art:=sc.instantiate() as Node3D
		root.add_child(art)
		art.set_process(false)
		for lod in range(art.get_max_lod()+1):
			if not art.set_lod(lod):check(false,"missing npc LOD");continue
			var sk:=art.get_character_skeleton() as Skeleton3D
			var head_id:=sk.find_bone(&"Head")
			var expected:Vector3=(sk.get_bone_global_rest(head_id).basis.inverse()*Vector3.UP).normalized()
			check(sk.get_bone_count()==57 and art._npc_head_axis==expected,"exact npc head axis "+str(path)+" "+str(lod))
			art.step_npc_pose(.016,&"Idle_Breathing",.32,0.2)
			var expected_pose:Quaternion=(art._npc_head_base*Quaternion(expected,.32)).normalized()
			check(sk.get_bone_pose_rotation(head_id).is_equal_approx(expected_pose),"actual npc sample "+str(path)+" "+str(lod))
		art.free()
		await process_frame
	var hero := (load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	root.add_child(hero)
	hero.set_process(false)
	for lod in range(4):
		if not hero.set_lod(lod):check(false,"missing hero LOD");continue
		var sk:=hero.get_character_skeleton() as Skeleton3D
		var feet=hero.get_grounding_modifier()
		check(feet._init_rig() and sk.get_bone_count()==57,"hero skeleton "+str(lod))
		check(feet._root==sk.find_bone(&"Root"),"exact root id "+str(lod))
		for foot in feet._feet:
			check(foot.ankle_rest_inverse==sk.get_bone_global_rest(foot.ankle).basis.inverse(),"exact ankle basis "+str(lod))
			check(foot.knee_rest_direction==sk.get_bone_global_rest(foot.lower).origin-sk.get_bone_global_rest(foot.upper).origin,"exact knee direction "+str(lod))
		var gaze=hero._gaze
		check(gaze._rest_head_inverse==sk.get_bone_global_rest(gaze.head_id).basis.orthonormalized().inverse(),"exact gaze head basis "+str(lod))
	hero.free()
	await process_frame
	print("CACHE EXACT REST RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
