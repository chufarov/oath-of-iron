extends SkeletonModifier3D
## Grounded locomotion only. Attach to the visible Hero Skeleton3D.
## All positions are solved in skeleton space. Physics probes and stance
## locks are in world space, independently of the player's yaw or LOD.
@export_flags_3d_physics var ground_mask: int = 1
@export var collision_owner: CollisionObject3D
@export_range(0.01, 0.25, 0.001) var sole_clearance: float = 0.0843
@export var max_distance: float = 18.0
@export var ray_up: float = 0.30
@export var ray_down: float = 0.44
@export var max_step_height: float = 0.25
@export var max_pelvis_drop: float = 0.16
@export var max_lock_drift: float = 0.24
@export var max_slope_degrees: float = 40.0
@export var blend_rate: float = 16.0
@export var pelvis_rate: float = 12.0

const STANCES := {
	"Walk": 0.61, "Slow_Walk": 0.68, "Fast_Walk": 0.56, "Walk_Back": 0.65,
	"Strafe_Left": 0.61, "Strafe_Right": 0.61, "Run": 0.43, "Sprint": 0.37,
	"Crouch_Walk": 0.67, "Crouch_Back": 0.69,
	"Crouch_Strafe_Left": 0.67, "Crouch_Strafe_Right": 0.67,
	"Directional": 0.62,
}
const STATIONARY := ["Idle", "Idle_Breathing", "Crouch"]

class Foot:
	var upper: int
	var lower: int
	var ankle: int
	var toe: int
	var ankle_rest_inverse: Basis
	var knee_rest_direction: Vector3
	var locked: bool = false
	var anchor: Vector3
	var anchor_body: Node3D
	var anchor_local: Vector3
	var weight: float = 0.0
	var last_target: Vector3
	var last_normal: Vector3 = Vector3.UP
	var sample_weight: float = 0.0
	var target_valid: bool = false

var _feet: Array[Foot] = []
var _hips: int = -1
var _root: int = -1
var _rig: Skeleton3D
var _quality: int = 2
var _distance: float = 0.0
var _clip: String = ""
var _phase: float = -1.0
var _grounded: bool = false
var _pelvis: float = 0.0
var _last_world: Vector3
var _have_world: bool = false
var ray_count: int = 0
var solved_count: int = 0

func set_locomotion(clip: String, phase: float, grounded: bool, quality: int = 2, distance: float = 0.0) -> void:
	if _clip != clip:
		for foot in _feet:
			foot.locked = false
			foot.anchor_body = null
	_clip = clip
	_phase = phase
	_grounded = grounded
	_quality = quality
	_distance = distance

func reset_contacts() -> void:
	for foot in _feet:
		foot.locked = false
		foot.anchor_body = null
		foot.weight = 0.0
		foot.target_valid = false
		foot.sample_weight = 0.0
	_pelvis = 0.0
	_have_world = false

func _init_rig() -> bool:
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return false
	if sk == _rig:
		return _hips >= 0 and _feet.size() == 2
	_rig = sk
	_feet.clear()
	_hips = sk.find_bone("Hips")
	_root = sk.find_bone("Root")
	if _root < 0: _root = _hips
	for side in ["Left", "Right"]:
		var foot := Foot.new()
		foot.upper = sk.find_bone(side + "UpperLeg")
		foot.lower = sk.find_bone(side + "LowerLeg")
		foot.ankle = sk.find_bone(side + "Foot")
		foot.toe = sk.find_bone(side + "Toes")
		if mini(foot.upper, mini(foot.lower, foot.ankle)) < 0:
			_feet.clear()
			return false
		if sk.get_bone_parent(foot.lower) != foot.upper or sk.get_bone_parent(foot.ankle) != foot.lower:
			_feet.clear()
			return false
		foot.ankle_rest_inverse = sk.get_bone_global_rest(foot.ankle).basis.inverse()
		foot.knee_rest_direction = sk.get_bone_global_rest(foot.lower).origin - sk.get_bone_global_rest(foot.upper).origin
		_feet.append(foot)
	reset_contacts()
	return _hips >= 0

func _stance(index: int, ankle_height: float, clearance: float) -> float:
	if _clip in STATIONARY:
		return 1.0
	if not STANCES.has(_clip):
		return 0.0
	if _phase < 0.0 or _clip == "Directional":
		# Conservative fallback for a caller without clip time. Ground only
		# near the bottom of the gait arc; never pull high swing feet down.
		return 1.0 - smoothstep(clearance + 0.015, clearance + 0.075, ankle_height)
	var q: float = fposmod(_phase + 0.5 * index, 1.0)
	var end: float = STANCES[_clip]
	if q >= end:
		return 0.0
	# Keep authored heel strike and toe-off at the two support boundaries.
	return smoothstep(0.0, end * 0.14, q) * (1.0 - smoothstep(end * 0.80, end, q))

