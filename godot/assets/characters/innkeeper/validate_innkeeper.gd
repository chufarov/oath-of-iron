extends SceneTree
## Run after editor import:
## godot --headless --path <game root> --script res://assets/characters/innkeeper/validate_innkeeper.gd
## Optional --fixture exercises controller behavior but skips final art budget checks.
const BASE := "res://assets/characters/innkeeper/"
const EXPECTED_CLIPS := [
	&"Idle", &"Idle_Breathing", &"Walk", &"Turn_Left", &"Turn_Right", &"Talk",
	&"Clean_Mug", &"Pour_Drink", &"Serve_Drink", &"Sit", &"React"]
const BUDGETS := [Vector2i(60000,90000),Vector2i(30000,40000),Vector2i(12000,18000),Vector2i(4000,6000)]
var failures: Array[String] = []
var fixture := false

func _initialize() -> void:
	fixture = "--fixture" in OS.get_cmdline_user_args()
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures.append(label)

func _run() -> void:
	var scene := load(BASE + "Innkeeper.tscn") as PackedScene
	if scene == null:
		printerr("FAIL Cannot load Innkeeper.tscn")
		quit(1)
		return
	var npc := scene.instantiate() as Node3D
	root.add_child(npc)
	npc.use_distance_lod = false
	await process_frame
	check(npc.get_current_lod() == 0, "LOD0 scene loaded")
	var previous_phase := 0.0
	# Deterministic phase measurement: manual stepping, no wall-clock frames.
	(npc.get_node("AnimationTree") as AnimationTree).callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for lod in range(4):
		if lod > 0:
			previous_phase = npc.get_current_phase()
		var ok: bool = npc.set_lod(lod)
		check(ok, "set_lod(%d)" % lod)
		if not ok: continue
		var art: Node3D = npc.get_node("Visuals").get_child(0)
		var rig := npc.get_character_skeleton() as Skeleton3D
		var player := npc.get_animation_player() as AnimationPlayer
		var tree := npc.get_node("AnimationTree") as AnimationTree
		check(npc.get_node("Visuals").get_child_count() == 1, "LOD%d one active visual root" % lod)
		check(rig != null and player != null and tree.active, "LOD%d skeleton, animation player, active tree" % lod)
		var mapped := npc.get_bound_clips() as Array
		var missing: Array[StringName] = []
		for clip in EXPECTED_CLIPS:
			if not clip in mapped: missing.append(clip)
		check(missing.is_empty(), "LOD%d all 11 clips; missing=%s" % [lod, missing])
		if not fixture:
			var map_ := npc.get_humanoid_bone_map() as BoneMap
			var canonical_missing := []
			for i in range(map_.profile.bone_size):
				var name_ := map_.profile.get_bone_name(i)
				if map_.get_skeleton_bone_name(name_) == &"":
					canonical_missing.append(name_)
			check(canonical_missing.is_empty(), "LOD%d humanoid profile; missing=%s" % [lod, canonical_missing])
			check(rig.find_bone(&"Jaw") >= 0, "LOD%d Jaw bone" % lod)
		var stats := _mesh_stats(art)
		if lod == 0:
			_report_materials(art)
		print("LOD%d: %d triangles, %d surfaces, %d meshes, %d blend shapes, max influences %d, AABB %s" %
			[lod, stats.triangles, stats.surfaces, stats.meshes, stats.blends, stats.max_influences, stats.bounds])
		check(stats.skinned > 0, "LOD%d at least one skinned mesh" % lod)
		check(stats.bad_weights == 0 and stats.max_influences <= 4, "LOD%d max 4 normalized influences" % lod)
		if not fixture:
			check(stats.triangles >= BUDGETS[lod].x and stats.triangles <= BUDGETS[lod].y, "LOD%d requested triangle range" % lod)
			if lod == 0:
				check(stats.blends > 0, "LOD0 facial blend shapes present")
			var bounds := stats.bounds as AABB
			check(absf(bounds.position.y) < 0.065 and absf(bounds.end.y - 1.78) < 0.09, "LOD%d feet at ground and 1.78m scale" % lod)
		if lod > 0:
			check(npc.get_current_clip() == &"Walk" and absf(npc.get_current_phase() - previous_phase) < 0.09, "LOD%d preserves playback phase" % lod)
		for clip in EXPECTED_CLIPS:
			var play_ok: bool = npc.play_clip(clip, true)
			tree.advance(0.0)
			tree.advance(0.1)
			rig.force_update_all_bone_transforms()
			var pose_a := _bone_poses(rig)
			tree.advance(0.27)
			rig.force_update_all_bone_transforms()
			var pose_b := _bone_poses(rig)
			var playback := tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
			check(play_ok and playback.get_current_node() == clip and playback.get_current_play_position() > 0.0, "LOD%d plays %s" % [lod, clip])
			if clip != &"Idle":
				check(_pose_changed(pose_a, pose_b), "LOD%d %s changes actual bone pose" % [lod, clip])
			check(_sample_skin_finite(art, rig), "LOD%d %s sampled skin deformation finite and bounded" % [lod, clip])
		npc.play_clip(&"Idle", true)
		tree.advance(0.0)
		npc.play_clip(&"Talk")
		tree.advance(0.22)
		var travel_playback := tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
		check(travel_playback.get_current_node() == &"Talk", "LOD%d crossfade Idle to Talk" % lod)
		npc.play_clip(&"React", true)
		tree.advance(0.0)
		tree.advance(travel_playback.get_current_length() + 0.02)
		npc._process(0.0)
		tree.advance(0.22)
		check(travel_playback.get_current_node() == &"Idle_Breathing", "LOD%d completed React returns to breathing" % lod)
		npc.play_clip(&"Walk", true)
		tree.advance(0.0)
		tree.advance(0.25)
		previous_phase = npc.get_current_phase()
		# Directly evaluate root and joint transforms for NaN/Inf regressions.
		rig.force_update_all_bone_transforms()
		var valid := true
		for i in range(rig.get_bone_count()):
			if not rig.get_bone_global_pose(i).is_finite():
				valid = false
		check(valid, "LOD%d finite posed joint transforms" % lod)
		await process_frame
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.current = true
	npc.use_distance_lod = true
	camera.global_position = npc.global_position + Vector3(0, 2, 1)
	npc._process(0.5)
	await process_frame
	await process_frame
	check(npc.get_current_lod() == 0, "distance LOD returns near camera to LOD0")
	camera.global_position = npc.global_position + Vector3(0, 0, 60)
	npc._process(0.5)
	await process_frame
	await process_frame
	check(npc.get_current_lod() == 3, "distance LOD distant camera to LOD3")
	camera.global_position = npc.global_position + Vector3(0, 0, 32)
	npc._process(0.5)
	await process_frame
	await process_frame
	check(npc.get_current_lod() == 3, "distance LOD hysteresis avoids boundary thrash")
	npc.use_distance_lod = false
	camera.queue_free()
	npc.queue_free()
	await process_frame
	print("RESULT: %d failures%s" % [failures.size(), " (synthetic fixture only)" if fixture else ""])
	quit(0 if failures.is_empty() else 1)

