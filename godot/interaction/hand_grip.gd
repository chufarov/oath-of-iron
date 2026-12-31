extends RefCounted
## Physical-pose target only. The interaction/physics owner moves the real
## prop after reach_complete() and validates every placement; no parenting of
## a RigidBody to the visual rig, no additional animation tree advance.
const IK=preload("res://interaction/arm_ik.gd")
# Calibrated against actual bare hand, nails and glove skin vertices.
const GRIP := Transform3D(Basis(Vector3(-0.66703232,-0.72592398,-0.16763895),Vector3(-0.56567538,0.34703556,0.74804951),Vector3(-0.48485015,0.59380257,-0.64212059)),Vector3(0.14600483,0.15081801,-0.12925570))
const CARRY := Transform3D(Basis(Vector3(0,1,0),-2.04995504),Vector3(-0.22595905,1.02138862,-0.53277727))
const UPPER_REF:=Basis(Vector3(.71837061,-.62213921,.31126578),Vector3(-.51945659,-.77733700,-.35484054),Vector3(.46271892,.09321806,-.88159042))
const LOWER_REF:=Basis(Vector3(.68878681,-.69151993,.21765266),Vector3(.35555968,.06059536,-.93268713),Vector3(.63178353,.71981122,.28761385))
const UPPER_DIR:=Vector3(-.12906244,-.19313472,-.08816257)
const LOWER_DIR:=Vector3(.08612145,.01467700,-.22590968)
const POLE:=Vector3(-.105,-.093,.087)
const FINGER_ROTATIONS := {
	&"RightThumbDistal":Quaternion(-0.21756864,-0.01881133,0.19003220,0.95718229),
	&"RightThumbProximal":Quaternion(-0.13357095,-0.06578485,0.31969735,0.93574828),
	&"RightThumbMetacarpal":Quaternion(0.08916754,0.27142221,-0.48028725,0.82927883),
	&"RightIndexDistal":Quaternion(0.09500296,-0.05095859,0.14058821,0.98418128),
	&"RightIndexIntermediate":Quaternion(-0.30828306,0.01035430,-0.42194045,0.85253775),
	&"RightIndexProximal":Quaternion(-0.20178765,0.13130362,-0.35384646,0.90378863),
	&"RightMiddleDistal":Quaternion(0.10707524,-0.02322534,0.19041583,0.97557020),
	&"RightMiddleIntermediate":Quaternion(-0.19225122,-0.03345182,-0.47675025,0.85710537),
	&"RightMiddleProximal":Quaternion(-0.27660790,0.23947506,-0.37272558,0.85276920),
	&"RightRingDistal":Quaternion(0.07714655,-0.01947441,0.19472659,0.97762507),
	&"RightRingIntermediate":Quaternion(-0.13742480,-0.01251491,-0.50497860,0.85202962),
	&"RightRingProximal":Quaternion(-0.31696692,0.24768114,-0.33956617,0.85022408),
	&"RightLittleDistal":Quaternion(0.08302157,0.00387586,0.26024181,0.96195972),
	&"RightLittleIntermediate":Quaternion(-0.13425386,-0.01943756,-0.54765570,0.82563394),
	&"RightLittleProximal":Quaternion(-0.36696553,0.21820801,-0.34288311,0.83675128)
}

# Only the authored right arm/fingers are modified. Existing head/gaze,
# FootGrounding, locomotion, skeleton and all other bone tracks are untouched.
class GripModifier extends SkeletonModifier3D:
	var driver:WeakRef
	func _process_modification_with_delta(delta:float)->void:
		var hand=driver.get_ref() if driver!=null else null
		if hand!=null:hand._modify_pose(self,delta)

var _hero:Node3D
var _rig:Skeleton3D
var _holder:Node3D
var _modifier:GripModifier
var _shoulder:=-1
var _upper:=-1
var _lower:=-1
var _hand:=-1
var _fingers:Dictionary={}
var _mode:="idle"
var _carrying:=false
var _valid:=false
var _weight:=0.0
var _target_world:=Transform3D.IDENTITY
var _smoothed_local:=Transform3D.IDENTITY
var _have_smooth:=false
var _last_holder:=Transform3D.IDENTITY
var _lift_remaining:=0.0
var _lift_local:=Transform3D.IDENTITY

