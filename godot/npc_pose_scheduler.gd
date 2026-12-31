extends RefCounted
## Presentation-only NPC scheduler. Logical movement and dialogue must run before
## submit(), every physics tick. No NPC movement, collisions, quests or role state
## are owned here. A skipped result only skips expensive rig/pose writes.
const NEAR_DISTANCE := 8.0
const MEDIUM_DISTANCE := 20.0
const MEDIUM_PERIOD := 1.0 / 20.0
const FAR_PERIOD := 1.0 / 7.5

var _actors: Dictionary = {}
var pose_samples := 0
var skipped_samples := 0

func register_actor(actor: Node3D, stable_key: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = stable_key.hash()
	_actors[actor.get_instance_id()] = {
		"timer": rng.randf_range(0.0, MEDIUM_PERIOD),
		"elapsed": 0.0,
		"phase": rng.randf_range(0.0, TAU),
		"cadence": rng.randf_range(0.94, 1.06),
		"idle_cadence": rng.randf_range(0.90, 1.10),
		"idle_amp": rng.randf_range(0.93, 1.07),
		"movement": 0.0,
		"active": false,
		"initialized": false,
	}

func forget_actor(actor: Node3D) -> void:
	_actors.erase(actor.get_instance_id())

func visual_period(distance_squared: float, priority: bool) -> float:
	if priority or distance_squared <= NEAR_DISTANCE * NEAR_DISTANCE:
		return 0.0
	if distance_squared <= MEDIUM_DISTANCE * MEDIUM_DISTANCE:
		return MEDIUM_PERIOD
	return FAR_PERIOD

func submit(actor: Node3D, delta: float, target_movement: float, active: bool, camera_position: Vector3, priority := false) -> Dictionary:
	var id := actor.get_instance_id()
	if not _actors.has(id):
		register_actor(actor, String(actor.name) + ":" + str(actor.position))
	var state: Dictionary = _actors[id]
	var dt := maxf(delta, 0.0)
	var weight := 1.0 - exp(-10.0 * dt)
	state.movement = lerpf(float(state.movement), clampf(target_movement, 0.0, 1.0), weight)
	# Pose cycle is continuous even while visual updates are deferred. It is not
	# re-started by LOD or by linear interpolation of a route position.
	state.phase = fposmod(float(state.phase) + dt * lerpf(1.40 * float(state.idle_cadence), 6.8 * float(state.cadence), float(state.movement)), TAU * 64.0)
	state.elapsed = float(state.elapsed) + dt
	state.timer = float(state.timer) + dt
	var changed := active != bool(state.active) or not bool(state.initialized)
	state.active = active
	state.initialized = true
	var period := visual_period(actor.global_position.distance_squared_to(camera_position), priority or active)
	if not changed and period > 0.0 and float(state.timer) + 0.000001 < period:
		skipped_samples += 1
		return {}
	var sample_dt := float(state.elapsed)
	state.elapsed = 0.0
	state.timer = fposmod(float(state.timer), period) if period > 0.0 else 0.0
	pose_samples += 1
	return {"movement": float(state.movement), "phase": float(state.phase), "active": active, "dt": sample_dt, "idle_amp": float(state.idle_amp)}

func approach_angle(current: float, target: float, dt: float, speed := 8.0) -> float:
	return lerp_angle(current, target, 1.0 - exp(-speed * maxf(dt, 0.0)))

func clamped_head_yaw(actor: Node3D, target: Vector3, max_yaw := deg_to_rad(48.0)) -> float:
	var dir := target - actor.global_position
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		return 0.0
	var world_yaw := atan2(-dir.x, -dir.z)
	return clampf(wrapf(world_yaw - actor.global_rotation.y, -PI, PI), -max_yaw, max_yaw)
