extends Node3D
## Render-only controller. CharacterBody3D remains the game-authoritative movement.
## Shared humanoid mesh, no separate floating FPS arms.
signal visual_changed(lod: int, skeleton: Skeleton3D)
const Graph = preload("res://assets/characters/hero/locomotion_graph.gd")
const FootGrounding = preload("res://assets/characters/hero/foot_grounding.gd")
const GazeModifier = preload("res://assets/characters/hero/hero_eye_gaze.gd")
const BASE := "res://assets/characters/hero/"
const LOD_PATHS := ["Hero.glb", "Hero_LOD1.glb", "Hero_LOD2.glb", "Hero_LOD3.glb"]
const CLIPS: Array[StringName] = [&"Idle", &"Walk", &"Run", &"Sprint", &"Crouch", &"Crouch_Walk",
	&"Turn_Left", &"Turn_Right", &"Stop", &"Combat_Idle", &"Attack", &"Block", &"Dodge",
	&"Interact", &"Talk", &"Draw", &"Sheathe",
	&"Slow_Walk", &"Fast_Walk", &"Walk_Back", &"Strafe_Left", &"Strafe_Right", &"Crouch_Back", &"Crouch_Strafe_Left", &"Crouch_Strafe_Right", &"Start_Walk", &"Stop_Walk"]
const LOOPS: Array[StringName] = [&"Idle", &"Walk", &"Run", &"Sprint", &"Crouch", &"Crouch_Walk", &"Combat_Idle", &"Block", &"Talk",
	&"Slow_Walk", &"Fast_Walk", &"Walk_Back", &"Strafe_Left", &"Strafe_Right", &"Crouch_Back", &"Crouch_Strafe_Left", &"Crouch_Strafe_Right"]
const ACTIONS: Array[StringName] = [&"Turn_Left", &"Turn_Right", &"Stop", &"Attack", &"Dodge", &"Interact", &"Draw", &"Sheathe", &"Start_Walk", &"Stop_Walk"]
const LOC := &"Locomotion"
const CROUCH_LOC := &"CrouchLocomotion"
@export var lod0_scene: PackedScene
@export_range(0,3) var initial_lod := 0
@export_range(0.0,1.0,0.01) var skin_scattering := 0.19
@onready var visuals: Node3D = $Visuals
@onready var animation_tree: AnimationTree = $AnimationTree
var _art: Node3D
var _skeleton: Skeleton3D
var _player: AnimationPlayer
var _playback: AnimationNodeStateMachinePlayback
var _aliases: Dictionary = {}
var _lod := -1
var _first_person := true
var _head_parts: Array[MeshInstance3D] = []
var _shadow_modes: Dictionary = {}
var _hidden_slots: Dictionary = {&"LinenShirt":true,&"CollarSkin":true,&"CollarSkinBelow":true,&"Gloves":true}
var _action: StringName = &""
var _crouched := false
var _speed := 0.0
var _target_speed := 0.0
var _crouch_speed := 0.0
var _turn_accum := 0.0
var _eye_local := Vector3(0,1.63,-0.05)
var _skin_materials: Array[StandardMaterial3D] = []
var _expressions:Dictionary={}
var _face_channels: Dictionary={}
var _face_time := 0.0
var _next_blink := 2.8
var _blink_start := -4.0
var _gaze: SkeletonModifier3D
var _last_auto_talk := false
var _dialogue_pose := false
var _graph: RefCounted
var _feet: SkeletonModifier3D
var _body: CollisionObject3D
var _grounded := false
var _quality := 2
var _local_speed := Vector2.ZERO # x right, y forward, measured in m/s
var _desired_local := Vector2.ZERO
var _gait_info: Dictionary = {}
var _phase := 0.0


func _ready() -> void:
	if not set_lod(initial_lod) and not set_lod(0):
		push_error("Hero has no valid imported GLB")
		set_process(false)

func _process(delta: float) -> void:
	if _playback == null: return
	if _action in ACTIONS and _playback.get_current_node() == _action:
		var length_ := _playback.get_current_length()
		if length_ > 0.0 and _playback.get_current_play_position() >= length_ - 0.035:
			clear_action()
	_tick_face(delta)