func _mesh_stats(art: Node3D) -> Dictionary:
	var stats := {"triangles":0, "surfaces":0, "meshes":0, "blends":0, "max_influences":0, "bad_weights":0, "skinned":0, "bounds":AABB()}
	var first := true
	for item in art.find_children("*", "MeshInstance3D", true, false):
		var node := item as MeshInstance3D
		var mesh := node.mesh as ArrayMesh
		if mesh == null: continue
		stats.meshes += 1
		stats.surfaces += mesh.get_surface_count()
		stats.blends += mesh.get_blend_shape_count()
		var relative := art.global_transform.affine_inverse() * node.global_transform
		var local_box := relative * mesh.get_aabb()
		stats.bounds = local_box if first else stats.bounds.merge(local_box)
		first = false
		for s in range(mesh.get_surface_count()):
			if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arrays := mesh.surface_get_arrays(s)
			var vertex_count: int = arrays[Mesh.ARRAY_VERTEX].size()
			var indices = arrays[Mesh.ARRAY_INDEX]
			stats.triangles += (indices.size() if indices != null and indices.size() > 0 else vertex_count) / 3
			var weights = arrays[Mesh.ARRAY_WEIGHTS]
			if weights == null or weights.is_empty(): continue
			stats.skinned += 1
			var stride: int = int(weights.size() / vertex_count)
			if stride < 1:
				stats.bad_weights += 1
				continue
			for i in range(vertex_count):
				var count := 0
				var sum_ := 0.0
				for j in range(stride):
					var val: float = weights[i * stride + j]
					if val > 0.00001: count += 1
					sum_ += val
				stats.max_influences = maxi(stats.max_influences, count)
				if absf(sum_ - 1.0) > 0.012:
					stats.bad_weights += 1
	return stats

