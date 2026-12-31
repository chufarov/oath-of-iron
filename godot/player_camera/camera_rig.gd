extends RefCounted
## Gameplay camera only. Game owns input yaw/pitch, body motion, cinematic
## ownership and the sole Camera3D. Call update after normal movement physics.
const MIN_DISTANCE := 1.15
const MAX_DISTANCE := 5.25
const WALL_MASK := 1
const BOB_SCALE := .019
var game: Node3D
var settings: RefCounted
var camera: Camera3D
var hero: CharacterBody3D
var _sphere := SphereShape3D.new()
var _overlap := PhysicsShapeQueryParameters3D.new()
var _sweep := PhysicsShapeQueryParameters3D.new()
var _exclude: Array[RID] = []
var _initialized := false
var _third := false
var _blend := 0.0
var _transition_from := 0.0
var _transition_elapsed := 0.0
var _eye_height := 1.63
var _distance := 3.2
var _height := 1.55
var _shoulder := 1.0
var _arm_length := 0.0
var _fov := 72.0
var _phase := 0.0
var _bob := Vector3.ZERO
var _landing:=0.0
var _was_grounded:=false
var _previous_vertical:=0.0
var _last_anchor := Vector3.ZERO
var _first_mask := true
var _collision_distance := INF
var _collision_radius := .18
var _last_safe := Vector3.ZERO
var _recovering := false
var _previous_pose := Vector3.ZERO
var _current_pose := Vector3.ZERO
var _previous_fov := 72.0
var _current_fov := 72.0
var _interpolation_safe := false
var _raw_eye := Vector3.ZERO
var _return_pending := false
var _returning := false
var _return_from := Transform3D.IDENTITY
var _return_lens := 72.
var _return_time := 0.
var _return_weight := 1.0

static func damping_weight(rate:float,dt:float)->float:
	return 1.-exp(-maxf(rate,0.)*maxf(dt,0.))

static func damp_scalar(from:float,to:float,rate:float,dt:float)->float:
	return lerpf(from,to,damping_weight(rate,dt))

func _value(key:StringName,fallback:float)->float:
	if settings==null:return fallback
	var v:Variant=settings.get(key)
	return fallback if v==null else float(v)

func setup(host:Node3D,configuration:RefCounted)->void:
	game=host
	settings=configuration
	camera=game.get("camera") as Camera3D
	hero=game.get("hero") as CharacterBody3D
	_exclude.clear()
	if is_instance_valid(hero):_exclude.append(hero.get_rid())
	for query in [_overlap,_sweep]:
		query.shape=_sphere
		query.collision_mask=WALL_MASK
		query.exclude=_exclude
		query.collide_with_bodies=true
		query.collide_with_areas=false
		query.margin=.01
	reset()

func set_perspective(third:bool)->void:
	if third==_third:return
	_third=third
	_transition_from=_blend
	_transition_elapsed=0.

func zoom(delta:float)->void:
	if settings==null:return
	settings.set("distance",clampf(_value(&"distance",3.2)+delta,MIN_DISTANCE,MAX_DISTANCE))

func swap_shoulder()->void:
	if settings==null:return
	settings.set("shoulder",-1 if _value(&"shoulder",1.)>=0. else 1)

func reset()->void:
	_initialized=false
	_phase=0.
	_bob=Vector3.ZERO
	_landing=0.0
	_was_grounded=false
	_previous_vertical=0.0
	_collision_distance=INF
	_first_mask=true
	_recovering=false
	_interpolation_safe=false
	_return_pending=false
	_returning=false
	_return_weight=1.
	if is_instance_valid(game):
		_third=bool(game.get("third"))
		_blend=1. if _third else 0.
		_transition_from=_blend
		_transition_elapsed=0.

## Called only after cinematic releases the one shared Camera3D. Hold its
## previously valid last frame until the next physics sample proves a path.
## An obstructed path produces an immediate safe gameplay cut instead.
func restore_from(transform:Transform3D,fov:float)->void:
	if not is_instance_valid(camera):return
	reset()
	_return_pending=true
	_return_from=transform
	_return_lens=clampf(fov,35.,105.)
	_return_time=0.
	_return_weight=0.
	camera.global_transform=transform
	camera.fov=_return_lens

## Render-only head masking request. Root changes only hero controller visual
## mode if this differs, without touching persistent game.third or shadows.
func wants_first_person_mask()->bool:return _first_mask

func get_collision_distance()->float:return _collision_distance
func get_collision_radius()->float:return _collision_radius
func get_perspective_blend()->float:return _blend

func _eye_local()->Vector3:
	var controller:=game.get("hero_controller") as Node3D
	if is_instance_valid(controller) and controller.has_method("get_eye_local"):
		return controller.call("get_eye_local")
	return Vector3(0,1.6,0)

