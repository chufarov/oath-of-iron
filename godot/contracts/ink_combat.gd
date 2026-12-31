extends RefCounted
## Isolated fictional contract confrontation. Uses an existing unarmed hero
## animation and actual NPC collision geometry. No NPC attack animation is
## available; a civilian withdraws and flinches, rather than inventing damage.
signal finished(outcome:String)
signal changed
const MAX_HEALTH:=100
const MAX_STAMINA:=100.0
const DAMAGE:=34
const ATTACK_COST:=24.0
const BLOCK_DRAIN:=10.0
const ATTACK_MIN:=.30
const ATTACK_MAX:=.49
const PALM_RADIUS:=.10
const WORLD_AND_NPC_MASK:=3
var game:Node3D
var actor:Node3D
var body:CharacterBody3D
var controller:Node3D
var npc:Node3D
var collider:StaticBody3D
var shape:CollisionShape3D
var active:=false
var health:=MAX_HEALTH
var stamina:=MAX_STAMINA
var hits:=0
var attempts:=0
var last_feedback:="Готов"
var _pending:=false
var _hit_this_attack:=false
var _previous_palm:=Vector3.INF
var _previous_phase:=-1.0
var _attack_watchdog:=0.0
var _blocking:=false
var _reaction:=0.0
var _hesitation:=0.0
var _defeat:=false
var _done:=false
var _react_length:=.7
var _query_sphere:=SphereShape3D.new()

func configure(game_node:Node3D,actor_node:Node3D)->bool:
	if active:return false
	game=game_node;actor=actor_node
	if not is_instance_valid(game) or not is_instance_valid(actor):return false
	body=game.get("hero") as CharacterBody3D
	controller=game.get("hero_controller") as Node3D
	npc=actor.get_meta("innkeeper_controller",null) as Node3D
	if not is_instance_valid(body) or not is_instance_valid(controller) or not is_instance_valid(npc):return false
	if not controller.has_method("get_bound_clips") or not npc.has_method("get_bound_clips"):return false
	var hero_clips:Array=controller.get_bound_clips()
	var npc_clips:Array=npc.get_bound_clips()
	for clip in [&"Attack",&"Block"]:
		if clip not in hero_clips:return false
	for clip in [&"React",&"Walk",&"Idle_Breathing"]:
		if clip not in npc_clips:return false
	for child in actor.get_children():
		if child is StaticBody3D and child.collision_layer&2:
			collider=child
			break
	if not is_instance_valid(collider):return false
	for child in collider.get_children():
		if child is CollisionShape3D and child.shape is CapsuleShape3D and not child.disabled:
			shape=child
			break
	if not is_instance_valid(shape):return false
	_query_sphere.radius=PALM_RADIUS
	var clips:AnimationPlayer=npc.get_animation_player()
	if is_instance_valid(clips):
		for n in clips.get_animation_list():
			if String(n).get_slice("/",String(n).get_slice_count("/")-1)== "React":
				_react_length=clampf(clips.get_animation(n).length,.3,2.)
				break
	return true

func begin()->bool:
	if active or _done or not _valid() or not actor.is_visible_in_tree() or actor.global_position.distance_to(body.global_position)>2.0:return false
	if not _line_clear():return false
	active=true
	health=MAX_HEALTH;stamina=MAX_STAMINA;hits=0;attempts=0
	_hesitation=.95;_reaction=0.;_defeat=false
	last_feedback="Противостояние"
	actor.set_meta("npc_work_clip","")
	changed.emit()
	return true

func owns_actor()->bool:return active
func motion_locked()->bool:return active and (_pending or _blocking)
func is_blocking()->bool:return _blocking

func attack()->bool:
	if not active or _done or _defeat or _pending or _blocking or not _valid() or stamina<ATTACK_COST:return false
	var v:=body.velocity;v.y=0.
	if v.length()>.12:return false # no forced animation over actual movement
	if not controller.play_clip(&"Attack",true):return false
	_pending=true;_hit_this_attack=false;_previous_palm=Vector3.INF;_previous_phase=-1.;_attack_watchdog=0.
	stamina-=ATTACK_COST;attempts+=1;last_feedback="Удар"
	changed.emit()
	return true

