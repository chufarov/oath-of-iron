extends RefCounted
## Event-driven PASSIVE physical-bone simulation on the existing humanoid.
## No active/PD joint drivers, no invented get-up clip. Only explicit checkpoint
## reset restores gameplay, after checking the player's real capsule fits.
## The caller must suspend normal movement, interactions, and gameplay camera
## control while active; never change graphics LOD during simulation.
const WORLD_MASK:=1
const RAGDOLL_LAYER:=1<<5
# Validated event envelope: walking/slow stumble, not a ballistic launch.
const MAX_INITIAL_SPEED:=1.8
const MAX_EVENT_IMPULSE:=12.0
const BONE_NAMES:Array[StringName]=[
	&"Hips",&"Spine",&"Chest",&"UpperChest",&"Neck",&"Head",
	&"LeftUpperArm",&"LeftLowerArm",&"LeftHand",&"RightUpperArm",&"RightLowerArm",&"RightHand",
	&"LeftUpperLeg",&"LeftLowerLeg",&"LeftFoot",&"RightUpperLeg",&"RightLowerLeg",&"RightFoot"]
const MASSES:Dictionary={
	&"Hips":11.4,&"Spine":8.0,&"Chest":10.2,&"UpperChest":9.0,&"Neck":1.5,&"Head":4.8,
	&"LeftUpperArm":2.7,&"RightUpperArm":2.7,&"LeftLowerArm":1.7,&"RightLowerArm":1.7,&"LeftHand":.6,&"RightHand":.6,
	&"LeftUpperLeg":7.5,&"RightUpperLeg":7.5,&"LeftLowerLeg":3.5,&"RightLowerLeg":3.5,&"LeftFoot":1.1,&"RightFoot":1.1}
var _hero:Node3D
var _body:CharacterBody3D
var _rig:Skeleton3D
var _sim:PhysicalBoneSimulator3D
var _bones:Dictionary={}
var _parent_bones:Dictionary={}
var _parent_anchors:Dictionary={}
var _active:=false
var _animation_tree:AnimationTree
var _tree_active:=false
var _hero_process:=false
var _first_person:=false
var _modifier_states:Dictionary={}
var _body_layer:=0
var _body_mask:=0
var _start_hips:=Vector3.ZERO
var _remaining_impulse:=0.0
var _reset_frame: int = -1

func configure(hero_controller:Node3D,body:CharacterBody3D=null)->bool:
	if _active:return false
	if not is_instance_valid(hero_controller) or not hero_controller.has_method("get_character_skeleton"):return false
	var skel:=hero_controller.get_character_skeleton() as Skeleton3D
	if not is_instance_valid(skel) or skel.get_bone_count()!=57:return false
	if skel==_rig and is_instance_valid(_sim):
		_body=body
		return true
	_clear_inactive()
	_hero=hero_controller
	_body=body
	_rig=skel
	_animation_tree=hero_controller.get_node_or_null("AnimationTree") as AnimationTree
	for name_ in BONE_NAMES:
		if skel.find_bone(name_)<0:_clear_inactive();return false
	_sim=PhysicalBoneSimulator3D.new()
	_sim.name="EventPassiveRagdoll"
	_sim.active=false
	skel.add_child(_sim)
	for name_ in BONE_NAMES:
		var physical:=_create_bone(name_)
		if physical==null:_clear_inactive();return false
		_bones[name_]=physical
	# PhysicalBoneSimulator finds nearest physical ancestor; skipped helper
	# bones (clavicles, jaw, fingers, toes) remain real visual bones.
	for name_ in BONE_NAMES:
		var id:=_rig.get_bone_parent(_rig.find_bone(name_))
		while id>=0:
			var candidate:=_rig.get_bone_name(id)
			if _bones.has(candidate):
				_parent_bones[name_]=candidate
				break
			id=_rig.get_bone_parent(id)
	return _bones.size()==18 and _parent_bones.size()==17

func _rest(name_:StringName)->Transform3D:
	return _rig.get_bone_global_rest(_rig.find_bone(name_))

func _axis_basis(y:Vector3)->Basis:
	var up:=y.normalized()
	var reference:=Vector3.FORWARD if absf(up.dot(Vector3.FORWARD))<.95 else Vector3.RIGHT
	var x:=up.cross(reference).normalized()
	var z:=x.cross(up).normalized()
	return Basis(x,up,z).orthonormalized()