func configure(hero_controller:Node3D)->bool:
	if hero_controller==_hero and is_instance_valid(_holder):return _ensure_rig()
	reset()
	if not is_instance_valid(hero_controller) or not hero_controller.has_method("get_character_skeleton"):return false
	_hero=hero_controller
	_holder=Node3D.new()
	_holder.name="InteractionHandTarget"
	_hero.add_child(_holder)
	return _ensure_rig()

func _ensure_rig()->bool:
	if not is_instance_valid(_hero):return false
	var skel:=_hero.get_character_skeleton() as Skeleton3D
	if not is_instance_valid(skel):return false
	if skel==_rig and is_instance_valid(_modifier):return true
	_remove_modifier()
	_rig=skel
	_shoulder=skel.find_bone(&"RightShoulder")
	_upper=skel.find_bone(&"RightUpperArm")
	_lower=skel.find_bone(&"RightLowerArm")
	_hand=skel.find_bone(&"RightHand")
	if mini(_shoulder,mini(_upper,mini(_lower,_hand)))<0 or skel.get_bone_parent(_upper)!=_shoulder or skel.get_bone_parent(_lower)!=_upper or skel.get_bone_parent(_hand)!=_lower:return false
	_fingers.clear()
	for name_ in FINGER_ROTATIONS:
		var id:=skel.find_bone(name_)
		if id<0:return false
		_fingers[id]=FINGER_ROTATIONS[name_]
	_modifier=GripModifier.new()
	_modifier.name="InteractionRightArm"
	_modifier.driver=weakref(self)
	_modifier.active=_mode!="idle" or _weight>.001
	skel.add_child(_modifier)
	_have_smooth=false
	_valid=false
	return true

func _remove_modifier()->void:
	if is_instance_valid(_modifier):
		_modifier.active=false
		_modifier.driver=null
		_modifier.queue_free()
	_modifier=null
	_rig=null

func get_holder_node()->Node3D:
	# Persistent reference target, not a parent for a physical rigidbody.
	return _holder

func get_holder_transform()->Transform3D:
	return _last_holder

func is_holding()->bool:
	return _carrying

func has_valid_pose()->bool:
	return _valid and is_instance_valid(_rig)

func get_weight()->float:
	return _weight

func _upright_unit(prop_world:Transform3D)->bool:
	if not prop_world.is_finite():return false
	var b:=prop_world.basis
	return absf(b.x.length()-1.0)<.025 and absf(b.y.length()-1.0)<.025 and absf(b.z.length()-1.0)<.025 and b.y.normalized().dot(Vector3.UP)>.94 and b.determinant()>.9

func can_reach(prop_world:Transform3D)->bool:
	if not _upright_unit(prop_world) or not _ensure_rig():return false
	var target:=_rig.global_transform.affine_inverse()*prop_world*GRIP.affine_inverse()
	var a:=_rig.get_bone_global_pose(_upper).origin
	var b:=_rig.get_bone_global_pose(_lower).origin
	var c:=_rig.get_bone_global_pose(_hand).origin
	# Standing/waist-height reach only, not a fictional ground-pickup/bend.
	if target.origin.y<.83 or target.origin.y>1.55 or target.origin.x>.08 or target.origin.z>.02:return false
	var expected:=CARRY*GRIP.affine_inverse()
	if target.basis.orthonormalized().get_rotation_quaternion().angle_to(expected.basis.orthonormalized().get_rotation_quaternion())>1.15:return false
	if not IK.solve(a,b,c,target.origin,POLE).is_empty():return true
	# A real small clavicle protraction/lowering can extend reachable space
	# without editing any rest translations or stretching either arm bone.
	var shoulder:=_rig.get_bone_global_pose(_shoulder).origin
	var lift:=_shoulder_rotation(shoulder,a,b,c,target.origin)
	var rotate:=Basis(lift)
	return not IK.solve(shoulder+rotate*(a-shoulder),shoulder+rotate*(b-shoulder),shoulder+rotate*(c-shoulder),target.origin,POLE).is_empty()

