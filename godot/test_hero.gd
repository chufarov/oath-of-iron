extends SceneTree
## Strict model/controller check after headless editor import. --fixture checks
## behavior only using synthetic test GLBs in a separate project.
const HERO_SCENE := preload("res://assets/characters/hero/Hero.tscn")
const HERO_PATH := "res://assets/characters/hero/"
const CLIPS := [&"Idle",&"Walk",&"Run",&"Sprint",&"Crouch",&"Crouch_Walk",&"Turn_Left",&"Turn_Right",&"Stop",&"Combat_Idle",&"Attack",&"Block",&"Dodge",&"Interact",&"Talk",&"Draw",&"Sheathe",&"Slow_Walk",&"Fast_Walk",&"Walk_Back",&"Strafe_Left",&"Strafe_Right",&"Crouch_Back",&"Crouch_Strafe_Left",&"Crouch_Strafe_Right",&"Start_Walk",&"Stop_Walk"]
var failures: Array[String] = []
var count := 0
var fixture:=false

func _initialize()->void:
	fixture="--fixture" in OS.get_cmdline_user_args()
	_run.call_deferred()

func check(ok:bool,label:String)->void:
	count+=1
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures.append(label)

func _run()->void:
	var art:=HERO_SCENE.instantiate() as Node3D
	root.add_child(art)
	await process_frame
	if art.get_current_lod()<0:
		check(false,"hero LOD0")
		quit(1)
		return
	var tree:=art.get_node("AnimationTree") as AnimationTree
	tree.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var prior:=0.0
	var levels:=4 if ResourceLoader.exists(HERO_PATH+"Hero_LOD3.glb","PackedScene") else 3
	for lod in range(levels):
		var ok:bool=art.set_lod(lod)
		check(ok,"LOD%d loaded"%lod)
		if not ok:continue
		check(art.get_node("Visuals").get_child_count()==1,"LOD%d single visual rig"%lod)
		var rig:=art.get_character_skeleton() as Skeleton3D
		var player:=art.get_animation_player() as AnimationPlayer
		check(rig!=null and player!=null and tree.active,"LOD%d active skeleton, player, tree"%lod)
		var map_:=art.get_humanoid_bone_map() as BoneMap
		var missing:=[]
		for i in range(map_.profile.bone_size):
			var bone:=map_.profile.get_bone_name(i)
			if map_.get_skeleton_bone_name(bone)==&"":missing.append(bone)
		if not fixture:
			check(missing.is_empty(),"LOD%d humanoid profile missing %s"%[lod,missing])
		var available: Array=art.get_bound_clips()
		check(available.size()==CLIPS.size(),"LOD%d all %d animation states"%[lod,CLIPS.size()])
		var head_count:=0
		var body_count:=0
		art.set_first_person(true)
		for node in art.get_mesh_slots().values():
			var mi:=node as MeshInstance3D
			if mi.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:head_count+=1
			elif mi.visible:body_count+=1
		check(head_count>0 and body_count>0,"LOD%d first-person: cranial shadow-only, visible torso/arms"%lod)
		check(head_count==art.get_head_part_count(),"LOD%d independent head mesh classification"%lod)
		art.set_first_person(false)
		var shadow_only:=0
		for node in art.get_mesh_slots().values():
			if node.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:shadow_only+=1
		check(shadow_only==0,"LOD%d third-person restores cranial render"%lod)
		check(art.get_eye_local().y>1.5 and art.get_eye_local().y<1.8,"LOD%d stable eye anchor"%lod)
		if not fixture:
			var slots:Dictionary=art.get_mesh_slots()
			var has_outfits:=slots.has(&"LinenShirt") and slots.has(&"Gambeson")
			check(has_outfits,"LOD%d separate linen shirt and gambeson slots"%lod)
			if has_outfits:
				check(slots[&"Gambeson"].visible and not slots[&"LinenShirt"].visible,"LOD%d default gambeson, linen hidden"%lod)
				check(art.set_outfit(&"LinenShirt") and slots[&"LinenShirt"].visible and not slots[&"Gambeson"].visible,"LOD%d outfit swap is mutually exclusive"%lod)
				art.set_outfit(&"Gambeson")
			if slots.has(&"Gloves") and slots.has(&"BareHands"):
				check(not slots[&"Gloves"].visible and slots[&"BareHands"].visible and slots[&"NaturalFingernails"].visible,"LOD%d naked hands default"%lod)
				check(art.set_gloves(true) and slots[&"Gloves"].visible and not slots[&"BareHands"].visible and not slots[&"NaturalFingernails"].visible,"LOD%d equipment glove coverage"%lod)
				check(art.set_gloves(false) and not slots[&"Gloves"].visible and slots[&"BareHands"].visible and slots[&"NaturalFingernails"].visible,"LOD%d remove gloves restores skin and nails"%lod)
			if slots.has(&"CollarSkin"):
				check(not slots[&"CollarSkin"].visible,"LOD%d closed collar skin coverage"%lod)
				art.set_outfit(&"LinenShirt")
				check(slots[&"CollarSkin"].visible,"LOD%d open collar skin coverage restored"%lod)
				art.set_outfit(&"Gambeson")
		var stats:=_stats(art)
		print("HERO LOD%d: %d tris, %d surfaces, %d max influences, %d blend shapes, %d meshes, bounds=%s" %
			[lod,stats.tris,stats.surfaces,stats.max_influences,stats.blends,stats.meshes,stats.bounds])
		check(stats.skinned>0 and stats.bad==0 and stats.max_influences<=4,"LOD%d normalized skin <=4 influences"%lod)
		if not fixture:
			var bounds:=stats.bounds as AABB
			check(absf(bounds.position.y)<.09 and absf(bounds.end.y-1.83)<.10,"LOD%d 1.83m floor origin"%lod)
			if lod==0:
				var bind:=_bind_height(art)
				print("HERO_BIND_HEIGHT crown_y=",bind.x," sole_y=",bind.y," dressed_height=",bind.x-bind.y)
				check(absf(bind.x-1.83)<.025 and absf(bind.y)<.06,"LOD0 anatomical crown ~1.83m, foot origin near ground")
				check(stats.blends>=18 and art.get_expression_names().size()>=18,"LOD0 18 named facial expressions")
				if not art.get_expression_names().is_empty():
					var expression:StringName=art.get_expression_names()[0]
					check(art.set_expression(expression,.3),"LOD0 manual facial blend shape control")
					art.clear_expression(expression)
				var slots:Dictionary=art.get_mesh_slots()
				if slots.has(&"UpperEyelashes") and slots.has(&"LowerWetline") and slots.has(&"NaturalFingernails"):
					check(art.set_expression(&"BlinkLeft",1.0),"Hero2 upper lash and wetline shape control")
					var all_closed:=true
					for mesh_slot in [&"HeadSkin",&"UpperEyelashes",&"LowerWetline"]:
						var mi:=slots[mesh_slot] as MeshInstance3D
						var shape_i:=mi.find_blend_shape_by_name(&"BlinkLeft")
						all_closed=all_closed and shape_i>=0 and absf(mi.get_blend_shape_value(shape_i)-1.0)<.01
					check(all_closed,"Hero2 blink mirrored to skin, lashes and lower eyelid")
					art.clear_expression(&"BlinkLeft")
					var gaze:SkeletonModifier3D=art._gaze
					check(is_instance_valid(gaze) and gaze.active,"Hero2 third-person gaze modifier active")
					art.set_first_person(true)
					check(is_instance_valid(gaze) and not gaze.active,"Hero2 first-person skips invisible eye computation")
					art.set_first_person(false)
					art.play_clip(&"Idle",true)
					tree.advance(0.0)
					tree.advance(.5)
					rig.force_update_all_bone_transforms()
					var max_knee:=0.0
					var min_knee:=180.0
					for side in ["Left","Right"]:
						var up:=rig.find_bone(side+"UpperLeg")
						var lo:=rig.find_bone(side+"LowerLeg")
						var foot:=rig.find_bone(side+"Foot")
						var thigh:Vector3=rig.get_bone_global_pose(up).origin-rig.get_bone_global_pose(lo).origin
						var shin:Vector3=rig.get_bone_global_pose(foot).origin-rig.get_bone_global_pose(lo).origin
						var knee:=180.0-rad_to_deg(thigh.angle_to(shin))
						max_knee=maxf(max_knee,knee)
						min_knee=minf(min_knee,knee)
					print("HERO2_IDLE_KNEE ",min_knee,"..",max_knee)
					check(min_knee>2.0 and max_knee<15.0,"Hero2 balanced idle knees, no excessive bend or hyperextension")
					# Auto blink through same cached channels, not a second face rig.
					art._tick_face(3.0)
					art._tick_face(.10)
					var h:=slots[&"HeadSkin"] as MeshInstance3D
					check(h.get_blend_shape_value(h.find_blend_shape_by_name(&"BlinkLeft"))>.6,"Hero2 procedural blink closes eyes")

			if lod>0:check(stats.tris<prior*.85,"LOD%d simplifies triangles by >15%%"%lod)
		prior=float(stats.tris)
		for clip in CLIPS:
			var started:bool=art.play_clip(clip,true)
			tree.advance(0.0)
			tree.advance(.10)
			rig.force_update_all_bone_transforms()
			var first:=_poses(rig)
			tree.advance(.23)
			rig.force_update_all_bone_transforms()
			var second:=_poses(rig)
			var playback:=tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
			check(started and playback.get_current_node()==clip and playback.get_current_play_position()>0.0,"LOD%d plays %s"%[lod,clip])
			var finite:=true
			var moved:=false
			for i in range(first.size()):
				finite=finite and first[i].is_finite() and second[i].is_finite()
				moved=moved or not first[i].is_equal_approx(second[i])
			check(finite and (moved or clip in [&"Idle",&"Crouch",&"Combat_Idle",&"Block"]),"LOD%d %s finite pose with expected movement"%[lod,clip])
			check(_sample_skin(art,rig),"LOD%d %s sampled skin deformation finite and bounded"%[lod,clip])
		art.clear_action()
		for value in [0.0,1.55,3.35,4.65]:
			art.update_locomotion(value,.8)
			tree.advance(.2)
			check(art.get_current_state()==&"Locomotion" and absf(art.get_speed_blend()-value)<.035,"LOD%d locomotion blend %.2f m/s"%[lod,value])
		var phase_library := player.get_animation_library(&"phase")
		check(phase_library!=null and phase_library.get_animation_list().size()==12,"LOD%d 12 phase-synchronised gait clips"%lod)
		if phase_library!=null:
			var lengths_ok:=true
			for c in phase_library.get_animation_list():
				lengths_ok=lengths_ok and is_equal_approx(phase_library.get_animation(c).length,1.0)
			check(lengths_ok,"LOD%d same normalised gait phase"%lod)
		for vec in [Vector2(0,-.95),Vector2(.95,0),Vector2(-.95,0),Vector2(.55,1.5)]:
			art.update_motion(vec,.8,false,false)
			tree.advance(.2)
			var info:Dictionary=art.get_gait_info()
			var expect:Vector2=info.direction
			check(art.get_current_state()==&"Locomotion" and (art.get_directional_blend() as Vector2).distance_to(vec)<.04 and expect.dot(vec)>.0,"LOD%d directional blend %s"%[lod,vec])
		art.update_locomotion(.9,.8,true)
		tree.advance(.25)
		check(art.get_current_state()==&"CrouchLocomotion","LOD%d crouch blend supported"%lod)
		art.update_locomotion(0.0,.8,false)
		tree.advance(.25)
		art.play_clip(&"Interact",true)
		tree.advance(0.0)
		var playback:=tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
		tree.advance(playback.get_current_length()+.05)
		art._process(0.0)
		tree.advance(.2)
		check(art.get_current_state()==&"Locomotion","LOD%d interaction one-shot returns to locomotion"%lod)
		art.update_locomotion(3.35,.8,false)
		tree.advance(.2)
		art.update_locomotion(0.0,.2,false)
		tree.advance(.2)
		check(art.get_current_state()==&"Stop","LOD%d actual speed drop triggers Stop"%lod)
		art.clear_action()
		tree.advance(.2)
		art.update_view_turn(.5,.016)
		tree.advance(.2)
		check(art.get_current_state()==&"Turn_Left","LOD%d idle yaw triggers Turn_Left"%lod)
		art.clear_action()
		tree.advance(.2)
	art.queue_free()
	await process_frame
	print("HERO_RESULT %d/%d PASS%s"%[count-failures.size(),count," (synthetic fixture only)" if fixture else ""])
	quit(0 if failures.is_empty() else 1)