func _hinge_basis(axis:Vector3,toward:Vector3)->Basis:
	# Godot hinge frame rotates around its local Z axis.
	var z:=axis.normalized()
	var y:=toward-z*toward.dot(z)
	if y.length_squared()<.0001:
		y=Vector3.UP-z*Vector3.UP.dot(z)
	y=y.normalized()
	var x:=y.cross(z).normalized()
	return Basis(x,y,z).orthonormalized()

func _create_bone(name_:StringName)->PhysicalBone3D:
	var rest:=_rest(name_)
	var model_shape:=Transform3D(rest.basis,rest.origin)
	var shape:Shape3D
	var joint_basis:=rest.basis.orthonormalized()
	var swing:=35.0
	var twist:=25.0
	var hinge:=false
	var lower_limit:=-80.0
	var upper_limit:=80.0
	var key:=String(name_)
	if name_==&"Hips":
		var box:=BoxShape3D.new();box.size=Vector3(.32,.18,.21);shape=box
		model_shape=Transform3D(Basis.IDENTITY,rest.origin+Vector3(0,-.045,.012))
	elif name_==&"Spine":
		var box:=BoxShape3D.new();box.size=Vector3(.28,.155,.19);shape=box
		model_shape=Transform3D(Basis.IDENTITY,rest.origin+Vector3(0,.045,.02))
		swing=19.0;twist=15.0
	elif name_==&"Chest":
		var box:=BoxShape3D.new();box.size=Vector3(.31,.17,.22);shape=box
		model_shape=Transform3D(Basis.IDENTITY,rest.origin+Vector3(0,.055,.005))
		swing=19.0;twist=15.0
	elif name_==&"UpperChest":
		var box:=BoxShape3D.new();box.size=Vector3(.34,.20,.205);shape=box
		model_shape=Transform3D(Basis.IDENTITY,rest.origin+Vector3(0,.06,-.015))
		swing=20.0;twist=18.0
	elif name_==&"Neck":
		var v:=_rest(&"Head").origin-rest.origin
		var cap:=CapsuleShape3D.new();cap.radius=.045;cap.height=maxf(.095,v.length()+.01);shape=cap
		model_shape=Transform3D(_axis_basis(v),rest.origin+v*.5)
		swing=25.0;twist=25.0
	elif name_==&"Head":
		var cap:=CapsuleShape3D.new();cap.radius=.082;cap.height=.205;shape=cap
		model_shape=Transform3D(Basis.IDENTITY,rest.origin+Vector3(0,.075,-.02))
		swing=30.0;twist=38.0
	elif key.ends_with("UpperArm") or key.ends_with("LowerArm") or key.ends_with("UpperLeg") or key.ends_with("LowerLeg"):
		var side:="Left" if key.begins_with("Left") else "Right"
		var next:=&"LeftHand"
		var radius:=.052
		if key.ends_with("UpperArm"):
			next=StringName(side+"LowerArm");radius=.061;swing=72.0;twist=60.0
		elif key.ends_with("LowerArm"):
			next=StringName(side+"Hand");radius=.046;hinge=true
		elif key.ends_with("UpperLeg"):
			next=StringName(side+"LowerLeg");radius=.083;swing=55.0;twist=35.0
		else:
			next=StringName(side+"Foot");radius=.061;hinge=true
		var v:=_rest(next).origin-rest.origin
		var cap:=CapsuleShape3D.new();cap.radius=radius;cap.height=maxf(radius*2.0,v.length()-.018);shape=cap
		model_shape=Transform3D(_axis_basis(v),rest.origin+v*.5)
		if hinge:
			var ancestor:=_rig.get_bone_parent(_rig.find_bone(name_))
			var prev:=rest.origin-_rig.get_bone_global_rest(ancestor).origin
			# Actual rest joint plane defines the hinge. Near-straight legs
			# use their canonical lateral X axis rather than arbitrary Euler.
			# Test the rest-plane angle BEFORE normalization: normalizing a near-zero
			# cross product makes the old degeneracy check always pass, turning tiny
			# rest-pose noise into an arbitrary unit hinge axis. Use the actual rest
			# limb direction and a canonical lateral axis for nearly straight legs.
			var plane:=prev.normalized().cross(v.normalized())
			var axis:=plane.normalized() if plane.length_squared()>=.01 else Vector3.RIGHT
			joint_basis=_hinge_basis(axis,v)
			# Positive bend follows the actual imported rest plane. Elbows
			# are already flexed in A-pose; knees are nearly straight.
			lower_limit=-40.0 if key.ends_with("LowerArm") else -12.0
			upper_limit=105.0 if key.ends_with("LowerArm") else 125.0
	elif key.ends_with("Hand"):
		var box:=BoxShape3D.new();box.size=Vector3(.084,.145,.054);shape=box
		model_shape=Transform3D(rest.basis,rest.origin+rest.basis.y*.071)
		swing=30.0;twist=30.0
	elif key.ends_with("Foot"):
		var box:=BoxShape3D.new();box.size=Vector3(.105,.065,.205);shape=box
		model_shape=Transform3D(Basis.IDENTITY,rest.origin+Vector3(0,.005,-.065))
		swing=26.0;twist=20.0
	else:return null
	var pb:=PhysicalBone3D.new()
	pb.name="Passive_"+key
	pb.mass=float(MASSES[name_])
	pb.friction=.74
	pb.bounce=0.0
	pb.linear_damp=1.2
	pb.angular_damp=5.0
	pb.collision_layer=0
	pb.collision_mask=0
	pb.can_sleep=true
	_sim.add_child(pb)
	pb.set("bone_name",name_)
	if pb.get_bone_id()!=_rig.find_bone(name_):
		pb.queue_free()
		return null
	pb.body_offset=rest.affine_inverse()*model_shape
	# Joint origin lies at the actual named bone origin; set joint frame in
	# body-local coordinates, not in global coordinates.
	pb.joint_offset=model_shape.affine_inverse()*Transform3D(joint_basis,rest.origin)
	if name_==&"Hips":
		pb.joint_type=PhysicalBone3D.JOINT_TYPE_NONE
	elif hinge:
		pb.joint_type=PhysicalBone3D.JOINT_TYPE_HINGE
		pb.set("joint_constraints/angular_limit_enabled",true)
		pb.set("joint_constraints/angular_limit_lower",lower_limit)
		pb.set("joint_constraints/angular_limit_upper",upper_limit)
		pb.set("joint_constraints/angular_limit_bias",.3)
		pb.set("joint_constraints/angular_limit_softness",.9)
	else:
		pb.joint_type=PhysicalBone3D.JOINT_TYPE_CONE
		pb.set("joint_constraints/swing_span",swing)
		pb.set("joint_constraints/twist_span",twist)
		pb.set("joint_constraints/bias",.15)
		pb.set("joint_constraints/softness",.55)
	var collision:=CollisionShape3D.new()
	collision.shape=shape
	pb.add_child(collision)
	return pb

