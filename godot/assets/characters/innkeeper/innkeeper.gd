extends Node3D
## Reusable humanoid GLB controller. No renderer-specific external shaders.
## Default resource paths preserve Gerd; supply per-character paths before ready.
## Explicit LOD0..3 swaps are deferred and preserve clip phase. Distance LOD is
## optional because world integrations may hold live bone references.
signal visual_changed(lod: int, skeleton: Skeleton3D)
signal animation_changed(clip: StringName)

const CLIPS: Array[StringName] = [
	&"Idle", &"Idle_Breathing", &"Walk", &"Turn_Left", &"Turn_Right", &"Talk",
	&"Clean_Mug", &"Pour_Drink", &"Serve_Drink", &"Sit", &"React"]
const REQUIRED_CLIPS: Array[StringName] = [&"Idle_Breathing", &"Walk", &"Talk"]
const LOOP_CLIPS: Array[StringName] = [&"Idle", &"Idle_Breathing", &"Walk", &"Talk", &"Clean_Mug", &"Sit"]
const ONE_SHOT_CLIPS: Array[StringName] = [&"Turn_Left", &"Turn_Right", &"Pour_Drink", &"Serve_Drink", &"React"]
const LOD_PATHS: Array[String] = [
	"res://assets/characters/innkeeper/Innkeeper.glb",
	"res://assets/characters/innkeeper/Innkeeper_LOD1.glb",
	"res://assets/characters/innkeeper/Innkeeper_LOD2.glb",
	"res://assets/characters/innkeeper/Innkeeper_LOD3.glb"]

@export var lod0_scene: PackedScene
## Replace the entire list for other characters; never falls back to Gerd paths.
@export var lod_paths: Array[String] = LOD_PATHS.duplicate()
## Nominal speed of this asset's Walk clip, metres per second. Zero preserves
## authored playback rate, as before; positive enables cadence correction.
@export_range(0.0, 3.0, 0.01) var authored_walk_speed := 0.0
@export_range(0, 3) var minimum_lod := 0
@export_range(0, 3) var initial_lod := 0
@export var use_distance_lod := false
@export var lod_distances := Vector3(8.0, 17.0, 32.0)
@export_range(0.0, 6.0, 0.1) var lod_hysteresis := 1.5
@export_range(0.0, 1.0, 0.01) var skin_scattering := 0.13
@export_range(0.0, 1.0, 0.01) var crossfade_seconds := 0.16
@export var initial_clip: StringName = &"Idle_Breathing"
@onready var visuals: Node3D = $Visuals
@onready var animation_tree: AnimationTree = $AnimationTree

var _art: Node3D
var _skeleton: Skeleton3D
var _player: AnimationPlayer
var _playback: AnimationNodeStateMachinePlayback
var _machine: AnimationNodeStateMachine
var _aliases: Dictionary = {}
var _lod := -1
var _lod_requested := -1
var _lod_timer := 0.0
var _missing_lods: Dictionary = {}
var _clip: StringName = &""
var _pending_one_shot := false
var _skin_materials: Array[StandardMaterial3D] = []
var _expressions: Dictionary = {}
var _hidden_slots: Dictionary = {}
# Presentation scheduler is opt-in. Tool previews and imported scene tests keep
# normal automatic AnimationTree processing until first gameplay NPC sample.
var _npc_manual := false
var _npc_look_applied := false
var _npc_head_id := -1
# Rest axis belongs to this imported LOD skeleton and never changes during posed playback.
var _npc_head_axis := Vector3.UP
var _npc_head_base := Quaternion.IDENTITY
# Imported animation and graph data are immutable after construction. The
# AnimationTree owns its own playback parameters, phases, transitions and IK.
# Weak refs never pin an unused LOD or animation library in the world cache.
static var _shared_libraries: Dictionary = {}
static var _shared_graphs: Dictionary = {}

static func _weak_cached(cache:Dictionary,key:String)->Resource:
	if not cache.has(key):return null
	var resource:Resource=(cache[key] as WeakRef).get_ref() as Resource
	if resource==null:cache.erase(key)
	return resource