func _poses(rig:Skeleton3D)->Array[Transform3D]:
	var result:Array[Transform3D]=[]
	for i in range(rig.get_bone_count()):result.append(rig.get_bone_global_pose(i))
	return result

func _stats(art:Node3D)->Dictionary:
	var out:={"tris":0,"surfaces":0,"meshes":0,"blends":0,"max_influences":0,"bad":0,"skinned":0,"bounds":AABB()}
	var first:=true
	for item in art.get_mesh_slots().values():
		var node:=item as MeshInstance3D
		var mesh:=node.mesh as ArrayMesh
		if mesh==null:continue
		out.meshes+=1
		out.surfaces+=mesh.get_surface_count()
		out.blends+=mesh.get_blend_shape_count()
		var box:=(art.global_transform.affine_inverse()*node.global_transform)*mesh.get_aabb()
		out.bounds=box if first else out.bounds.merge(box)
		first=false
		for s in range(mesh.get_surface_count()):
			if mesh.surface_get_primitive_type(s)!=Mesh.PRIMITIVE_TRIANGLES:continue
			var arrays:=mesh.surface_get_arrays(s)
			var vc:int=arrays[Mesh.ARRAY_VERTEX].size()
			var ind=arrays[Mesh.ARRAY_INDEX]
			out.tris+=(ind.size() if ind!=null and ind.size()>0 else vc)/3
			var weights=arrays[Mesh.ARRAY_WEIGHTS]
			if weights==null or weights.is_empty():continue
			out.skinned+=1
			var stride:=int(weights.size()/vc)
			for vi in range(vc):
				var count_:=0
				var sum_:=0.0
				for j in range(stride):
					var w:float=weights[vi*stride+j]
					if w>0.00001:count_+=1
					sum_+=w
				out.max_influences=maxi(out.max_influences,count_)
				if absf(sum_-1.0)>.012:out.bad+=1
	return out

