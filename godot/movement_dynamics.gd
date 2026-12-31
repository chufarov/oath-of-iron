extends RefCounted
## Camera-relative locomotion intent and collision-authoritative animation signals.
## This does not move a transform or implement any gameplay ability.
## Coordinates: +x right, -z forward, +z backward, y up.

const WALK_FORWARD := 3.35
const WALK_STRAFE := 0.95
const WALK_BACK := 0.95
const SPRINT_FORWARD := 4.65
const SPRINT_STRAFE := 0.95
const SLOW_FORWARD := 0.85
const CROUCH_FORWARD := 0.90
const CROUCH_STRAFE := 0.60
const CROUCH_BACK := 0.70
const ACCELERATION := 18.0
const SPRINT_ACCELERATION := 18.0
const CROUCH_ACCELERATION := 12.0
const BRAKING := 25.0
const AIR_CONTROL := 4.5
const GRAVITY := 17.0
const TURN_RESPONSE := 12.0
const TURN_MAX := 10.5
const MOVE_EPSILON := 0.12

var requested_planar_velocity := Vector3.ZERO
var requested_surface_velocity := Vector3.ZERO
var actual_velocity := Vector3.ZERO
var actual_planar_speed := 0.0
var actual_surface_speed := 0.0
var local_velocity := Vector2.ZERO # x right, y backward
var forward_speed := 0.0
var strafe_speed := 0.0
var turn_rate := 0.0 # signed radians per second
var _last_yaw := 0.0
var _have_yaw := false
var _grounded := false
var _floor_normal := Vector3.UP
var surface_traction := 1.0

## Desired velocity based on camera-relative input. First-person/directional
## mode preserves authored strafe/backward speeds. Free third-person travel
## turns the body into travel and therefore uses the forward gait rate in all
## directions. Analog magnitude and diagonal length are retained.
func desired_velocity(axes: Vector2, camera_yaw: float, sprint: bool, crouch: bool, slow: bool = false, walk_rate: float = 0.0, exploration: bool = false) -> Vector3:
	var stick := axes.limit_length(1.0)
	var can_sprint := sprint and not crouch and not slow and (stick.length_squared() > .01 if exploration else stick.y < -0.1)
	var front := CROUCH_FORWARD if crouch else (SPRINT_FORWARD if can_sprint else (SLOW_FORWARD if slow else (clampf(walk_rate,.85,3.35) if walk_rate>0 else WALK_FORWARD)))
	if exploration:
		return Vector3(stick.x,0.0,stick.y).rotated(Vector3.UP,camera_yaw)*front
	var side := CROUCH_STRAFE if crouch else (SPRINT_STRAFE if can_sprint else WALK_STRAFE)
	var back := CROUCH_BACK if crouch else WALK_BACK
	return Vector3(stick.x * side, 0.0, stick.y * (front if stick.y < 0.0 else back)).rotated(Vector3.UP,camera_yaw)


## While the visible body catches up with a new travel direction, respect the
## authored directional stride budget. Do not propel a back-/side-facing body
## at full run speed: that would demand an un-authored gait for the turn.
## Once aligned this returns the exact requested velocity. It is an ellipse
## in body-local space, not a second application of diagonal input scaling.
static func turning_velocity(target: Vector3, body_yaw: float, crouched: bool, forward_cap: float) -> Vector3:
	if target.length_squared() < .000001:
		return target
	var local := target.rotated(Vector3.UP,-body_yaw)
	var side_limit := CROUCH_STRAFE if crouched else WALK_STRAFE
	var back_limit := CROUCH_BACK if crouched else WALK_BACK
	var longitudinal := maxf(forward_cap,.001) if local.z < 0.0 else back_limit
	# Scale the full-deflection directional ceiling, then apply the original
	# stick magnitude. A half stick remains half speed even during a turn.
	var analog := clampf(target.length()/maxf(forward_cap,.001),.000001,1.0)
	var demand := Vector2(local.x / side_limit,local.z / longitudinal).length()/analog
	if demand <= 1.0:
		return target
	return target / demand

static func floor_tangent(velocity: Vector3, normal: Vector3) -> Vector3:
	if normal.length_squared() < 0.001:
		return Vector3(velocity.x,0.0,velocity.z)
	return velocity.slide(normal.normalized())