func get_current_lod() -> int: return _lod
func get_character_skeleton() -> Skeleton3D: return _skeleton
func get_animation_player() -> AnimationPlayer: return _player
func get_current_state() -> StringName: return _playback.get_current_node() if _playback != null else &""
func get_eye_local() -> Vector3: return _eye_local
func get_speed_blend() -> float: return _speed
func is_first_person() -> bool: return _first_person
func get_head_part_count() -> int: return _head_parts.size()
func get_bound_clips() -> Array[StringName]:
	var result: Array[StringName] = []
	for key in _aliases: result.append(StringName(key))
	return result

func get_mesh_slots() -> Dictionary:
	var slots: Dictionary={}
	if is_instance_valid(_art):
		for child in _art.find_children("*","MeshInstance3D",true,false): slots[StringName(child.name)] = child
	return slots

func set_garment_visible(slot: StringName, shown: bool) -> bool:
	var slots := get_mesh_slots()
	if not slots.has(slot): return false
	var node := slots[slot] as MeshInstance3D
	if node in _head_parts: return false
	node.visible=shown
	if shown:
		_hidden_slots.erase(slot)
		# Two complete alternative torso garments, not intersecting layers.
		if slot in [&"LinenShirt",&"Gambeson"]:
			var other:=&"Gambeson" if slot==&"LinenShirt" else &"LinenShirt"
			if slots.has(other):
				slots[other].visible=false
				_hidden_slots[other]=true
	else: _hidden_slots[slot]=true
	return true

func set_outfit(slot:StringName)->bool:
	if slot not in [&"LinenShirt",&"Gambeson"]:return false
	if not set_garment_visible(slot,true):return false
	var slots:=get_mesh_slots()
	for patch in [&"CollarSkin",&"CollarSkinBelow"]:
		if slots.has(patch):set_garment_visible(patch,slot==&"LinenShirt")
	return true

func set_gloves(equipped:bool)->bool:
	var slots:=get_mesh_slots()
	if not slots.has(&"Gloves") or not slots.has(&"BareHands") or not slots.has(&"NaturalFingernails"):return false
	set_garment_visible(&"Gloves",equipped)
	set_garment_visible(&"BareHands",not equipped)
	set_garment_visible(&"NaturalFingernails",not equipped)
	return true

func has_gloves()->bool:
	var slots:=get_mesh_slots()
	return slots.has(&"Gloves") and (slots[&"Gloves"] as MeshInstance3D).visible

func replace_garment_mesh(slot: StringName, replacement: ArrayMesh, skin: Skin) -> bool:
	var slots := get_mesh_slots()
	if not slots.has(slot) or replacement==null or skin==null or _skeleton==null: return false
	var node := slots[slot] as MeshInstance3D
	if node in _head_parts: return false
	for i in range(skin.get_bind_count()):
		var bone_name := skin.get_bind_name(i)
		var bone := _skeleton.find_bone(bone_name) if bone_name!=&"" else skin.get_bind_bone(i)
		if bone<0 or bone>=_skeleton.get_bone_count(): return false
	node.mesh=replacement
	node.skin=skin
	node.skeleton=node.get_path_to(_skeleton)
	return true

func get_expression_names()->Array[StringName]:
	var result:Array[StringName]=[]
	for item in get_mesh_slots().values():
		var mesh:=(item as MeshInstance3D).mesh as ArrayMesh
		if mesh==null:continue
		for i in range(mesh.get_blend_shape_count()):
			var name_:=mesh.get_blend_shape_name(i)
			if not result.has(name_):result.append(name_)
	return result

func set_expression(expression:StringName,value:float)->bool:
	var found:=false
	for item in get_mesh_slots().values():
		var node:=item as MeshInstance3D
		var mesh:=node.mesh as ArrayMesh
		if mesh==null:continue
		for i in range(mesh.get_blend_shape_count()):
			if mesh.get_blend_shape_name(i)==expression:
				node.set_blend_shape_value(i,clampf(value,0.0,1.0))
				found=true
	if found: _expressions[expression]=clampf(value,0.0,1.0)
	return found