static func _shoulder_rotation(shoulder:Vector3,a:Vector3,b:Vector3,c:Vector3,target:Vector3)->Quaternion:
	var reach:=a.distance_to(b)+b.distance_to(c)-.008
	var distance:=a.distance_to(target)
	if distance<=reach-.015:return Quaternion.IDENTITY
	var old:=a-shoulder
	if old.length_squared()<.001:return Quaternion.IDENTITY
	# Rotate the actual clavicle toward the target; bound excursion to 12°.
	var needed:=clampf(distance-(reach-.015),0.0,.045)
	var toward:=old+(target-a).normalized()*needed
	if toward.length_squared()<.0001:return Quaternion.IDENTITY
	var rotation:=Quaternion(old.normalized(),toward.normalized())
	return Quaternion.IDENTITY.slerp(rotation,minf(1.0,deg_to_rad(12.0)/maxf(rotation.get_angle(),.0001)))

func request_grab(prop_world:Transform3D)->bool:
	if not is_instance_valid(_hero) or _hero.get_speed_blend()>.45 or not can_reach(prop_world):return false
	_target_world=prop_world
	_mode="reach"
	_valid=false
	_lift_remaining=0.0
	_modifier.active=true
	return true

func reach_complete(tolerance:float=.08)->bool:
	if _mode!="reach" or not has_valid_pose() or _weight<.995:return false
	var distance:=_last_holder.origin.distance_to(_target_world.origin)
	var angle:=_last_holder.basis.orthonormalized().get_rotation_quaternion().angle_to(_target_world.basis.orthonormalized().get_rotation_quaternion())
	return distance<=clampf(tolerance,.008,.08) and angle<=deg_to_rad(20.0)

func hold()->bool:
	if not reach_complete():return false
	_carrying=true
	_mode="carry"
	# Lift off the actual tabletop first, then draw into the body-relative
	# carry rest. The prop owner still checks the swept real geometry.
	_lift_local=_rig.global_transform.affine_inverse()*_last_holder
	_lift_local.origin.y+=.075
	_lift_remaining=.18
	_valid=false
	return true

func resume_carry()->void:
	if not _carrying:return
	_mode="carry"
	_lift_remaining=0.
	_valid=false

func release()->void:
	_carrying=false
	_mode="idle"
	_valid=false
	_lift_remaining=0.0
	# Callback fades back to the existing authored pose during following ticks.
	if is_instance_valid(_modifier):_modifier.active=_weight>.001

func update(_delta:float)->void:
	# Rebind on graphical LOD swap, without recreating the persistent holder.
	if not is_instance_valid(_hero):return
	if _mode!="idle" or _weight>.001:
		_ensure_rig()
		if is_instance_valid(_modifier):_modifier.active=true