## Input to CharacterBody3D.move_and_slide(). Keep horizontal intent and gravity
## separate. The body's floor_constant_speed and floor_snap_length project and
## glue movement onto inclines *once*; applying the tangent here as body velocity
## too would duplicate the engine's projection or create upward impulses.
func step(axes: Vector2, camera_yaw: float, sprint: bool, crouch: bool, body_velocity: Vector3, grounded: bool, floor_normal: Vector3, dt: float, slow: bool = false, walk_rate: float = 0.0, exploration: bool = false, body_yaw: float = 0.0) -> Vector3:
	_grounded = grounded
	_floor_normal = floor_normal.normalized() if grounded and floor_normal.length_squared() > 0.01 else Vector3.UP
	var target := desired_velocity(axes,camera_yaw,sprint,crouch,slow,walk_rate,exploration)
	if exploration and target.length_squared() > .000001:
		# Recover forward limit from the same calibrated mode, independent of
		# analog magnitude, so partial deflection keeps its precise intent.
		var mode_limit := desired_velocity(Vector2(0,-1),0.0,sprint,crouch,slow,walk_rate,true).length()
		target = turning_velocity(target,body_yaw,crouch,mode_limit)
	requested_planar_velocity = target
	var tangent := floor_tangent(target,_floor_normal)
	requested_surface_velocity = tangent.normalized() * target.length() if tangent.length_squared() > 0.000001 else Vector3.ZERO
	var current := Vector3(body_velocity.x,0.0,body_velocity.z)
	# Stronger brake when releasing, reversing or dropping to a slower stance.
	# move_toward is distance-per-second based and cannot overshoot the target.
	var rate := ACCELERATION
	if crouch:
		rate = CROUCH_ACCELERATION
	elif sprint and not slow and (axes.length_squared() > .01 if exploration else axes.y < -0.1):
		rate = SPRINT_ACCELERATION
	if target.length_squared() < 0.001 or current.dot(target) < 0.0 or target.length() < current.length() - 0.01:
		rate = BRAKING
	if grounded:
		rate *= clampf(surface_traction,.74,1.)
	else:
		rate = minf(rate,AIR_CONTROL)
	var safe_dt := maxf(dt,0.0)
	var next := current.move_toward(target,rate*safe_dt)
	var vertical := minf(body_velocity.y,0.0) if grounded else body_velocity.y
	vertical -= GRAVITY*safe_dt
	return Vector3(next.x,vertical,next.z)

## Initialize once on the existing body; no new collider, no teleporting.
func configure_body(body: CharacterBody3D) -> void:
	body.floor_constant_speed = true
	body.floor_snap_length = 0.23
	body.floor_stop_on_slope = true

## Free exploration: idle camera orbit does not turn the body. Travel faces
## the actual collision-resolved movement in all directions with bounded yaw.
## First-person and explicit directional modes preserve camera-facing
## strafe/backward clips and intentional idle turning.
func facing_yaw(current: float, camera_yaw: float, third_person: bool, dt: float, measured_velocity: Vector3 = Vector3.INF, face_movement: bool = false) -> float:
	var motion := actual_velocity if measured_velocity == Vector3.INF else measured_velocity
	var target_yaw := camera_yaw
	if third_person and face_movement:
		if Vector2(motion.x,motion.z).length_squared() < MOVE_EPSILON*MOVE_EPSILON:
			return current
		target_yaw = atan2(-motion.x,-motion.z)
	var delta := angle_difference(current,target_yaw)
	var safe_dt := maxf(0.0,dt)
	var eased := delta * (1.0-exp(-TURN_RESPONSE*safe_dt))
	return current + clampf(eased,-TURN_MAX*safe_dt,TURN_MAX*safe_dt)

## Call after move_and_slide and final body facing; velocity must be the same
## physics frame's get_real_velocity(), not intent or requested body.velocity.
func observe(measured_velocity: Vector3, body_yaw: float, dt: float, grounded: bool = true, floor_normal: Vector3 = Vector3.UP) -> void:
	actual_velocity = measured_velocity
	actual_planar_speed = Vector2(measured_velocity.x,measured_velocity.z).length()
	var tangent := floor_tangent(measured_velocity,floor_normal) if grounded else Vector3(measured_velocity.x,0.0,measured_velocity.z)
	actual_surface_speed = tangent.length()
	var local := Vector3(measured_velocity.x,0.0,measured_velocity.z).rotated(Vector3.UP,-body_yaw)
	local_velocity = Vector2(local.x,local.z)
	forward_speed = -local.z
	strafe_speed = local.x
	turn_rate = angle_difference(_last_yaw,body_yaw)/dt if _have_yaw and dt > 0.00001 else 0.0
	_last_yaw = body_yaw
	_have_yaw = true

func reset(body_yaw: float = 0.0) -> void:
	requested_planar_velocity = Vector3.ZERO
	requested_surface_velocity = Vector3.ZERO
	actual_velocity = Vector3.ZERO
	actual_planar_speed = 0.0
	actual_surface_speed = 0.0
	local_velocity = Vector2.ZERO
	forward_speed = 0.0
	strafe_speed = 0.0
	turn_rate = 0.0
	_last_yaw = body_yaw
	_have_yaw = false
	_grounded = false
	_floor_normal = Vector3.UP
