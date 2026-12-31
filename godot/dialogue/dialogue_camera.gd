extends RefCounted
## Cinematic camera only. Call begin after dialogue starts, tick from physics
## (space state queries), set_speaker only on actual changes, end before resume.
## Never moves the hero, actors, collisions or changes their gameplay state.
var active := false
var camera: Camera3D
var game: Node3D
var actor: Node3D
var hero: Node3D
var saved_transform := Transform3D.IDENTITY
var saved_fov := 72.0
var hero_speaking := false
var emotion := "calm"
var preset := "auto"
var side := 1.0
var _excluded: Array[RID] = []
var _clearance := SphereShape3D.new()
var _goal: Dictionary = {}
var _recheck := 0.0
var _first_cut := true
var _reduced_motion := false
var _blocked := false

func begin(host: Node3D, person: Node3D) -> bool:
	if not is_instance_valid(host) or not is_instance_valid(person):
		return false
	if active and person == actor:
		return true
	if active: end()
	game = host
	actor = person
	camera = game.get("camera") as Camera3D
	hero = game.get("hero") as Node3D
	if camera == null or hero == null or not camera.is_inside_tree() or not actor.is_inside_tree():
		return false
	saved_transform = camera.global_transform
	saved_fov = camera.fov
	hero_speaking = false
	emotion = "calm"
	preset = "auto"
	_clearance.radius = .17
	_excluded.clear()
	_exclude_bodies(hero)
	_exclude_bodies(actor)
	_recheck = 0.0
	_first_cut = true
	_blocked = false
	var settings: Variant = game.get("prefs")
	_reduced_motion = settings != null and bool(settings.get("reduced_motion"))
	# Score both sides once, requiring viable reverse coverage if possible.
	# Thereafter keep this side of the line, regardless of speaking direction.
	var preferred := 1.0 if (camera.global_position-_midpoint()).dot(_lateral()) >= 0. else -1.0
	var best := {}
	var best_score := -INF
	for s in [preferred,-preferred]:
		var npc_shot := _best_shot(false,s)
		if npc_shot.is_empty(): continue
		var hero_shot := _best_shot(true,s)
		var score: float = float(npc_shot.score) + (float(hero_shot.score)*.75 if not hero_shot.is_empty() else -8.0)
		if s == preferred: score += .5
		if score > best_score:
			best_score = score
			best = npc_shot
			side = s
	if best.is_empty():
		return false
	_goal = best
	active = true
	return true

func set_speaker(is_hero: bool, new_emotion: String = "calm", new_preset: String = "auto") -> void:
	if not active: return
	if hero_speaking == is_hero and emotion == new_emotion and preset == new_preset: return
	hero_speaking = is_hero
	emotion = new_emotion
	preset = new_preset
	_recheck = 0.0
	# When covering a new speaker, camera moves only along a checked path;
	# a cut is safer if the previous camera is across a wall or actor.
	_first_cut = true

func end() -> void:
	if active and is_instance_valid(camera):
		camera.global_transform = saved_transform
		camera.fov = saved_fov
		if is_instance_valid(game) and game.has_method("update_view"):
			game.call("update_view")
	active = false
	_goal.clear()
	_excluded.clear()
	game = null
	actor = null
	hero = null
	camera = null

func _exclude_bodies(node: Node) -> void:
	if node is CollisionObject3D:
		_excluded.append((node as CollisionObject3D).get_rid())
	for child in node.get_children():
		_exclude_bodies(child)

func _npc_head() -> Vector3:
	var h := actor.get_meta("head",null) as Node3D
	if is_instance_valid(h) and h.is_inside_tree():
		return h.global_position
	return actor.global_position+Vector3.UP*1.63

func _hero_head() -> Vector3:
	# The calibrated in-game camera eye already includes actual hero rig height
	# and crouch. No dependence on an assumed skeleton bone name.
	if game.has_method("hero_eye"):
		return game.call("hero_eye") as Vector3
	return hero.global_position+Vector3.UP*1.68

func _midpoint() -> Vector3:
	return (_hero_head()+_npc_head())*.5

func _axis() -> Vector3:
	var d := _npc_head()-_hero_head()
	d.y = 0.
	if d.length_squared()<.04:
		d = -hero.global_transform.basis.z
		d.y=0.
	if d.length_squared()<.001: return Vector3.FORWARD
	return d.normalized()

func _lateral() -> Vector3:
	return _axis().cross(Vector3.UP).normalized()