func _speed()->float:
	var locomotion:Variant=game.get("locomotion")
	if locomotion!=null:
		var v:Variant=locomotion.get("actual_planar_speed")
		if v!=null:return maxf(0.,float(v))
	var velocity:=hero.get_real_velocity()
	return Vector2(velocity.x,velocity.z).length()

func _space()->PhysicsDirectSpaceState3D:
	return game.get_world_3d().direct_space_state

func _clear_at(point:Vector3)->bool:
	_overlap.transform=Transform3D(Basis.IDENTITY,point)
	_overlap.motion=Vector3.ZERO
	return _space().intersect_shape(_overlap,1).is_empty()

func _safe_length(anchor:Vector3,wanted:Vector3)->float:
	var delta:=wanted-anchor
	var length_:=delta.length()
	if length_<.0001:return 0.
	# cast_motion ignores initial overlaps: validate origin before every sweep.
	if not _clear_at(anchor):return 0.
	_sweep.transform=Transform3D(Basis.IDENTITY,anchor)
	_sweep.motion=delta
	var fraction:=_space().cast_motion(_sweep)
	if fraction.size()<2:return 0.
	var safe:=clampf(float(fraction[0]),0.,1.)*length_
	# Small extra clearance prevents near-plane flicker at exact contact.
	if safe<length_-.001:safe=maxf(0.,safe-.025)
	# Defend against exact contact/tangent discrepancies on backend.
	var direction:=delta/length_
	if not _clear_at(anchor+direction*safe):
		var lo:=0.
		var hi:=safe
		for i in range(6):
			var m:float=(lo+hi)*.5
			if _clear_at(anchor+direction*m):lo=m
			else:hi=m
		safe=maxf(0.,lo-.015)
	return safe

func _safe_anchor(eye:Vector3)->Vector3:
	if _clear_at(eye):return eye
	# Camera sits inside a capsule whose radius is larger than our sphere.
	# A lower point can fit under a low beam if the resting eye does not.
	for dy in [-.08,-.16,-.25,-.36,-.48]:
		var alternate:Vector3=eye+Vector3.UP*dy
		if _clear_at(alternate):return alternate
	return eye

func _set_probe_radius(fov:float)->void:
	# Godot keep_aspect is KEEP_HEIGHT in the game. Circumscribe its near
	# rectangle so neither horizontal corner clips through a nearby wall.
	var viewport_size:=camera.get_viewport().get_visible_rect().size
	var aspect:=clampf(viewport_size.x/maxf(viewport_size.y,1.),.5,3.8)
	var diagonal:=camera.near*tan(deg_to_rad(fov*.5))*sqrt(1.+aspect*aspect)
	_collision_radius=clampf(diagonal+.025,.13,.48)
	_sphere.radius=_collision_radius