func clear_expression(expression:StringName)->void:
	set_expression(expression,0.0)
	_expressions.erase(expression)

func set_skin_scattering(strength:float)->void:
	skin_scattering=clampf(strength,0.0,1.0)
	var supported:=RenderingServer.get_current_rendering_method()=="forward_plus" and DisplayServer.get_name()!="headless"
	for mat in _skin_materials:
		mat.subsurf_scatter_strength=skin_scattering
		mat.subsurf_scatter_enabled=supported and skin_scattering>.0

func get_humanoid_bone_map() -> BoneMap:
	var m := BoneMap.new()
	m.profile=SkeletonProfileHumanoid.new()
	if _skeleton!=null:
		for i in range(m.profile.bone_size):
			var name_:=m.profile.get_bone_name(i)
			var index:=_canonical_bone(name_)
			if index>=0: m.set_skeleton_bone_name(name_,_skeleton.get_bone_name(index))
	return m

func _canonical_bone(name_:StringName)->int:
	if _skeleton==null:return -1
	var index:=_skeleton.find_bone(name_)
	if index>=0:return index
	# glTF importer disambiguates eye joint names from identically named eye
	# mesh nodes (LeftEye_2). Map explicitly rather than renaming live bones
	# and invalidating the imported skin/animation tracks.
	if name_ in [&"LeftEye",&"RightEye",&"Tongue"]:
		return _skeleton.find_bone(StringName(String(name_)+"_2"))
	return -1

func _resolve_clips(player: AnimationPlayer) -> Dictionary:
	var result := {}
	for desired in CLIPS:
		for candidate in player.get_animation_list():
			if candidate==desired or String(candidate).get_file()==String(desired):
				result[desired]=candidate
				break
	return result

func _head_mesh(node: MeshInstance3D) -> bool:
	# Character author splits head, eyes, hair, oral parts from torso/arms.
	# Avoid classifying broad "skin" or a body mesh as cranial geometry.
	var name_:=String(node.name).to_lower().replace("_","").replace("-","")
	for token in ["head","face","hair","beard","brow","eye","lash","teeth","tooth","tongue","moustache","mustache","scalp","oral","wetline"]:
		if name_.contains(token): return true
	return false

func _classify_meshes() -> void:
	_head_parts.clear()
	_shadow_modes.clear()
	for item in get_mesh_slots().values():
		var mi:=item as MeshInstance3D
		if _head_mesh(mi):
			_head_parts.append(mi)
			_shadow_modes[mi.get_instance_id()]=mi.cast_shadow
	for slot in _hidden_slots.keys(): set_garment_visible(slot,false)
	set_first_person(_first_person)
	_cache_face_channels()

func set_first_person(enabled: bool) -> void:
	_first_person=enabled
	if is_instance_valid(_gaze):_gaze.active=not enabled and _lod==0
	for node in _head_parts:
		if not is_instance_valid(node): continue
		# Suppress color rendering, retaining normal shadow contribution where
		# supported; third person restores the author's original cast mode.
		node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if enabled else _shadow_modes.get(node.get_instance_id(),GeometryInstance3D.SHADOW_CASTING_SETTING_ON)

func _update_eye_anchor() -> void:
	if _skeleton==null:return
	var le:=_canonical_bone(&"LeftEye")
	var re:=_canonical_bone(&"RightEye")
	if le<0 or re<0:return
	var mid:=(_skeleton.get_bone_global_rest(le).origin+_skeleton.get_bone_global_rest(re).origin)*0.5
	var at:=to_local(_skeleton.to_global(mid))
	# Keep stable camera at rest eye height with a tiny forward offset to avoid
	# eyelid geometry; no high-amplitude procedural camera bob.
	_eye_local=Vector3(clampf(at.x,-.045,.045),clampf(at.y,1.55,1.75),clampf(at.z-.025,-.18,.08))