func block(held:bool)->void:
	if not active or _defeat or not _valid():return
	if not held:
		if _blocking:
			_blocking=false
			controller.clear_action()
			changed.emit()
		return
	if _blocking or _pending or stamina<1.:return
	var v:=body.velocity;v.y=0.
	if v.length()>.12:return
	if controller.play_clip(&"Block",true):
		_blocking=true
		last_feedback="Защита"
		changed.emit()

func cancel()->void:
	if active:_finish("interrupted")

func tick(delta:float)->void:
	if not active:return
	if not _valid():
		_finish("interrupted");return
	if not is_finite(delta) or delta<=0.:return
	var dt:=minf(delta,.10)
	if _blocking:
		stamina=maxf(0.,stamina-dt*BLOCK_DRAIN)
		if stamina<=.01 or controller.get_current_state()!=&"Block":
			_blocking=false
			controller.clear_action()
	elif not _pending:stamina=minf(MAX_STAMINA,stamina+dt*26.)
	if _pending:_advance_attack(dt)
	_hesitation=maxf(0.,_hesitation-dt)
	if _reaction>0.:
		_reaction=maxf(0.,_reaction-dt)
		# Explicit owner of manual NPC AnimationTree advancement while focused.
		_npc_pose(dt,&"React")
		if _reaction<=0. and _defeat:
			_finish("defeated")
			return
	elif _hesitation>0.:
		_npc_pose(dt,&"Idle_Breathing")
	elif not _defeat:
		var moved:=_withdraw(dt)
		_npc_pose(dt,&"Walk" if moved else &"Idle_Breathing",.72 if moved else 0.)
	changed.emit()

func _valid()->bool:
	return is_instance_valid(actor) and actor.is_inside_tree() and is_instance_valid(body) and body.is_inside_tree() and is_instance_valid(controller) and is_instance_valid(npc) and is_instance_valid(collider) and collider.collision_layer&2 and is_instance_valid(shape) and not shape.disabled

func _palm()->Vector3:
	var rig:Skeleton3D=controller.get_character_skeleton()
	if not is_instance_valid(rig) or rig.get_bone_count()!=57:return Vector3.INF
	var hand:=rig.find_bone(&"RightHand")
	var knuckle:=rig.find_bone(&"RightMiddleProximal")
	if hand<0 or knuckle<0:return Vector3.INF
	return rig.to_global((rig.get_bone_global_pose(hand).origin+rig.get_bone_global_pose(knuckle).origin)*.5)

func _advance_attack(dt:float)->void:
	_attack_watchdog+=dt
	var tree:=controller.get_node_or_null("AnimationTree") as AnimationTree
	var playback:=tree.get("parameters/playback") as AnimationNodeStateMachinePlayback if is_instance_valid(tree) else null
	if not is_instance_valid(playback) or playback.get_current_node()!=&"Attack":
		if _previous_phase>=0. or _attack_watchdog>.16:_end_attack()
		return
	var phase:=playback.get_current_play_position()
	var palm:=_palm()
	if not palm.is_finite() or not is_finite(phase) or phase+0.001<_previous_phase:
		_end_attack();return
	# Imported 0.867s clip: only the measured active forward sweep interval,
	# not preparation, held endpoint, or recovery. Actual animation time,
	# actual skinned skeleton position, and actual collision queries required.
	if not _hit_this_attack and _previous_phase>=0. and phase>=ATTACK_MIN and _previous_phase<=ATTACK_MAX and phase>_previous_phase and _previous_palm.is_finite():
		var a:=clampf((ATTACK_MIN-_previous_phase)/(phase-_previous_phase),0.,1.)
		var b:=clampf((ATTACK_MAX-_previous_phase)/(phase-_previous_phase),0.,1.)
		if b>=a and _line_clear() and _facing() and _sweep_palm(_previous_palm.lerp(palm,a),_previous_palm.lerp(palm,b)):
			_hit_this_attack=true
			health=maxi(0,health-DAMAGE);hits+=1
			_reaction=_react_length
			npc.play_clip(&"React",true)
			last_feedback="Попадание" if health>0 else "Противник повержен"
			if health==0:_defeat=true
	_previous_palm=palm;_previous_phase=phase
	if phase>=playback.get_current_length()-.035 or _attack_watchdog>1.3:_end_attack()