func update(dt:float,immediate:=false)->void:
	if not is_instance_valid(game) or not is_instance_valid(hero) or not is_instance_valid(camera) or not camera.is_inside_tree():return
	var safe_dt:=maxf(dt,0.)
	var do_snap:=immediate or not _initialized
	var third_now:=bool(game.get("third"))
	if third_now!=_third:set_perspective(third_now)
	var yaw:=float(game.get("yaw"))
	var pitch:=clampf(float(game.get("pitch")),-1.45,1.45)
	var crouch:=clampf(float(game.get("crouch_amount")),0.,1.)
	var look:=Vector3(0.,sin(pitch),-cos(pitch)).rotated(Vector3.UP,yaw)
	var right:=Vector3.RIGHT.rotated(Vector3.UP,yaw)
	var anchor_local:=_eye_local()
	var raw_eye:=hero.global_position+Vector3.UP*(anchor_local.y-.285*crouch)
	var rate:=clampf(_value(&"smoothing",12.),2.,30.)
	var distance_goal:=clampf(_value(&"distance",3.2),MIN_DISTANCE,MAX_DISTANCE)
	var height_goal:=clampf(_value(&"height",1.55),.85,2.30)
	var shoulder_goal:=1. if _value(&"shoulder",1.)>=0. else -1.
	if _initialized and raw_eye.distance_squared_to(_last_anchor)>9.:do_snap=true
	_last_anchor=raw_eye
	# Exact finite perspective transition, independent of frame partitioning.
	if do_snap:
		_blend=1. if _third else 0.
		_transition_from=_blend
		_transition_elapsed=0.
		_eye_height=raw_eye.y
		_distance=distance_goal
		_height=height_goal
		_shoulder=shoulder_goal
		_bob=Vector3.ZERO
	else:
		var duration:=clampf(_value(&"transition_seconds",.30),.20,.40)
		_transition_elapsed=minf(duration,_transition_elapsed+safe_dt)
		var t:=_transition_elapsed/duration
		var eased:=t*t*(3.-2.*t)
		_blend=lerpf(_transition_from,1. if _third else 0.,eased)
		_eye_height=damp_scalar(_eye_height,raw_eye.y,rate,safe_dt)
		# Cap eye lag so quick steps cannot leave a view buried in a ledge.
		_eye_height=clampf(_eye_height,raw_eye.y-.14,raw_eye.y+.14)
		_distance=damp_scalar(_distance,distance_goal,rate,safe_dt)
		_height=damp_scalar(_height,height_goal,rate,safe_dt)
		_shoulder=damp_scalar(_shoulder,shoulder_goal,rate,safe_dt)
	var speed:=_speed()
	var sprint:=clampf((speed-3.35)/1.30,0.,1.)
	var fp_fov:=clampf(_value(&"fp_fov",72.),55.,100.)
	var tp_fov:=clampf(_value(&"tp_fov",66.),45.,95.)
	var fov_goal:=lerpf(fp_fov,tp_fov,_blend)+(3.5*sprint if _value(&"dynamic_fov",0.)>.5 else 0.)
	_fov=fov_goal if do_snap else damp_scalar(_fov,fov_goal,rate,safe_dt)
	# Use largest current/target near-plane footprint while lens changes.
	_set_probe_radius(maxf(maxf(maxf(_fov,fov_goal),_current_fov),_return_lens if _return_pending or _returning else 0.))
	var anchor:=_safe_anchor(raw_eye)
	if not _clear_at(anchor):
		# Capsule may be briefly invalid during external teleport/world loading.
		# Keep the last clear camera if available instead of placing it in a solid.
		_interpolation_safe=false
		if _initialized and _clear_at(_last_safe):
			_previous_pose=_last_safe
			_current_pose=_last_safe
			_raw_eye=raw_eye
			_apply_pose(_last_safe,_current_fov)
			return
		# No physically valid near-plane sphere can fit in the requested
		# geometry. Leave the prior position untouched, rather than weakening
		# collision safety with a smaller, visually unsafe sphere.
		_initialized=false
		return
	var moving:=clampf(speed/3.35,0.,1.)
	var bob_amount:=clampf(_value(&"bob",0.),0.,1.)
	_phase=fposmod(_phase+safe_dt*speed*2.7,TAU)
	var bob_target:=Vector3(0.,sin(_phase*2.)*BOB_SCALE,0.)*moving*bob_amount
	# Tiny independent landing impulse and gait sway, no random jitter.
	var grounded:=hero.is_on_floor()
	var effects:=clampf(_value(&"shake",0.),0.,1.)
	if not do_snap and grounded and not _was_grounded and _previous_vertical<-.8:
		_landing=minf(.035,absf(_previous_vertical)*.008)
	_was_grounded=grounded
	_previous_vertical=hero.get_real_velocity().y
	_landing*=exp(-12.*safe_dt)
	bob_target+=(right*sin(_phase)*.006*moving-Vector3.UP*_landing)*effects
	_bob=_bob.lerp(bob_target,damping_weight(15.,safe_dt))
	var fp_local:=Vector3(anchor_local.x,0.,anchor_local.z).rotated(Vector3.UP,yaw)
	var damp_y:=Vector3.UP*(_eye_height-raw_eye.y)
	var fp_wanted:=anchor+fp_local+damp_y+_bob
	var shoulder_offset:=right*_shoulder*.48
	# "height" is the desired orbit pivot height above feet, not an
	# extra 1.55 m of camera offset. Retain the old modest raised orbit.
	var tp_wanted:=anchor-look*_distance+Vector3.UP*(_height-anchor_local.y+.43)+shoulder_offset+damp_y
	var wanted:=fp_wanted.lerp(tp_wanted,_blend)
	var safe_length:=_safe_length(anchor,wanted)
	# Optional auto recenter: only when a shoulder shot is blocked and a
	# centered shot opens a significantly longer safe sight-line. Never turn
	# the input yaw or switch the user's shoulder preference automatically.
	if _value(&"auto_correction",1.)>.5 and _blend>.4 and safe_length<(wanted-anchor).length()*.65:
		var centered:=wanted-shoulder_offset*_blend
		var centered_length:=_safe_length(anchor,centered)
		if centered_length>safe_length+.35:
			wanted=centered
			safe_length=centered_length
	var delta:=wanted-anchor
	var target_length:=delta.length()
	_collision_distance=safe_length
	# Shorten immediately on a collision. Unblocked perspective and zoom
	# already have their own damping, so don't double-smooth those.
	var constrained:=safe_length<target_length-.025
	if constrained:_recovering=true
	if do_snap or safe_length<_arm_length:
		_arm_length=safe_length
	elif _recovering:
		_arm_length=minf(safe_length,damp_scalar(_arm_length,safe_length,9.,safe_dt))
		if safe_length-_arm_length<.004:
			_arm_length=safe_length
			if not constrained:_recovering=false
	else:
		_arm_length=safe_length
	if do_snap and not constrained:_recovering=false
	var at:=anchor
	if target_length>.0001:at+=delta/target_length*_arm_length
	if not _clear_at(at):at=anchor
	var present_lens:=_fov
	if _return_pending:
		_return_pending=false
		var path_length:=_return_from.origin.distance_to(at)
		# Direct segment must preserve near plane and line of return. For
		# external third-person cameras, also avoid crossing the hero's body.
		var hero_ground:=Vector3(hero.global_position.x,0.,hero.global_position.z)
		var a:=Vector3(_return_from.origin.x,0.,_return_from.origin.z)
		var b:=Vector3(at.x,0.,at.z)
		var body_clear:=not _third or Geometry3D.get_closest_point_to_segment(hero_ground,a,b).distance_to(hero_ground)>.40
		_returning=body_clear and _clear_at(_return_from.origin) and (path_length<.001 or _safe_length(_return_from.origin,at)>=path_length-.001)
		_return_weight=0. if _returning else 1.
	if _returning:
		var duration:=clampf(_value(&"transition_seconds",.30),.20,.40)
		_return_time=minf(duration,_return_time+safe_dt)
		var r:=_return_time/duration
		_return_weight=r*r*(3.-2.*r)
		var returning_at:=_return_from.origin.lerp(at,_return_weight)
		var previous_at:=_last_safe if _initialized else _return_from.origin
		var segment:=previous_at.distance_to(returning_at)
		if _clear_at(returning_at) and (segment<.001 or _safe_length(previous_at,returning_at)>=segment-.001):
			at=returning_at
			present_lens=lerpf(_return_lens,_fov,_return_weight)
			if r>=1.:_returning=false
		else:
			_returning=false
			_return_weight=1.
	# Physics end-points are collision-authoritative. Presentation can blend
	# these only when the entire segment supports the current near plane.
	_previous_pose=_current_pose if _initialized and not do_snap else at
	_previous_fov=_current_fov if _initialized and not do_snap else present_lens
	_current_pose=at
	_current_fov=present_lens
	_raw_eye=raw_eye
	_interpolation_safe=false
	if _initialized and not do_snap and not constrained:
		var step_length:=_previous_pose.distance_to(at)
		_interpolation_safe=step_length<.0001 or _safe_length(_previous_pose,at)>=step_length-.001
	_last_safe=at
	_first_mask=not _third and _blend<.22 or at.distance_to(raw_eye)<.58
	_initialized=true
	# Always set authoritative pose for legacy physics-only capture runners.
	# Normal render loop calls present() to interpolate safe endpoints.
	_apply_pose(at,present_lens)