func set_lod(level: int)->bool:
	if not is_inside_tree() or level<0 or level>=LOD_PATHS.size():return false
	if level==_lod and is_instance_valid(_art):return true
	var scene:=lod0_scene if level==0 else null
	var path:String=BASE+LOD_PATHS[level]
	if scene==null and ResourceLoader.exists(path,"PackedScene"):scene=load(path) as PackedScene
	if scene==null:return false
	var next_art:=scene.instantiate() as Node3D
	if next_art==null:return false
	var skeletons:=next_art.find_children("*","Skeleton3D",true,false)
	var players:=next_art.find_children("*","AnimationPlayer",true,false)
	if skeletons.size()!=1 or players.size()!=1:
		next_art.free()
		return false
	var next_aliases:=_resolve_clips(players[0] as AnimationPlayer)
	if next_aliases.size()!=CLIPS.size():
		push_warning("Hero LOD%d missing clips: %s"%[level,next_aliases.keys()])
		next_art.free()
		return false
	var old_state:=get_current_state()
	var phase:=0.0
	if _playback!=null and _playback.get_current_length()>.0:
		phase=clampf(_playback.get_current_play_position()/_playback.get_current_length(),0.0,0.999)
	animation_tree.active=false
	animation_tree.anim_player=NodePath()
	animation_tree.tree_root=null
	_playback=null
	if is_instance_valid(_art):
		visuals.remove_child(_art)
		_art.queue_free()
	_art=next_art
	_art.name="HeroLOD%d"%level
	visuals.add_child(_art)
	_skeleton=skeletons[0] as Skeleton3D
	_player=players[0] as AnimationPlayer
	_aliases=next_aliases
	_lod=level
	_configure_skin()
	_classify_meshes()
	_update_eye_anchor()
	_setup_animation_tree()
	_gaze=GazeModifier.new()
	_skeleton.add_child(_gaze)
	_gaze.active=not _first_person and _lod==0
	# Physics callback avoids unsynchronised world-space ray queries.
	_skeleton.modifier_callback_mode_process=Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	_feet=FootGrounding.new()
	_feet.name="FootGrounding"
	_feet.collision_owner=_body
	_skeleton.add_child(_feet)
	_feet.reset_contacts()
	for expression in _expressions.keys():
		set_expression(expression,_expressions[expression])
	var chosen:=old_state if old_state in CLIPS or old_state==LOC or old_state==CROUCH_LOC else LOC
	_playback.start(chosen,true)
	animation_tree.advance(0.0)
	if phase>0.0:
		animation_tree.advance(phase*_playback.get_current_length())
	visual_changed.emit(level,_skeleton)
	return true

func _cache_face_channels()->void:
	_face_channels.clear()
	for item in get_mesh_slots().values():
		var node:=item as MeshInstance3D
		var mesh:=node.mesh as ArrayMesh
		if mesh==null:continue
		for i in range(mesh.get_blend_shape_count()):
			var name_:=mesh.get_blend_shape_name(i)
			if not _face_channels.has(name_):_face_channels[name_]=[]
			_face_channels[name_].append([node,i])

func _auto_expression(name_:StringName,value:float)->void:
	if _expressions.has(name_) or not _face_channels.has(name_):return
	for pair in _face_channels[name_]:
		var mi:=pair[0] as MeshInstance3D
		if is_instance_valid(mi):
			mi.set_blend_shape_value(pair[1],clampf(value,0.0,1.0))

func _tick_face(delta:float)->void:
	# Face isn't visible in first person, and distant LODs have no shape keys.
	if _first_person or _lod!=0 or _face_channels.is_empty():return
	_face_time+=delta
	if _face_time>=_next_blink:
		_blink_start=_face_time
		_next_blink=_face_time+2.7+1.15*(.5+.5*sin(_face_time*1.73))
	var bt:=_face_time-_blink_start
	var blink:=0.0
	if bt>=0.0 and bt<.20:
		blink=sin(PI*clampf(bt/.20,0.0,1.0))
	_auto_expression(&"BlinkLeft",.09+.91*blink)
	_auto_expression(&"BlinkRight",.09+.91*blink)
	# Dialogues are still written text (no audio); subtle authored viseme cycling
	# while the protagonist's Talk animation is active, not lip-synced voice.
	var talking:=_action==&"Talk" and not _dialogue_pose
	if talking or _last_auto_talk:
		var wave:=.55+.45*sin(_face_time*13.8)
		_auto_expression(&"Speech_A",.26*wave if talking else 0.0)
		_auto_expression(&"Speech_E",.17*(1.0-wave) if talking else 0.0)
		_auto_expression(&"Speech_O",.09*(.5+.5*sin(_face_time*8.2)) if talking else 0.0)
		_auto_expression(&"MouthOpen",.09*wave if talking else 0.0)
	_last_auto_talk=talking