func _ray(point: Vector3, exclude: Array[RID]) -> Dictionary:
	ray_count += 1
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * ray_up, point - Vector3.UP * ray_down, ground_mask, exclude)
	query.collide_with_areas = false
	var hit: Dictionary = _rig.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var normal: Vector3 = hit.normal
		if normal.dot(Vector3.UP) < cos(deg_to_rad(max_slope_degrees)):
			return {}
	return hit

func _process_modification_with_delta(delta: float) -> void:
	ray_count = 0
	solved_count = 0
	if not _init_rig():
		return
	if is_zero_approx(delta):
		return
	var dt: float = minf(delta, 0.10)
	if not _grounded or _quality < 1 or _distance > max_distance or (not STANCES.has(_clip) and not _clip in STATIONARY):
		reset_contacts()
		return
	var gt: Transform3D = _rig.global_transform
	if _have_world and gt.origin.distance_to(_last_world) > 0.5:
		reset_contacts()
	_last_world = gt.origin
	_have_world = true
	var inv: Transform3D = gt.affine_inverse()
	var up_local: Vector3 = (inv.basis * Vector3.UP).normalized()
	var unit_scale: float = (gt.basis * up_local).length()
	var clearance: float = sole_clearance * unit_scale
	var root_world: Vector3 = gt * _rig.get_bone_global_pose(_root).origin
	# Root bone is at the floor on this rig. Use skeleton origin for fallback
	# if the root is absent (or an animation moves it vertically).
	var root_y: float = gt.origin.y
	if absf(root_world.y - root_y) < 0.10:
		root_y = root_world.y
	var exclude: Array[RID] = []
	if is_instance_valid(collision_owner):
		exclude.append(collision_owner.get_rid())
	var pelvis_target: float = 0.0
	for i in range(2):
		var foot: Foot = _feet[i]
		var ankle_world: Vector3 = gt * _rig.get_bone_global_pose(foot.ankle).origin
		var point: Vector3 = ankle_world - Vector3.UP * clearance
		var stance: float = _stance(i, ankle_world.y - root_y, clearance)
		foot.sample_weight = stance
		if stance <= 0.001:
			foot.locked = false
			foot.anchor_body = null
			foot.weight = move_toward(foot.weight, 0.0, dt * blend_rate * 2.0)
			# Continue smoothing during release; blend old target toward current
			# animation but avoid querying under a lifted swing foot.
			continue
		var sample_point: Vector3 = point
		if foot.locked:
			if is_instance_valid(foot.anchor_body):
				foot.anchor = foot.anchor_body.to_global(foot.anchor_local)
			var drift: Vector3 = foot.anchor - point
			drift.y = 0.0
			if drift.length() > max_lock_drift:
				# Changing heading or a mismatched runtime stride. Release;
				# don't allow knee overextension or huge diagonal leg pulls.
				foot.locked = false
				foot.anchor_body = null
			else:
				sample_point = foot.anchor
		var hit: Dictionary = _ray(sample_point, exclude)
		if hit.is_empty() or absf(float(hit.position.y) - point.y) > max_step_height:
			foot.locked = false
			foot.anchor_body = null
			foot.weight = move_toward(foot.weight, 0.0, dt * blend_rate)
			continue
		var normal: Vector3 = hit.normal.normalized()
		var p: Vector3 = hit.position
		# World-locked during the loaded middle of stance, not at impact.
		# On moving platforms retain contact in the platform's local space.
		if not foot.locked and stance > 0.70 and _quality >= 2:
			foot.locked = true
			foot.anchor = p
			foot.anchor_body = hit.collider as Node3D
			if is_instance_valid(foot.anchor_body):
				foot.anchor_local = foot.anchor_body.to_local(p)
		foot.last_target = p + normal * clearance
		foot.last_normal = normal
		foot.target_valid = true
		foot.weight = move_toward(foot.weight, stance, dt * blend_rate)
		var dy: float = foot.last_target.y - ankle_world.y
		pelvis_target = minf(pelvis_target, dy * stance)
		# Lower pelvis enough to keep both chains reachable when stance
		# locks span farther than nominal leg length on uneven terrain.
		var a: Vector3 = gt * _rig.get_bone_global_pose(foot.upper).origin
		var b: Vector3 = gt * _rig.get_bone_global_pose(foot.lower).origin
		var c: Vector3 = ankle_world
		var reach: float = (a.distance_to(b) + b.distance_to(c)) * 0.985
		var xz: Vector2 = Vector2(a.x - foot.last_target.x, a.z - foot.last_target.z)
		var allowed_vertical: float = sqrt(maxf(0.0, reach * reach - xz.length_squared()))
		pelvis_target = minf(pelvis_target, (allowed_vertical - (a.y - foot.last_target.y)) * stance)
	_pelvis = lerpf(_pelvis, clampf(pelvis_target, -max_pelvis_drop, 0.0), 1.0 - exp(-dt * pelvis_rate))
	var hip_pose: Transform3D = _rig.get_bone_global_pose(_hips)
	hip_pose.origin += inv.basis * Vector3.UP * _pelvis
	_rig.set_bone_global_pose(_hips, hip_pose)
	for foot in _feet:
		if foot.target_valid and foot.weight > 0.001:
			_solve_leg(foot, inv, up_local)