func _apply_pose(at:Vector3,lens:float)->void:
	camera.global_position=at
	var yaw:=float(game.get("yaw"))
	var pitch:=clampf(float(game.get("pitch")),-1.45,1.45)
	var look:=Vector3(0.,sin(pitch),-cos(pitch)).rotated(Vector3.UP,yaw)
	# Exact first-person raw yaw/pitch; over-shoulder view converges toward
	# the same world direction as gameplay's actual eye interaction ray.
	var focus:=at.lerp(_raw_eye,_blend)+look*12.
	camera.look_at(focus,Vector3.UP)
	if _returning:
		var rotation:=_return_from.basis.get_rotation_quaternion().slerp(camera.global_transform.basis.get_rotation_quaternion(),_return_weight)
		camera.global_transform=Transform3D(Basis(rotation),at)
	camera.fov=lens

## Optional render-only presentation. Call from game._process while not
## loading, UI-open, cinematic, benchmark or manual capture. No physics
## queries, no competing input smoothing, no global interpolation setting.
func present(_dt:float)->void:
	if not _initialized or not is_instance_valid(camera) or not is_instance_valid(game):return
	var alpha:=clampf(Engine.get_physics_interpolation_fraction(),0.,1.)
	var at:=_previous_pose.lerp(_current_pose,alpha) if _interpolation_safe else _current_pose
	var lens:=lerpf(_previous_fov,_current_fov,alpha) if _interpolation_safe else _current_fov
	_apply_pose(at,lens)
	# Update only visual masking; collision authority stays in physics.
	_first_mask=not _third and _blend<.22 or at.distance_to(_raw_eye)<.58