func _clip_node(name_:StringName)->AnimationNodeAnimation:
	var node:=AnimationNodeAnimation.new()
	node.animation=_aliases[name_]
	return node

func bind_movement_body(body: CollisionObject3D, quality: int=2) -> void:
	_body=body
	_quality=quality
	if is_instance_valid(_feet):_feet.collision_owner=body

func set_motion_quality(level:int)->void:
	_quality=clampi(level,0,3)

func reset_contacts() -> void:
	_desired_local=Vector2.ZERO
	_local_speed=Vector2.ZERO
	_phase=0.0
	if is_instance_valid(_feet): _feet.reset_contacts()

func get_directional_blend() -> Vector2: return _local_speed
func get_gait_info() -> Dictionary: return _gait_info.duplicate()
func get_grounding_modifier() -> SkeletonModifier3D: return _feet

func _setup_animation_tree()->void:
	for clip in CLIPS:
		_player.get_animation(_aliases[clip]).loop_mode=Animation.LOOP_LINEAR if clip in LOOPS else Animation.LOOP_NONE
	_player.stop()
	_graph=Graph.new(_player,_aliases)
	_graph.build_phase_library()
	var machine:=AnimationNodeStateMachine.new()
	machine.add_node(LOC,_graph.state(false),Vector2(100,100))
	machine.add_node(CROUCH_LOC,_graph.state(true),Vector2(300,100))
	for i in range(CLIPS.size()):
		var clip:=CLIPS[i]
		machine.add_node(clip,_clip_node(clip),Vector2(100.0+180.0*(i%4),260.0+100.0*int(i/4)))
		# Star graph: explicit actions enter/leave movement; no N² state links.
		for hub in [LOC,CROUCH_LOC]:
			_link(machine,hub,clip,.15)
			_link(machine,clip,hub,.17)
	_link(machine,LOC,CROUCH_LOC,.20)
	_link(machine,CROUCH_LOC,LOC,.20)
	animation_tree.tree_root=machine
	animation_tree.anim_player=animation_tree.get_path_to(_player)
	animation_tree.active=true
	animation_tree.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_playback=animation_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_update_blend_parameters(0.0)

func _link(machine:AnimationNodeStateMachine,from_state:StringName,to_state:StringName,fade:float)->void:
	var transition:=AnimationNodeStateMachineTransition.new()
	transition.advance_mode=AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED
	transition.switch_mode=AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE
	transition.xfade_time=fade
	machine.add_transition(from_state,to_state,transition)

func _update_blend_parameters(dt:float)->void:
	if _graph==null:return
	for crouch_state in [false,true]:
		var data:Dictionary=_graph.parameters(_local_speed,crouch_state)
		var base:="parameters/"+String(CROUCH_LOC if crouch_state else LOC)+"/"
		animation_tree.set(base+"Direction/blend_position",data.direction)
		animation_tree.set(base+"Direction/forward/blend_position",data.forward)
		animation_tree.set(base+"Cadence/scale",data.cadence)
		if crouch_state==_crouched:_gait_info=data
	_phase=fposmod(_phase+dt*float(_gait_info.get("cadence",1.0)),1.0)
	if is_instance_valid(_feet):
		var live_state:=get_current_state()
		var grounding_clip:=String(_gait_info.get("dominant","Idle"))
		# Actual clip time of phase-normalised animation; for blends use
		# height-aware stance fallback instead of inventing a contact phase.
		var phase:float=-1.0
		if _gait_info.has("path") and grounding_clip!="Directional" and _local_speed.length()>.12:
			var key:="parameters/"+String(CROUCH_LOC if _crouched else LOC)+"/Direction/"+String(_gait_info.path)+"/current_position"
			var real=animation_tree.get(key)
			if real is float:phase=fposmod(real,1.0)
		if live_state!=LOC and live_state!=CROUCH_LOC:
			grounding_clip=String(live_state)
			phase=-1.0
		_feet.set_locomotion(grounding_clip,phase,_grounded and _action==&"",_quality,0.0)