func _sample_skin(art:Node3D,rig:Skeleton3D)->bool:
	# Bounded CPU sampling of the same weighted transforms as skinning.
	# Numerical test complements, not replaces, visual deformation review.
	for item in art.get_mesh_slots().values():
		var node:=item as MeshInstance3D
		var mesh:=node.mesh as ArrayMesh
		var skin:=node.skin
		if mesh==null or skin==null:continue
		var matrices:Array[Transform3D]=[]
		for i in range(skin.get_bind_count()):
			var name_:=skin.get_bind_name(i)
			var bone:=rig.find_bone(name_) if name_!=&"" else skin.get_bind_bone(i)
			if bone<0 or bone>=rig.get_bone_count():return false
			matrices.append(rig.get_bone_global_pose(bone)*skin.get_bind_pose(i))
		for s in range(mesh.get_surface_count()):
			var arrays:=mesh.surface_get_arrays(s)
			var vertices=arrays[Mesh.ARRAY_VERTEX]
			var bones=arrays[Mesh.ARRAY_BONES]
			var weights=arrays[Mesh.ARRAY_WEIGHTS]
			if vertices==null or vertices.is_empty() or bones==null or weights==null or weights.is_empty():continue
			var stride:=int(weights.size()/vertices.size())
			var step:=maxi(1,int(vertices.size()/220))
			for vi in range(0,vertices.size(),step):
				var source:Vector3=vertices[vi]
				var posed:=Vector3.ZERO
				for j in range(stride):
					var w:float=weights[vi*stride+j]
					if w<=0.00001:continue
					var id:int=bones[vi*stride+j]
					if id<0 or id>=matrices.size():return false
					posed+=(matrices[id]*source)*w
				if not posed.is_finite() or posed.length()>4.5 or (posed-source).length()>3.5:return false
	return true

func _bind_height(art:Node3D)->Vector2:
	var slots:Dictionary=art.get_mesh_slots()
	if not slots.has(&"HeadSkin") or not slots.has(&"Boots"):return Vector2(-1,1)
	var crown:=-INF
	var sole:=INF
	for key in [&"HeadSkin",&"Boots"]:
		var node:=slots[key] as MeshInstance3D
		var transform_:=art.global_transform.affine_inverse()*node.global_transform
		for surface in range(node.mesh.get_surface_count()):
			var vertices=node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			for vertex in vertices:
				var y:float=(transform_*vertex).y
				if key==&"HeadSkin":crown=maxf(crown,y)
				else:sole=minf(sole,y)
	return Vector2(crown,sole)