func _end_attack()->void:
	if _pending:
		_pending=false
		if not _hit_this_attack:last_feedback="Промах"
		if is_instance_valid(controller) and controller.get_current_state()==&"Attack":controller.clear_action()
	_previous_palm=Vector3.INF;_previous_phase=-1.

func _facing()->bool:
	var d:=actor.global_position-controller.global_position;d.y=0.
	var forward:=-controller.global_basis.z;forward.y=0.
	return d.length()<=.90 and d.length()>.01 and forward.normalized().dot(d.normalized())>.55

func _line_clear()->bool:
	var a:=body.global_position+Vector3.UP*1.12
	var b:=actor.global_position+Vector3.UP*1.12
	var q:=PhysicsRayQueryParameters3D.create(a,b,WORLD_AND_NPC_MASK,[body.get_rid()])
	var hit:=body.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.get("collider")==collider

func _sweep_palm(a:Vector3,b:Vector3)->bool:
	if a.distance_to(b)>.45:return false # discontinuous pose/teleport, never a hit
	var state:=body.get_world_3d().direct_space_state
	var count:=maxi(1,ceili(a.distance_to(b)/.035))
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=_query_sphere;query.collision_mask=WORLD_AND_NPC_MASK;query.exclude=[body.get_rid()]
	query.collide_with_areas=false
	for i in range(count+1):
		query.transform=Transform3D(Basis.IDENTITY,a.lerp(b,float(i)/float(count)))
		var contacts:=state.intersect_shape(query,12)
		var target_hit:=false;var barrier_hit:=false
		for contact in contacts:
			if contact.get("collider")==collider:target_hit=true
			else:barrier_hit=true
		if target_hit and not barrier_hit:return true
	return false

func _npc_pose(dt:float,clip:StringName,speed:=0.)->void:
	if is_instance_valid(npc):npc.step_npc_pose(dt,clip,0.,0.,speed)

func _withdraw(dt:float)->bool:
	var delta:=actor.global_position-body.global_position;delta.y=0.
	if delta.length()>.01 and delta.length()<2.4:
		var direction:=delta.normalized()
		for angle in [0.,.70,-.70,1.30,-1.30]:
			var heading:=direction.rotated(Vector3.UP,angle)
			var step:=heading*.72*dt
			var state:=actor.get_world_3d().direct_space_state
			var q:=PhysicsShapeQueryParameters3D.new()
			q.shape=shape.shape;q.transform=shape.global_transform;q.motion=step
			q.collision_mask=WORLD_AND_NPC_MASK;q.exclude=[collider.get_rid()]
			q.margin=.005
			var safe:=state.cast_motion(q)
			if safe.size()!=2 or safe[0]<.95:continue
			var candidate:=actor.global_position+step
			var down:=PhysicsRayQueryParameters3D.create(candidate+Vector3.UP*.30,candidate-Vector3.UP*.40,1,[collider.get_rid(),body.get_rid()])
			var ground:=state.intersect_ray(down)
			if ground.is_empty() or (ground.normal as Vector3).y<.85:continue
			candidate.y=(ground.position as Vector3).y+.02
			if absf(candidate.y-actor.global_position.y)>.07:continue
			q.transform.origin+=candidate-actor.global_position;q.motion=Vector3.ZERO
			if not state.intersect_shape(q,1).is_empty():continue
			actor.global_position=candidate
			actor.rotation.y=lerp_angle(actor.rotation.y,atan2(-heading.x,-heading.z),1.-exp(-8.*dt))
			actor.set_meta("rest",actor.rotation.y)
			return true
	return false

func _finish(outcome:String)->void:
	if not active:return
	active=false;_done=true;_pending=false;_blocking=false
	if is_instance_valid(controller):controller.clear_action()
	if is_instance_valid(actor) and outcome=="defeated":actor.set_meta("ink_combat_defeated",true)
	changed.emit()
	finished.emit(outcome)
