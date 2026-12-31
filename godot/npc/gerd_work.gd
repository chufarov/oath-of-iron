extends RefCounted
## Gerd's existing Clean_Mug clip has a stationary left grasp and a sweeping
## right hand. This module owns only one visual attachment, not animation
## playback, prop physics, schedules or dialogue. Call update AFTER the single
## scheduled NPC pose advance. The caller selects Clean_Mug only when doing
## stationary innkeeper work, and disables work during travel/conversation.
const TANKARD=preload("res://assets/tavern/tankard.glb")
const OAK_COLOR=preload("res://assets/tavern/oak-color.jpg")
const OAK_NORMAL=preload("res://assets/tavern/oak-normal.jpg")
const OAK_ROUGH=preload("res://assets/tavern/oak-rough.jpg")
# Calibrated against actual skinned hand vertices over 25 sampled poses of the
# 2.633 s authored Clean_Mug loop. Uniform scale .904475, not skeletal scaling.
# Relative to the genuine LeftHand bone. At rest mug stands upright in the
# character's coordinate frame, handle between the curled left fingers.
const GRIP := Transform3D(Basis(
	Vector3(.16826127,-.07214026,.88575378),
	Vector3(-.26129717,-.86565807,-.02086671),
	Vector3(.84940436,-.25200692,-.18188075)),
	Vector3(-.08249646,.18253075,-.12146067))
var _actor:Node3D
var _controller:Node3D
var _rig:Skeleton3D
var _hand_id:=-1
var _mug:Node3D
var _active:=false
var _grip_stabilized:=false
var _oak:StandardMaterial3D

func configure(actor:Node3D)->bool:
	if actor==_actor and is_instance_valid(_controller):return true
	reset()
	if not is_instance_valid(actor) or not actor.has_meta("innkeeper_controller"):return false
	var controller:=actor.get_meta("innkeeper_controller") as Node3D
	if not is_instance_valid(controller) or not controller.has_method("get_character_skeleton") or not &"Clean_Mug" in controller.get_bound_clips():return false
	_actor=actor
	_controller=controller
	return true

func set_active(value:bool)->void:
	_active=value
	if not value:
		_grip_stabilized=false
		if is_instance_valid(_mug):_mug.hide()

func is_active()->bool:
	return _active and is_instance_valid(_controller)

func is_visible()->bool:
	return is_instance_valid(_mug) and _mug.visible

func _material()->StandardMaterial3D:
	if _oak!=null:return _oak
	if is_instance_valid(_actor):
		var owner:=_actor.get_parent()
		if is_instance_valid(owner) and owner.has_method("tavern_wood_material"):
			_oak=owner.tavern_wood_material()
			if _oak!=null:return _oak
	_oak=StandardMaterial3D.new()
	_oak.resource_name="Shared weathered oak"
	_oak.albedo_texture=OAK_COLOR
	_oak.normal_enabled=true
	_oak.normal_texture=OAK_NORMAL
	_oak.normal_scale=.58
	_oak.roughness=1.0
	_oak.roughness_texture=OAK_ROUGH
	_oak.roughness_texture_channel=BaseMaterial3D.TEXTURE_CHANNEL_RED
	_oak.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_oak.cull_mode=BaseMaterial3D.CULL_DISABLED
	return _oak

func _release_prop()->void:
	if is_instance_valid(_mug):
		_mug.hide()
		var old_parent:=_mug.get_parent()
		if is_instance_valid(old_parent):old_parent.remove_child(_mug)
		_mug.queue_free()
	_mug=null
	_rig=null
	_hand_id=-1
	_grip_stabilized=false

func _ensure_prop()->bool:
	if not is_instance_valid(_controller):return false
	var skel:=_controller.get_character_skeleton() as Skeleton3D
	if not is_instance_valid(skel):return false
	if skel==_rig and is_instance_valid(_mug):return true
	_release_prop()
	var hand_id:=skel.find_bone(&"LeftHand")
	if hand_id<0:return false
	var prop:=TANKARD.instantiate() as Node3D
	if prop==null:return false
	prop.name="GerdWorkTankard"
	prop.hide()
	for node in prop.find_children("*","MeshInstance3D",true,false):
		var mi:=node as MeshInstance3D
		# Match the existing tavern's UV and shared oak maps; preserve iron.
		mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for surface in range(mi.mesh.get_surface_count()):
			var mat:=mi.mesh.surface_get_material(surface)
			if is_instance_valid(mat) and mat.resource_name.begins_with("Weathered oak"):
				mi.set_surface_override_material(surface,_material())
	skel.add_child(prop)
	_rig=skel
	_hand_id=hand_id
	_mug=prop
	return true

func update()->bool:
	if not is_active():
		if is_instance_valid(_mug):_mug.hide()
		return false
	if not _ensure_prop():return false
	var tree:=_controller.get_node_or_null("AnimationTree") as AnimationTree
	var playback:=tree.get("parameters/playback") as AnimationNodeStateMachinePlayback if tree!=null else null
	# Requested clip is not sufficient: the old idle/walk clip can still
	# participate in a crossfade, before the fingers reach the working grip.
	if playback==null or _controller.get_current_clip()!=&"Clean_Mug" or playback.get_current_node()!=&"Clean_Mug" or playback.get_fading_from_node()!=&"":
		_grip_stabilized=false
		_mug.hide()
		return false
	# A state machine can enter its first clip without a reported fading node.
	# Require at least one transition-length of actual clip progress on entry,
	# then latch until the work state really ends (no loop-wrap flashing).
	if not _grip_stabilized:
		var fade_seconds:=maxf(float(_controller.crossfade_seconds),.16)
		if playback.get_current_play_position()<fade_seconds:
			_mug.hide()
			return false
		_grip_stabilized=true
	# Skeleton space is the prop's parent space. No new bones, no animation
	# advances, no global-transform guessing, no physics-body participation.
	_mug.transform=_rig.get_bone_global_pose(_hand_id)*GRIP
	_mug.show()
	return true

func reset()->void:
	_active=false
	_release_prop()
	_actor=null
	_controller=null
	_oak=null