func _bone_poses(rig: Skeleton3D) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for i in range(rig.get_bone_count()):
		result.append(rig.get_bone_global_pose(i))
	return result

func _pose_changed(a: Array[Transform3D], b: Array[Transform3D]) -> bool:
	for i in range(a.size()):
		if not a[i].is_equal_approx(b[i]):
			return true
	return false

func _sample_skin_finite(art: Node3D, rig: Skeleton3D) -> bool:
	# Bounded CPU sample of the same weighted transforms used by skinning, not
	# a substitute for visual review. Mesh and skeleton must be in sane units.
	for item in art.find_children("*", "MeshInstance3D", true, false):
		var node := item as MeshInstance3D
		var mesh := node.mesh as ArrayMesh
		var skin := node.skin
		if mesh == null or skin == null: continue
		var matrices: Array[Transform3D] = []
		for i in range(skin.get_bind_count()):
			var name_ := skin.get_bind_name(i)
			var bone := rig.find_bone(name_) if name_ != &"" else skin.get_bind_bone(i)
			if bone < 0 or bone >= rig.get_bone_count(): return false
			matrices.append(rig.get_bone_global_pose(bone) * skin.get_bind_pose(i))
		for s in range(mesh.get_surface_count()):
			var arrays := mesh.surface_get_arrays(s)
			var vertices = arrays[Mesh.ARRAY_VERTEX]
			var bones = arrays[Mesh.ARRAY_BONES]
			var weights = arrays[Mesh.ARRAY_WEIGHTS]
			if vertices == null or vertices.is_empty() or bones == null or weights == null or weights.is_empty():
				continue
			var stride: int = int(weights.size() / vertices.size())
			var step := maxi(1, int(vertices.size() / 400))
			for vi in range(0, vertices.size(), step):
				var source: Vector3 = vertices[vi]
				var posed := Vector3.ZERO
				for j in range(stride):
					var id: int = bones[vi * stride + j]
					var w: float = weights[vi * stride + j]
					if w <= 0.00001: continue
					if id < 0 or id >= matrices.size(): return false
					posed += (matrices[id] * source) * w
				if not posed.is_finite() or posed.length() > 4.0 or (posed-source).length() > 3.0:
					return false
	return true

func _report_materials(art: Node3D) -> void:
	var seen := {}
	for item in art.find_children("*", "MeshInstance3D", true, false):
		var node := item as MeshInstance3D
		if node.mesh == null: continue
		for i in range(node.mesh.get_surface_count()):
			var mat := node.get_active_material(i) as StandardMaterial3D
			if mat == null or seen.has(mat.get_instance_id()): continue
			seen[mat.get_instance_id()] = true
			print("MAT %s albedo=%s normal=%s roughness=%s metallic=%s AO=%s alpha=%d" % [
				mat.resource_name, _texture_description(mat.albedo_texture), _texture_description(mat.normal_texture),
				_texture_description(mat.roughness_texture), _texture_description(mat.metallic_texture),
				_texture_description(mat.ao_texture), mat.transparency])

func _texture_description(tex: Texture2D) -> String:
	return "%dx%d" % [tex.get_width(),tex.get_height()] if tex != null else "scalar/none"