func _clear_ray(a: Vector3,b: Vector3) -> bool:
	if a.distance_squared_to(b)<.0001: return true
	var query := PhysicsRayQueryParameters3D.create(a,b,1,_excluded)
	query.hit_from_inside=true
	return game.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _clear_sphere(at: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape=_clearance
	query.transform=Transform3D(Basis.IDENTITY,at)
	query.collision_mask=1
	query.exclude=_excluded
	query.margin=.01
	return game.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func _body_path_clear(a:Vector3,b:Vector3) -> bool:
	# Character collision RIDs are excluded deliberately to let a camera see
	# their faces. Compensate for camera interpolation by retaining a cylinder
	# of personal space around both standing bodies.
	var start:=Vector3(a.x,0.,a.z)
	var finish:=Vector3(b.x,0.,b.z)
	for person in [hero.global_position,actor.global_position]:
		var ground:=Vector3(person.x,0.,person.z)
		var nearest:=Geometry3D.get_closest_point_to_segment(ground,start,finish)
		if nearest.distance_to(ground)<.39:return false
	return true

func _clear_path(a: Vector3,b: Vector3) -> bool:
	if not _body_path_clear(a,b) or not _clear_sphere(a) or not _clear_sphere(b): return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape=_clearance
	query.transform=Transform3D(Basis.IDENTITY,a)
	query.motion=b-a
	query.collision_mask=1
	query.exclude=_excluded
	query.margin=.01
	var fractions := game.get_world_3d().direct_space_state.cast_motion(query)
	return fractions.size()>=2 and fractions[0]>=.999

func _face_clear(at:Vector3,face:Vector3) -> bool:
	return _clear_ray(at,face) and _clear_ray(at,face-Vector3.UP*.15)

func _best_shot(for_hero: bool, fixed_side: float) -> Dictionary:
	var face := _hero_head() if for_hero else _npc_head()
	var other := _npc_head() if for_hero else _hero_head()
	var toward_listener := _axis() if for_hero else -_axis()
	var lateral := _lateral()*fixed_side
	var side_amounts := [0.55,.76,.35,.93,.12]
	var distances := [1.73,1.43,2.0,1.19,.95]
	if preset=="close" or emotion in ["fear","anger","urgent","sad","tense"]:
		distances=[1.43,1.19,1.73,.95,2.]
	elif preset=="wide" or preset=="two_shot":
		distances=[2.0,1.73,1.43,1.19,.95]
	# Never take a viewpoint from behind the speaker. If very close in a
	# narrow alcove, near-axis framing is allowed instead of crossing line.
	var result := {}
	var best_score := -INF
	if preset=="two_shot":
		for distance in [2.4,2.,1.62,2.8]:
			var center:=_midpoint()
			var at:Vector3=center+lateral*distance+Vector3.UP*.14
			if _clear_sphere(at) and _face_clear(at,face) and _face_clear(at,other):
				return {"position":at,"target":center-Vector3.UP*.18,"face":face,"fov":52.,"score":11.}
	for di in range(distances.size()):
		var distance:float=distances[di]
		for si in range(side_amounts.size()):
			var rank_score:=10.-float(di)*.52-float(si)*.45
			if rank_score+.16<=best_score:continue
			var offset:float=side_amounts[si]
			var forward := sqrt(maxf(0.,1.-offset*offset))
			var at := face+(toward_listener*forward+lateral*offset)*distance+Vector3.UP*.11
			# Avoid clipping through either visible actor, independent of collision
			# layers, since both actor bodies are excluded in the view rays.
			var proximity := Vector2(at.x-other.x,at.z-other.z).length()
			if proximity<.44:continue
			# The listener can obstruct the speaker even though its capsule
			# is excluded from query rays; preserve an unobscured face.
			if Geometry3D.get_closest_point_to_segment(other,at,face).distance_to(other)<.23:continue
			if not _clear_sphere(at) or not _face_clear(at,face): continue
			var target := face-Vector3.UP*(.20 if distance<1.3 else .25)
			var lens := clampf(rad_to_deg(2.*atan(.67/distance)),35.,55.)
			var score:float=rank_score
			if at.distance_to(camera.global_position)<1.3:score+=.16
			if not _clear_ray(at,face-Vector3.UP*.35):score-=1.
			# Prefer a trace through the open air between scene partners.
			# It is not a requirement for exterior scenes with foliage.
			if score>best_score:
				best_score=score
				result={"position":at,"target":target,"face":face,"fov":lens,"score":score}
	# Fallback to the already-existing safe gameplay viewpoint only if the
	# requested speaking face is actually visible and it remains on our side.
	if result.is_empty():
		var at := saved_transform.origin
		if (at-_midpoint()).dot(lateral)>=-.06 and at.distance_to(face)>.75 and Vector2(at.x-other.x,at.z-other.z).length()>=.44 and _clear_sphere(at) and _face_clear(at,face):
			result={"position":at,"target":face-Vector3.UP*.23,"face":face,"fov":clampf(saved_fov,40.,69.),"score":-6.}
	return result

func tick(dt: float) -> void:
	if not active: return
	if not is_instance_valid(actor) or not is_instance_valid(game) or not is_instance_valid(camera):
		end()
		return
	_recheck-=dt
	if _recheck<=0.:
		_recheck=.22
		var next := _best_shot(hero_speaking,side)
		if next.is_empty():
			# Keep a formerly safe frame if the speaker is still visible; no
			# blind move to an obstructed angle and no 180-degree line crossing.
			var face := _hero_head() if hero_speaking else _npc_head()
			var at:=camera.global_position
			if at.distance_to(face)<=.75 or not _clear_sphere(at) or not _face_clear(at,face):
				# No physically valid shot exists on this side: terminate
				# cinematic coverage and hand the original view back.
				end()
				return
			_goal={"position":at,"target":face-Vector3.UP*.23,"face":face,"fov":camera.fov,"score":-6.}
		else:
			_goal=next
			_blocked=false
	if _blocked or _goal.is_empty():return
	var at:Vector3=_goal.position
	var target:Vector3=_goal.target
	var face:Vector3=_goal.face
	var t:=1.-exp(-5.*maxf(dt,0.))
	var next_position:=camera.global_position.lerp(at,t)
	# If moving between two camera points would cross a solid surface or cross
	# the speaker's own body, cut to the checked endpoint instead.
	if _reduced_motion or (_first_cut and camera.global_position.distance_to(at)>2.0) or not _clear_path(camera.global_position,next_position) or not _face_clear(next_position,face):
		camera.global_position=at
		camera.look_at(target,Vector3.UP)
		camera.fov=float(_goal.fov)
	else:
		camera.global_position=next_position
		var desired:=camera.global_transform.looking_at(target,Vector3.UP)
		var current_rotation:=camera.global_transform.basis.get_rotation_quaternion()
		var desired_rotation:=desired.basis.get_rotation_quaternion()
		camera.global_transform=Transform3D(Basis(current_rotation.slerp(desired_rotation,t)),next_position)
		camera.fov=lerpf(camera.fov,float(_goal.fov),t)
	_first_cut=false