func is_active()->bool:
	# Keep the logical event locked even if an external visual LOD change
	# unexpectedly invalidates the simulated skeleton. Explicit safe reset
	# remains the only exit; never resume gameplay with a disabled capsule.
	return _active

func segment_count()->int:return _bones.size()

func total_mass()->float:
	var sum:=0.0
	for pb in _bones.values():
		if is_instance_valid(pb):sum+=pb.mass
	return sum

func activate(initial_velocity:Vector3=Vector3.ZERO,impulse:Vector3=Vector3.ZERO)->bool:
	if _active or not is_instance_valid(_body) or not _body.is_inside_tree() or not is_instance_valid(_hero):return false
	if Engine.get_physics_frames()<=_reset_frame:return false
	if Engine.physics_ticks_per_second!=60 or not initial_velocity.is_finite() or not impulse.is_finite() or initial_velocity.length()>MAX_INITIAL_SPEED or impulse.length()>MAX_EVENT_IMPULSE:return false
	# Never re-use a previously simulated set of physics bodies/joints after
	# a checkpoint. Some backends retain solver warm-start/contact state.
	if not is_instance_valid(_sim) or _hero.get_character_skeleton()!=_rig:
		var hero_ref:=_hero
		var body_ref:=_body
		if not configure(hero_ref,body_ref):return false
	# A held physical prop or scripted dialogue must be explicitly released
	# by their owner before the full passive event, not silently unsynchronised.
	if bool(_hero.get("_dialogue_pose")):return false
	for child in _rig.get_children():
		if child is SkeletonModifier3D and child.name=="InteractionRightArm" and child.active:return false
	_modifier_states.clear()
	for child in _rig.get_children():
		if child is SkeletonModifier3D and child!=_sim:_modifier_states[child]=child.active
	_first_person=bool(_hero.is_first_person())
	_hero.set_first_person(false)
	_hero_process=_hero.is_processing()
	_hero.set_process(false)
	_tree_active=is_instance_valid(_animation_tree) and _animation_tree.active
	if is_instance_valid(_animation_tree):_animation_tree.active=false
	for child in _modifier_states:
		if is_instance_valid(child):child.active=false
	if is_instance_valid(_body):
		_body_layer=_body.collision_layer
		_body_mask=_body.collision_mask
		_body.velocity=Vector3.ZERO
		_body.collision_layer=0
		_body.collision_mask=0
		_sim.physical_bones_add_collision_exception(_body.get_rid())
	for pb in _bones.values():
		# Deliberately disable self-collision in this first-pass passive
		# skeleton. Adjacent capsule overlap cannot explosively repel limbs;
		# contact with physical world/floor (mask1) remains real.
		pb.collision_layer=RAGDOLL_LAYER
		pb.collision_mask=WORLD_MASK
	_sim.active=true
	_sim.physical_bones_start_simulation()
	_active=_sim.is_simulating_physics()
	if not _active:
		_sim.active=false
		for pb in _bones.values():
			pb.collision_layer=0
			pb.collision_mask=0
		_restore_controller()
		_discard_simulator()
		_reset_frame=Engine.get_physics_frames()
		return false
	_start_hips=get_hips_world()
	_parent_anchors.clear()
	for name_ in _parent_bones:
		var pb:PhysicalBone3D=_bones[name_]
		var parent:PhysicalBone3D=_bones[_parent_bones[name_]]
		var anchor:=pb.global_transform*pb.joint_offset.origin
		_parent_anchors[name_]=parent.to_local(anchor)
	for pb in _bones.values():
		pb.linear_velocity=initial_velocity
		pb.angular_velocity=Vector3.ZERO
	_remaining_impulse=MAX_EVENT_IMPULSE
	if impulse.length_squared()>.0001:apply_impulse(&"Chest",impulse)
	return true