func _modify_pose(mod:GripModifier,delta:float)->void:
	if mod!=_modifier or not is_instance_valid(_rig) or not is_instance_valid(_holder):return
	var dt:=clampf(delta,0.0,.10)
	if dt<.000001:return
	var upper_pose:=_rig.get_bone_global_pose(_upper)
	var lower_pose:=_rig.get_bone_global_pose(_lower)
	var hand_pose:=_rig.get_bone_global_pose(_hand)
	var base_mug:=hand_pose*GRIP
	var target:=base_mug
	var active:=_mode!="idle"
	_weight=move_toward(_weight,1.0 if active else 0.0,dt*4.5)
	if not active and _weight<.0001:
		_have_smooth=false
		_valid=false
		mod.active=false
		return
	if _mode=="reach":
		target=_rig.global_transform.affine_inverse()*_target_world
	elif _mode=="carry":
		target=CARRY
		if _lift_remaining>0.0:
			_lift_remaining=maxf(0.0,_lift_remaining-dt)
			target=_lift_local
	if not _have_smooth:
		_smoothed_local=base_mug
		_have_smooth=true
	_smoothed_local=_smoothed_local.interpolate_with(target,1.0-exp(-14.0*dt))
	var desired_hand:=base_mug.interpolate_with(_smoothed_local,_weight)*GRIP.affine_inverse()
	var shoulder_pose:=_rig.get_bone_global_pose(_shoulder)
	var shoulder_turn:=_shoulder_rotation(shoulder_pose.origin,upper_pose.origin,lower_pose.origin,hand_pose.origin,desired_hand.origin)
	if shoulder_turn.get_angle()>.0001:
		var proposed:=Basis(shoulder_turn)
		var a:=shoulder_pose.origin+proposed*(upper_pose.origin-shoulder_pose.origin)
		var b:=shoulder_pose.origin+proposed*(lower_pose.origin-shoulder_pose.origin)
		var c:=shoulder_pose.origin+proposed*(hand_pose.origin-shoulder_pose.origin)
		if not IK.solve(a,b,c,desired_hand.origin,POLE).is_empty():
			shoulder_pose.basis=proposed*shoulder_pose.basis
			_rig.set_bone_global_pose(_shoulder,shoulder_pose)
			upper_pose=_rig.get_bone_global_pose(_upper)
			lower_pose=_rig.get_bone_global_pose(_lower)
			hand_pose=_rig.get_bone_global_pose(_hand)
	var solution:=IK.solve(upper_pose.origin,lower_pose.origin,hand_pose.origin,desired_hand.origin,POLE)
	if solution.is_empty():
		_valid=false
		return # never stretch, teleport or solve unreachable targets
	var elbow:Vector3=solution.elbow
	var wrist:Vector3=solution.wrist
	var upper_dir:=elbow-upper_pose.origin
	var lower_dir:=wrist-elbow
	var authored_upper:=Basis(Quaternion(UPPER_DIR.normalized(),upper_dir.normalized()))*UPPER_REF
	var authored_lower:=Basis(Quaternion(LOWER_DIR.normalized(),lower_dir.normalized()))*LOWER_REF
	# Retain the original upper/lower twist while entering/exiting, align
	# their longitudinal axes to the analytical endpoints in all cases.
	var original_upper:=Basis(Quaternion((lower_pose.origin-upper_pose.origin).normalized(),upper_dir.normalized()))*upper_pose.basis
	var original_lower:=Basis(Quaternion((hand_pose.origin-lower_pose.origin).normalized(),lower_dir.normalized()))*lower_pose.basis
	upper_pose.basis=original_upper.orthonormalized().slerp(authored_upper.orthonormalized(),_weight)
	_rig.set_bone_global_pose(_upper,upper_pose)
	lower_pose.origin=elbow
	lower_pose.basis=original_lower.orthonormalized().slerp(authored_lower.orthonormalized(),_weight)
	_rig.set_bone_global_pose(_lower,lower_pose)
	hand_pose.origin=wrist
	hand_pose.basis=desired_hand.basis.orthonormalized()
	_rig.set_bone_global_pose(_hand,hand_pose)
	for id in _fingers:
		var original:=_rig.get_bone_pose_rotation(id)
		var grip:Quaternion=_fingers[id]
		_rig.set_bone_pose_rotation(id,original.slerp(grip.normalized(),_weight))
	# Cache from the actual solved wrist. The engine may restore modifier
	# input after updating the skin, so consumers never read the raw arm later.
	_last_holder=_rig.global_transform*_rig.get_bone_global_pose(_hand)*GRIP
	_last_holder.basis=_last_holder.basis.orthonormalized()
	_holder.global_transform=_last_holder
	_valid=active and _weight>=.995 and _last_holder.is_finite()

func reset()->void:
	_remove_modifier()
	if is_instance_valid(_holder):_holder.queue_free()
	_holder=null
	_hero=null
	_mode="idle"
	_carrying=false
	_weight=0.0
	_valid=false
	_have_smooth=false
	_fingers.clear()