static func _remember(cache:Dictionary,key:String,resource:Resource)->void:
	# Bound dead metadata without retaining resources or per-instance state.
	if cache.size()>=64:
		for k in cache.keys():
			if (cache[k] as WeakRef).get_ref()==null:cache.erase(k)
	if cache.size()<64:cache[key]=weakref(resource)

func _ready() -> void:
	if not set_lod(clampi(initial_lod, 0, get_max_lod())):
		push_error("%s: failed to instantiate initial character visual" % name)
		set_process(false)

func _process(delta: float) -> void:
	if is_instance_valid(_playback) and _pending_one_shot:
		var len_ := _playback.get_current_length()
		if _playback.get_current_node() == _clip and len_ > 0.0 and _playback.get_current_play_position() >= len_ - 0.025:
			_pending_one_shot = false
			play_clip(&"Idle_Breathing")
	if not use_distance_lod or _lod < 0:
		return
	_lod_timer += delta
	if _lod_timer < 0.35:
		return
	_lod_timer = 0.0
	var camera := get_viewport().get_camera_3d()
	if camera == null: return
	var dist := global_position.distance_to(camera.global_position)
	var next := _lod
	# Different thresholds crossing out/in prevent oscillation at a boundary.
	var thresholds := [lod_distances.x, lod_distances.y, lod_distances.z]
	while next < get_max_lod() and dist > float(thresholds[next]) + lod_hysteresis:
		next += 1
	while next > 0 and dist < float(thresholds[next - 1]) - lod_hysteresis:
		next -= 1
	next = clampi(maxi(minimum_lod, next), 0, get_max_lod())
	if next != _lod and not _missing_lods.has(next) and _lod_requested < 0:
		_lod_requested = next
		_swap_requested_lod.call_deferred()

func _swap_requested_lod() -> void:
	var target := _lod_requested
	_lod_requested = -1
	if target >= 0:
		set_lod(target)

func get_max_lod() -> int:
	# Three authored transition thresholds; at most four visual resources.
	return clampi(lod_paths.size() - 1, 0, 3)

func get_current_lod() -> int:
	return _lod

func get_character_skeleton() -> Skeleton3D:
	return _skeleton

func get_eye_world_position() -> Vector3:
	# Re-resolve on current skeleton instead of retaining a stale BoneAttachment
	# across LOD swaps. Same semantic marker works for each humanoid.
	if is_instance_valid(_skeleton):
		var left := _skeleton.find_bone(&"LeftEye")
		var right := _skeleton.find_bone(&"RightEye")
		if left >= 0 and right >= 0:
			var midpoint := (_skeleton.get_bone_global_pose(left).origin + _skeleton.get_bone_global_pose(right).origin) * 0.5
			return _skeleton.to_global(midpoint)
		var head := _skeleton.find_bone(&"Head")
		if head >= 0:
			return _skeleton.to_global(_skeleton.get_bone_global_pose(head).origin) + Vector3.UP * 0.10
	return global_position + Vector3.UP * 1.55

func get_animation_player() -> AnimationPlayer:
	return _player

func get_current_clip() -> StringName:
	return _clip

func get_current_phase() -> float:
	return _playback.get_current_play_position() if is_instance_valid(_playback) else 0.0

func get_bound_clips() -> Array[StringName]:
	var result: Array[StringName] = []
	for key in _aliases:
		result.append(StringName(key))
	return result

func get_mesh_slots() -> Dictionary:
	# Slot names are the imported Blender object names (case-sensitive).
	var slots := {}
	if not is_instance_valid(_art): return slots
	for item in _art.find_children("*", "MeshInstance3D", true, false):
		slots[StringName(item.name)] = item
	return slots

func set_garment_visible(slot: StringName, shown: bool) -> bool:
	var slots := get_mesh_slots()
	if not slots.has(slot): return false
	var node := slots[slot] as MeshInstance3D
	node.visible = shown
	if shown:
		_hidden_slots.erase(slot)
	else:
		_hidden_slots[slot] = true
	return true