# Legacy API remains for cutscenes, tests and captures that use straight
# forward movement; the player path passes measured signed motion instead.
func update_locomotion(speed: float, dt:float, crouched:=false)->void:
	update_motion(Vector2(0,clampf(speed,0.,4.65)),dt,crouched,_grounded)

func update_motion(local:Vector2,dt:float,crouched:=false,grounded:=true,turn_rate:=0.0)->void:
	var previous_target:=_target_speed
	_grounded=grounded
	_desired_local=local.limit_length(4.65)
	_target_speed=_desired_local.length()
	_crouched=crouched
	if _target_speed>.10:
		_turn_accum=0.0
		if _action!=&"":clear_action()
	if previous_target>1.2 and _target_speed<.10 and not crouched and _action==&"":
		play_clip(&"Stop")
	if _playback!=null and _action==&"":
		var target:=CROUCH_LOC if crouched else LOC
		if _playback.get_current_node()!=target:_playback.travel(target)
	var smooth:=1.0-exp(-13.0*maxf(dt,0.0))
	_local_speed=_local_speed.lerp(_desired_local,smooth)
	_speed=_local_speed.length()
	_crouch_speed=minf(_speed,.90)
	_update_blend_parameters(dt)

func update_view_turn(yaw_delta:float,dt:float)->void:
	if _target_speed>.12 or _action!=&"":
		_turn_accum=0.0
		return
	# Accumulate rapid mouse turns while idle; animation has no net root yaw.
	# Physics/camera yaw remains authoritative, so no additional input drift.
	_turn_accum=lerpf(_turn_accum,0.0,1.0-exp(-2.2*dt))+yaw_delta
	if absf(_turn_accum)>.43:
		play_clip(&"Turn_Left" if _turn_accum>0.0 else &"Turn_Right")
		_turn_accum=0.0

func play_clip(clip:StringName,restart:=false)->bool:
	if _playback==null or not _aliases.has(clip):return false
	if _action==clip and not restart:return true
	_action=clip
	if restart:_playback.start(clip,true)
	else:_playback.travel(clip)
	return true

## Text dialogue uses authored gesture motion but no invented phoneme cycle.
## Gaze is temporarily handled by the encounter's target-aware modifier.
func set_dialogue_pose(speaking:bool)->void:
	_dialogue_pose=true
	if is_instance_valid(_gaze):_gaze.active=false
	if speaking:
		if _action!=&"Talk":play_clip(&"Talk")
	elif _action!=&"":
		clear_action()

func end_dialogue_pose()->void:
	if not _dialogue_pose:return
	_dialogue_pose=false
	if is_instance_valid(_gaze):_gaze.active=not _first_person and _lod==0
	if _action==&"Talk":clear_action()

func clear_action()->void:
	_action=&""
	if _playback!=null:_playback.travel(CROUCH_LOC if _crouched else LOC)

func _configure_skin()->void:
	_skin_materials.clear()
	if RenderingServer.get_current_rendering_method()!="forward_plus" or DisplayServer.get_name()=="headless":return
	var replacements:Dictionary={}
	for item in get_mesh_slots().values():
		var mi:=item as MeshInstance3D
		if mi.mesh==null:continue
		for i in range(mi.mesh.get_surface_count()):
			var mat:=mi.get_active_material(i) as StandardMaterial3D
			if mat==null or not String(mat.resource_name).to_lower().contains("skin"):continue
			var id:=mat.get_instance_id()
			if not replacements.has(id):
				var replacement:=mat.duplicate() as StandardMaterial3D
				replacement.subsurf_scatter_skin_mode=true
				replacement.subsurf_scatter_strength=skin_scattering
				replacement.subsurf_scatter_enabled=skin_scattering>.0
				replacements[id]=replacement
				_skin_materials.append(replacement)
			mi.set_surface_override_material(i,replacements[id])