func apply_impulse(name_:StringName,impulse:Vector3)->bool:
	if not is_active() or not is_instance_valid(_sim) or not _sim.is_simulating_physics() or not _bones.has(name_) or not is_instance_valid(_bones[name_]) or not impulse.is_finite() or impulse.length()>_remaining_impulse+.0001:return false
	var pb:PhysicalBone3D=_bones[name_]
	pb.apply_central_impulse(impulse)
	_remaining_impulse=maxf(0.0,_remaining_impulse-impulse.length())
	return true

func get_hips_world()->Vector3:
	if not _active and is_instance_valid(_rig):return _rig.to_global(_rig.get_bone_global_pose(_rig.find_bone(&"Hips")).origin)
	if not _bones.has(&"Hips"):return Vector3.ZERO
	var pb:PhysicalBone3D=_bones[&"Hips"]
	if not is_instance_valid(pb):return Vector3.ZERO
	return (pb.global_transform*pb.body_offset.affine_inverse()).origin

func metrics()->Dictionary:
	var finite:=true
	var speed:=0.0
	var angular_speed:=0.0
	var min_center_y:=INF
	var min_surface_y:=INF
	var joint_gap:=0.0
	var simulated:=0
	for pb in _bones.values():
		if not is_instance_valid(pb):finite=false;continue
		finite=finite and pb.global_transform.is_finite() and pb.linear_velocity.is_finite() and pb.angular_velocity.is_finite()
		speed=maxf(speed,pb.linear_velocity.length())
		angular_speed=maxf(angular_speed,pb.angular_velocity.length())
		min_center_y=minf(min_center_y,pb.global_position.y)
		for child in pb.get_children():
			if child is CollisionShape3D:
				var ct:Transform3D=child.global_transform
				var support:=0.0
				if child.shape is BoxShape3D:
					var half:Vector3=child.shape.size*.5
					support=absf(ct.basis.x.y)*half.x+absf(ct.basis.y.y)*half.y+absf(ct.basis.z.y)*half.z
				elif child.shape is CapsuleShape3D:
					support=child.shape.radius+maxf(0.0,child.shape.height*.5-child.shape.radius)*absf(ct.basis.y.normalized().y)
				min_surface_y=minf(min_surface_y,ct.origin.y-support)
		if pb.is_simulating_physics():simulated+=1
	for name_ in _parent_anchors:
		var pb:PhysicalBone3D=_bones[name_]
		var parent:PhysicalBone3D=_bones[_parent_bones[name_]]
		if not is_instance_valid(pb) or not is_instance_valid(parent):finite=false;continue
		var pa:=parent.to_global(_parent_anchors[name_])
		var ca:=pb.to_global(pb.joint_offset.origin)
		joint_gap=maxf(joint_gap,pa.distance_to(ca))
	return {"active":is_active(),"segments":_bones.size(),"simulated":simulated,"mass":total_mass(),"finite":finite,"max_speed":speed,"max_angular_speed":angular_speed,"min_center_y":min_center_y,"min_surface_y":min_surface_y,"max_joint_anchor_gap":joint_gap,"hips":get_hips_world(),"hips_displacement":get_hips_world().distance_to(_start_hips)}

