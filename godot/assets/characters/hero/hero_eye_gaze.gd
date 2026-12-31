extends SkeletonModifier3D
## Tiny, synchronized conjugate gaze shifts after the authored animation.
## Eye rotations are in head/skeleton axes, not a second independent head.
var eye_ids: Array[int]=[]
var head_id := -1
var _rest_head_inverse := Basis.IDENTITY
var _phase := 0.0
var _look := Vector2.ZERO
var _wanted := Vector2.ZERO
var _next := 1.8
var _rng := RandomNumberGenerator.new()
func _ready() -> void:
	_rng.seed=673192
	var s:=get_skeleton()
	if s==null:return
	for i in range(s.get_bone_count()):
		var n:=String(s.get_bone_name(i))
		if n=="Head":head_id=i
		if n.begins_with("LeftEye") or n.begins_with("RightEye"):
			eye_ids.append(i)
	if head_id >= 0:
		_rest_head_inverse = s.get_bone_global_rest(head_id).basis.orthonormalized().inverse()
func _process_modification_with_delta(delta:float)->void:
	var s:=get_skeleton()
	if s==null or head_id<0 or eye_ids.size()!=2:return
	_phase+=delta
	if _phase>=_next:
		_wanted=Vector2(_rng.randf_range(-.075,.075),_rng.randf_range(-.035,.035))
		_next=_phase+_rng.randf_range(1.6,4.2)
	_look=_look.lerp(_wanted,1-exp(-18.0*delta))
	var head_basis:=s.get_bone_global_pose(head_id).basis.orthonormalized()
	# Canonical global +Y (up) and +X (right), expressed relative to the head.
	var yaw_axis:=head_basis*(_rest_head_inverse*Vector3.UP)
	var pitch_axis:=head_basis*(_rest_head_inverse*Vector3.RIGHT)
	var rotation:=Basis(Quaternion(yaw_axis.normalized(),_look.x))*Basis(Quaternion(pitch_axis.normalized(),_look.y))
	for id in eye_ids:
		var g:=s.get_bone_global_pose(id)
		var parent:=s.get_bone_parent(id)
		if parent<0:continue
		var p:=s.get_bone_global_pose(parent)
		var g_basis:Basis=rotation*g.basis
		var local:=p.basis.inverse()*g_basis
		s.set_bone_pose_rotation(id,local.orthonormalized().get_rotation_quaternion())