func _solve_leg(foot: Foot, inv: Transform3D, up_local: Vector3) -> void:
	var a_pose: Transform3D = _rig.get_bone_global_pose(foot.upper)
	var b_pose: Transform3D = _rig.get_bone_global_pose(foot.lower)
	var c_pose: Transform3D = _rig.get_bone_global_pose(foot.ankle)
	var a: Vector3 = a_pose.origin
	var b: Vector3 = b_pose.origin
	var c: Vector3 = c_pose.origin
	var ab: Vector3 = b - a
	var bc: Vector3 = c - b
	var lu: float = ab.length()
	var ll: float = bc.length()
	if minf(lu, ll) < 0.001:
		return
	# Blend target position before solving; don't blend rotations in chain
	# independently (would cause a drifting mathematical contact point).
	var target: Vector3 = c.lerp(inv * foot.last_target, foot.weight)
	var diff: Vector3 = target - a
	if diff.length_squared() < 0.00001:
		return
	var axis: Vector3 = diff.normalized()
	# The original animated knee is the pole; preserve its bend direction
	# and avoid an arbitrary left/right flip near full extension.
	var pole: Vector3 = ab - axis * ab.dot(axis)
	if pole.length_squared() < 0.00001:
		var rest_dir: Vector3 = foot.knee_rest_direction
		pole = rest_dir - axis * rest_dir.dot(axis)
	if pole.length_squared() < 0.00001:
		return
	pole = pole.normalized()
	var dist: float = clampf(diff.length(), absf(lu - ll) + 0.01, (lu + ll) * 0.987)
	var x: float = (lu * lu - ll * ll + dist * dist) / (2.0 * dist)
	var y: float = sqrt(maxf(0.0, lu * lu - x * x))
	var new_b: Vector3 = a + axis * x + pole * y
	var new_c: Vector3 = a + axis * dist
	var upper_delta := Quaternion(ab.normalized(), (new_b - a).normalized())
	var lower_delta := Quaternion(bc.normalized(), (new_c - new_b).normalized())
	# change global rotations only, keeping exact original segment lengths.
	a_pose.basis = Basis(upper_delta) * a_pose.basis
	_rig.set_bone_global_pose(foot.upper, a_pose)
	b_pose.origin = new_b
	b_pose.basis = Basis(lower_delta) * b_pose.basis
	_rig.set_bone_global_pose(foot.lower, b_pose)
	# Calibrate sole normal from actual rest pose, not assumed bone axis.
	# Preserve foot yaw and roll when correction is small; full contact
	# aligns the sole to a walkable surface with bounded ankle rotation.
	var normal: Vector3 = (inv.basis * foot.last_normal).normalized()
	var rest_normal: Vector3 = foot.ankle_rest_inverse * up_local
	var old_normal: Vector3 = (c_pose.basis * rest_normal).normalized()
	var full_delta := Quaternion(old_normal, normal)
	var max_ang: float = deg_to_rad(35.0)
	var amount: float = foot.weight * minf(1.0, max_ang / maxf(full_delta.get_angle(), 0.001))
	c_pose.origin = new_c
	c_pose.basis = Basis(Quaternion.IDENTITY.slerp(full_delta, amount)) * c_pose.basis
	_rig.set_bone_global_pose(foot.ankle, c_pose)
	solved_count += 1