func replace_garment_mesh(slot: StringName, replacement: ArrayMesh, replacement_skin: Skin) -> bool:
	# Replacement must come from the same humanoid and contain its matching Skin.
	# This applies to the current LOD only; caller should provide per-LOD equipment
	# meshes and reapply via visual_changed when automatic LOD swapping is enabled.
	var slots := get_mesh_slots()
	if not slots.has(slot) or replacement == null or replacement_skin == null:
		return false
	var node := slots[slot] as MeshInstance3D
	for i in range(replacement_skin.get_bind_count()):
		var bind_name := replacement_skin.get_bind_name(i)
		if bind_name != &"" and _skeleton.find_bone(bind_name) < 0:
			return false
		if bind_name == &"" and (replacement_skin.get_bind_bone(i) < 0 or replacement_skin.get_bind_bone(i) >= _skeleton.get_bone_count()):
			return false
	node.mesh = replacement
	node.skin = replacement_skin
	node.skeleton = node.get_path_to(_skeleton)
	return true

func get_expression_names() -> Array[StringName]:
	var result: Array[StringName] = []
	for item in get_mesh_slots().values():
		var mesh := (item as MeshInstance3D).mesh as ArrayMesh
		if mesh == null: continue
		for i in range(mesh.get_blend_shape_count()):
			var name_ := mesh.get_blend_shape_name(i)
			if not result.has(name_): result.append(name_)
	return result

func set_expression(expression: StringName, value: float) -> bool:
	var found := false
	for item in get_mesh_slots().values():
		var node := item as MeshInstance3D
		var mesh := node.mesh as ArrayMesh
		if mesh == null: continue
		for i in range(mesh.get_blend_shape_count()):
			if mesh.get_blend_shape_name(i) == expression:
				node.set_blend_shape_value(i, clampf(value, 0.0, 1.0))
				found = true
	if found: _expressions[expression] = clampf(value, 0.0, 1.0)
	return found

func clear_expression(expression: StringName) -> void:
	set_expression(expression, 0.0)
	_expressions.erase(expression)

func get_humanoid_bone_map() -> BoneMap:
	# Map canonical rig names onto Godot Humanoid profile. Jaw is a custom
	# additional bone; eye bones are represented in the profile.
	var profile := SkeletonProfileHumanoid.new()
	var result := BoneMap.new()
	result.profile = profile
	if _skeleton != null:
		for i in range(profile.bone_size):
			var bone := profile.get_bone_name(i)
			if _skeleton.find_bone(bone) >= 0:
				result.set_skeleton_bone_name(bone, bone)
	return result

func _find_skeleton_and_player(root: Node3D) -> Array:
	var skeletons := root.find_children("*", "Skeleton3D", true, false)
	var players := root.find_children("*", "AnimationPlayer", true, false)
	if skeletons.size() != 1 or players.size() != 1:
		return []
	return [skeletons[0], players[0]]

func _resolve_clips(player: AnimationPlayer) -> Dictionary:
	var result := {}
	var available := player.get_animation_list()
	# Canonical exact name or library prefix. Avoid silent fuzzy aliasing.
	for desired in CLIPS:
		for actual in available:
			var leaf := String(actual).get_file()
			if actual == desired or leaf == String(desired):
				result[desired] = actual
				break
	return result