func _safe_capsule_fits(at:Transform3D)->bool:
	if not at.is_finite() or at.basis.y.normalized().dot(Vector3.UP)<.98:return false
	if not is_instance_valid(_body) or not _body.is_inside_tree():return false
	var excluded:Array[RID]=[_body.get_rid()]
	for pb in _bones.values():
		if is_instance_valid(pb):excluded.append(pb.get_rid())
	var tested:=false
	for child in _body.find_children("*","CollisionShape3D",true,false):
		var collision:=child as CollisionShape3D
		if collision.shape==null or collision.disabled:continue
		var query:=PhysicsShapeQueryParameters3D.new()
		query.shape=collision.shape
		query.transform=at*_body.global_transform.affine_inverse()*collision.global_transform
		query.collision_mask=_body_mask
		query.exclude=excluded
		query.collide_with_areas=false
		query.margin=.005
		tested=true
		if not _body.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():return false
	return tested

func stop_for_reset(safe_transform:Transform3D)->bool:
	# Explicit checkpoint/respawn only; never pretend this is a physical
	# recovery or get-up animation. Refuse occupied respawn capsules.
	if not is_active() or not _safe_capsule_fits(safe_transform):return false
	if is_instance_valid(_sim):
		_sim.physical_bones_stop_simulation()
		_sim.active=false
	for pb in _bones.values():
		if not is_instance_valid(pb):continue
		pb.collision_layer=0
		pb.collision_mask=0
		pb.linear_velocity=Vector3.ZERO
		pb.angular_velocity=Vector3.ZERO
	_active=false
	_remaining_impulse=0.0
	_body.global_transform=safe_transform
	_body.velocity=Vector3.ZERO
	_hero.global_transform=safe_transform
	_restore_controller()
	# Detach immediately from the skeleton/physics space, then allow Godot
	# to free old RIDs at its normal safe point. The next event builds fresh.
	_discard_simulator()
	_reset_frame=Engine.get_physics_frames()
	return true

func _restore_controller()->void:
	if is_instance_valid(_body):
		_body.collision_layer=_body_layer
		_body.collision_mask=_body_mask
		_body.velocity=Vector3.ZERO
		if is_instance_valid(_sim):_sim.physical_bones_remove_collision_exception(_body.get_rid())
	if is_instance_valid(_hero):
		_hero.set_first_person(_first_person)
		_hero.set_process(_hero_process)
		if _hero.has_method("reset_contacts"):_hero.reset_contacts()
		if is_instance_valid(_animation_tree):_animation_tree.active=_tree_active
		if _tree_active and _hero.has_method("update_motion"):
			_hero.update_motion(Vector2.ZERO,.25,false,true,0.0)
			_hero.clear_action()
			var playback:=_animation_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
			if playback!=null:
				playback.start(&"Locomotion",true)
				_animation_tree.advance(0.0)
	for child in _modifier_states:
		if is_instance_valid(child):child.active=_modifier_states[child]
	_modifier_states.clear()

func _discard_simulator()->void:
	# The simulator must already be stopped and its collision masks zero.
	# remove_child exits all PhysicalBone3D nodes from the physics space
	# immediately; queue_free handles lifetime without a synchronous RID free.
	if is_instance_valid(_sim):
		_sim.active=false
		var owner:=_sim.get_parent()
		if is_instance_valid(owner):owner.remove_child(_sim)
		_sim.queue_free()
	_sim=null
	_bones.clear()
	_parent_bones.clear()
	_parent_anchors.clear()

func _clear_inactive()->void:
	if _active:return
	_discard_simulator()
	_rig=null
	_hero=null
	_body=null
	_animation_tree=null

func dispose()->bool:
	if _active:return false # no implicit unsafe recovery
	_clear_inactive()
	return true