func set_lod(level: int) -> bool:
	if not is_inside_tree() or level < 0 or level > get_max_lod():
		return false
	if _lod == level and is_instance_valid(_art):
		return true
	var scene := lod0_scene if level == 0 else null
	if scene == null:
		if level >= lod_paths.size() or lod_paths[level].is_empty() or not ResourceLoader.exists(lod_paths[level], "PackedScene"):
			_missing_lods[level] = true
			return false
		scene = load(lod_paths[level]) as PackedScene
	if scene == null:
		_missing_lods[level] = true
		return false
	var next_art := scene.instantiate() as Node3D
	if next_art == null:
		return false
	var found := _find_skeleton_and_player(next_art)
	if found.is_empty():
		next_art.free()
		push_warning("%s LOD%d has no unique skeleton + animation player" % [name, level])
		_missing_lods[level] = true
		return false
	var next_player := found[1] as AnimationPlayer
	var next_aliases := _resolve_clips(next_player)
	for required in REQUIRED_CLIPS:
		if not next_aliases.has(required):
			next_art.free()
			push_warning("%s LOD%d is missing required clip %s; keeping existing LOD" % [name, level, required])
			_missing_lods[level] = true
			return false
	# Capture playback before disconnecting old references. Only one visual scene
	# enters viewport at a time; deferred freeing is after immediate removal.
	var previous_clip := _clip
	var previous_phase := get_current_phase()
	var old_length := _playback.get_current_length() if is_instance_valid(_playback) else 0.0
	animation_tree.active = false
	animation_tree.anim_player = NodePath()
	animation_tree.tree_root = null
	_playback = null
	if is_instance_valid(_art):
		visuals.remove_child(_art)
		_art.queue_free()
	_art = next_art
	_art.name = "CharacterLOD%d" % level
	visuals.add_child(_art)
	_skeleton = found[0] as Skeleton3D
	_npc_look_applied = false
	_npc_head_id = _skeleton.find_bone(&"Head")
	_npc_head_axis = (_skeleton.get_bone_global_rest(_npc_head_id).basis.inverse()*Vector3.UP).normalized() if _npc_head_id >= 0 else Vector3.UP
	_player = next_player
	_aliases = next_aliases
	_lod = level
	_skin_materials.clear()
	_configure_skin()
	_setup_animation_tree()
	var chosen := previous_clip if _aliases.has(previous_clip) else initial_clip
	if not _aliases.has(chosen):
		chosen = &"Idle_Breathing"
	_clip = chosen
	_playback.start(chosen, true)
	animation_tree.advance(0.0)
	if old_length > 0.0:
		var new_length := _player.get_animation(_aliases[chosen]).length
		var scaled := clampf(previous_phase / old_length, 0.0, 0.999) * new_length
		if scaled > 0.0: animation_tree.advance(scaled)
	_pending_one_shot = chosen in ONE_SHOT_CLIPS
	for slot in _hidden_slots.keys():
		set_garment_visible(slot, false)
	for expression in _expressions.keys():
		set_expression(expression, _expressions[expression])
	visual_changed.emit(level, _skeleton)
	return true

func _setup_animation_tree() -> void:
	var states: Array[StringName] = []
	var alias_signature:=PackedStringArray()
	for state in CLIPS:
		if _aliases.has(state):
			states.append(state)
			alias_signature.append(String(state)+"="+String(_aliases[state]))
	var aliases_key:=", ".join(alias_signature)
	# Asset path is the identity of its immutable imported clips. A custom
	# PackedScene injected by a tool is not assumed to be the same source.
	var scene_key:String=lod_paths[_lod] if _lod>=0 and _lod<lod_paths.size() and lod0_scene==null else ""
	for library_name in _player.get_animation_library_list():
		var previous := _player.get_animation_library(library_name)
		var key:=scene_key+"|"+String(library_name)+"|"+aliases_key
		var normalized:AnimationLibrary=_weak_cached(_shared_libraries,key) as AnimationLibrary if not scene_key.is_empty() else null
		if normalized==null:
			normalized=previous.duplicate(true) as AnimationLibrary
			# Normalize on the private copy exactly once. Clips in other libraries
			# are not touched. Imported data and custom instances remain isolated.
			for state in states:
				var actual:=String(_aliases[state])
				var leaf:=actual.get_file()
				var full:=String(library_name)+"/"+leaf if not String(library_name).is_empty() else leaf
				if full==actual and normalized.has_animation(leaf):
					normalized.get_animation(leaf).loop_mode=Animation.LOOP_LINEAR if state in LOOP_CLIPS else Animation.LOOP_NONE
			if not scene_key.is_empty():_remember(_shared_libraries,key,normalized)
		_player.remove_animation_library(library_name)
		_player.add_animation_library(library_name, normalized)
	_player.stop()
	# Animation graph topology depends only on canonical clip mappings and blend
	# duration, not actor identity. All actual playback state is per tree.
	var graph_key:=str(crossfade_seconds)+"|"+aliases_key
	_machine=_weak_cached(_shared_graphs,graph_key) as AnimationNodeStateMachine
	if _machine==null:
		_machine=AnimationNodeStateMachine.new()
		for i in range(states.size()):
			var state := states[i]
			var clip_node := AnimationNodeAnimation.new()
			clip_node.animation = _aliases[state]
			_machine.add_node(state, clip_node, Vector2(220.0 + (i % 4) * 180.0, 100.0 + (i / 4) * 100.0))
		for from_state in states:
			for to_state in states:
				if from_state == to_state: continue
				var transition := AnimationNodeStateMachineTransition.new()
				transition.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED
				transition.switch_mode = AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
				transition.xfade_time = crossfade_seconds
				_machine.add_transition(from_state, to_state, transition)
		_remember(_shared_graphs,graph_key,_machine)
	animation_tree.tree_root = _machine
	animation_tree.anim_player = animation_tree.get_path_to(_player)
	animation_tree.active = true
	_playback = animation_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback

func play_clip(clip: StringName, restart := false) -> bool:
	if not _aliases.has(clip) or not is_instance_valid(_playback):
		return false
	if clip == _clip and not restart:
		return true
	if restart:
		_playback.start(clip, true)
	else:
		_playback.travel(clip)
	_clip = clip
	_pending_one_shot = clip in ONE_SHOT_CLIPS
	animation_changed.emit(clip)
	return true

func step_npc_pose(delta: float, clip: StringName, look_yaw: float, initial_phase: float, route_speed: float = -1.0) -> void:
	if not is_instance_valid(_playback) or not is_instance_valid(_skeleton): return
	if not _npc_manual:
		_npc_manual = true
		animation_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		# Stable per-actor phase offset, applied just once to the idle loop.
		var length_ := _playback.get_current_length()
		if length_ > 0.0 and _clip in LOOP_CLIPS:
			animation_tree.advance(fposmod(initial_phase / TAU,1.0)*length_)
	# Restore the animation's original head pose before advancing. Otherwise
	# an offset can accumulate in an animation that does not key the head.
	if _npc_look_applied and _npc_head_id >= 0:
		_skeleton.set_bone_pose_rotation(_npc_head_id,_npc_head_base)
		_npc_look_applied = false
	# Optional clips remain explicit actions; an unavailable action never
	# leaves an NPC stuck walking or silently attempts a prop animation.
	if not play_clip(clip):
		play_clip(&"Idle_Breathing")
	var rate := 1.0
	if _clip == &"Walk" and authored_walk_speed > 0.001 and route_speed >= 0.0:
		rate = clampf(route_speed / authored_walk_speed, 0.35, 1.8)
	animation_tree.advance(maxf(delta,0.0) * rate)
	if _npc_head_id >= 0:
		_npc_head_base = _skeleton.get_bone_pose_rotation(_npc_head_id)
		var offset := Quaternion(_npc_head_axis,clampf(look_yaw,-.56,.56))
		_skeleton.set_bone_pose_rotation(_npc_head_id,(_npc_head_base*offset).normalized())
		_npc_look_applied = true

func _configure_skin() -> void:
	# Skin scattering only on Forward+. Hair cards use deterministic alpha cuts
	# instead of temporal/dithered blending, preventing crawling pixels in GL.
	var advanced := RenderingServer.get_current_rendering_method()=="forward_plus" and DisplayServer.get_name()!="headless"
	var replacements := {}
	for node in _art.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null: continue
		for i in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if mat == null: continue
			var name_ := mat.resource_name.to_lower()
			var is_skin := "skin" in name_
			var is_hair := "hair" in name_ or "beard" in name_ or "mustache" in name_
			if not is_hair and not (is_skin and advanced): continue
			var key := mat.get_instance_id()
			if not replacements.has(key):
				var replacement := mat.duplicate() as StandardMaterial3D
				if is_hair:
					replacement.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
					replacement.alpha_scissor_threshold=.34
					replacement.cull_mode=BaseMaterial3D.CULL_DISABLED
					replacement.roughness=.86
				elif is_skin:
					_skin_materials.append(replacement)
				replacements[key] = replacement
			mi.set_surface_override_material(i, replacements[key])
	set_skin_scattering(skin_scattering)

func set_skin_scattering(strength: float) -> void:
	skin_scattering = clampf(strength, 0.0, 1.0)
	# SSS is a Forward+ feature; no renderer-specific materials on Compatibility.
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	for mat in _skin_materials:
		mat.subsurf_scatter_skin_mode = true
		mat.subsurf_scatter_strength = skin_scattering
		mat.subsurf_scatter_enabled = forward and skin_scattering > 0.0
