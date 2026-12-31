extends RefCounted
## Training match owner. Uses existing world and camera, and independently
## confirmed visual blade contact instead of proximity/timer damage.
const State=preload("res://combat/duel_state.gd")
const Sweep=preload("res://combat/blade_contact.gd")
const Blade=preload("res://combat/duel_weapon.gd")
const Hud=preload("res://combat/duel_hud.gd")
const Sound=preload("res://combat/duel_sound.gd")
const Iron=preload("res://ui/core/iron_theme.gd")
const DIRS=["left","right","high"]
const NAMES={"left":"Attack_A","right":"Attack_B","high":"Attack_High"}
var game:Node3D
var actor:Node3D
var opponent_body:StaticBody3D
var opponent:Node3D
var state=State.new()
var active:=false
var usable:=false
var locked:=true
var direction:="high"
var selected:=Vector2.ZERO
var difficulty:=1
var _hold:=-1.
var _charged:=false
var _dodge_left:=0.
var _dodge_vector:=Vector2.ZERO
var _cooldown:=.7
var _turns:=0
var _guard_time:=0.
var _tick_count:=0
var _players:Dictionary={}
var _controllers:Dictionary={}
var _swords:Dictionary={}
var _sweeps:Dictionary={}
var _previous:Dictionary={}
var _keys:Dictionary={}
var _phase_cache:Dictionary={}
var _walk_phase:=0.
var _npc_walk_phase:=0.
var _npc_moving:=false
var _npc_shape:CollisionShape3D
var _feedback_serial:=0
var _output:Dictionary={}
var _sound=Sound.new()
var _hud:Control
var _finished_delay:=0.
var _stats:Dictionary={}
var _animation:Script
var _starting_point:Vector3
var _saved_lod:=0
var _npc_distance_lod:=true
var _visual_ready:=false
var _hud_update:=0
var _last_us:=0
var _recent_events:Array=[]
var _reaction_ticks:Dictionary={}
var _parry_ticks:Dictionary={}
var _tick_samples:Array[int]=[]
var _spark:CPUParticles3D
var particle_quality:=2
func set_particle_quality(level:int)->void:
	particle_quality=clampi(level,0,2)
	if not is_instance_valid(_spark):return
	_spark.emitting=false
	_spark.amount=3 if particle_quality==1 else 9
var _debug_label:Label
var _training_name:="Дитрих, наставник"

func setup(host:Node3D)->void:
	game=host
	# Keep legacy screenshot modes and old benchmark comparisons unchanged.
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-") or (arg=="--benchmark" and not "--bench-soak-gameplay" in OS.get_cmdline_user_args()):return
	if not is_instance_valid(game.hero_controller):return
	var p:Vector3=game.city.ground_point(0.,13.35,.02)
	actor=game.city.figure(p,"505964","443d37","b48062",0.0,"watch",true,"watch")
	if not is_instance_valid(actor) or not actor.has_meta("innkeeper_controller"):return
	actor.name="TrainingMentor"
	actor.set_meta("citizen_identity","dietrich_training")
	opponent=actor.get_meta("innkeeper_controller")
	opponent_body=game.interactions.actor_body(actor) as StaticBody3D
	if not is_instance_valid(opponent_body):return
	for c in opponent_body.get_children():
		if c is CollisionShape3D:_npc_shape=c;break
	game.city.box(Vector3(0,2.24,11.99),Vector3(1.76,.34,.06),game.city.paint("554435","wood"))
	game.city.label_at("УЧЕБНЫЙ ДВОР",Vector3(0,2.24,12.035))
	_hud=Hud.new();game.ui_root.add_child(_hud);_hud.configure({"opponent_name":_training_name,"font":Iron.SANS,"reduced_motion":game.prefs.reduced_motion})
	_sound.setup(game)
	_setup_sparks()
	_starting_point=actor.global_position
	_animation=load("res://combat/duel_animation.gd")
	usable=_animation!=null
	_install_input()
	if "--duel-debug" in OS.get_cmdline_user_args():
		_debug_label=Iron.label(13,Iron.MUTED);_debug_label.position=Vector2(12.,112.);_debug_label.mouse_filter=Control.MOUSE_FILTER_IGNORE;game.ui_root.add_child(_debug_label);_debug_label.hide()
func _install_input()->void:
	for row in [["duel_attack",MOUSE_BUTTON_LEFT,JOY_BUTTON_RIGHT_SHOULDER],["duel_guard",MOUSE_BUTTON_RIGHT,JOY_BUTTON_LEFT_SHOULDER],["duel_focus",MOUSE_BUTTON_MIDDLE,JOY_BUTTON_RIGHT_STICK]]:
		var id:StringName=row[0]
		if not InputMap.has_action(id):
			InputMap.add_action(id)
			var m:=InputEventMouseButton.new();m.button_index=row[1];InputMap.action_add_event(id,m)
			var j:=InputEventJoypadButton.new();j.button_index=row[2];InputMap.action_add_event(id,j)
	for row in [["duel_dodge",KEY_SPACE],["duel_select",KEY_ALT]]:
		var id:StringName=row[0]
		if not InputMap.has_action(id):
			InputMap.add_action(id);var k:=InputEventKey.new();k.physical_keycode=row[1];InputMap.action_add_event(id,k)
			if id==&"duel_dodge":
				var j:=InputEventJoypadButton.new();j.button_index=JOY_BUTTON_B;InputMap.action_add_event(id,j)
func show_offer()->void:
	if not usable:
		game.dialogue(_training_name,"УЧЕБНЫЙ ДВОР","Сегодня занятия недоступны.",[["Отойти",game.resume]],actor);return
	var options:Array=[]
	for i in range(3):
		var n:=i
		options.append([["Первый урок","Обычный поединок","Опытный наставник"][i],func():
			game.resume()
			if not begin(n):game.notices.announce("Не удалось начать поединок. Подойдите к наставнику.","УЧЕБНЫЙ ДВОР")])
	options.append(["Уйти",game.resume])
	game.dialogue(_training_name,"УЧЕБНЫЙ ДВОР","Учебный поединок. ЛКМ — короткий удар, удержание — сильный. ПКМ — защита, Alt с мышью — направление, пробел — шаг. V меняет перспективу, средняя кнопка — фиксацию. Esc прекращает тренировку.",options,actor)
func begin(level:int=1)->bool:
	if active or not usable or game.hero.position.distance_to(actor.position)>2.6 or game.interactions.is_holding() or game.campaign.combat.active:return false
	state=State.new()
	difficulty=clampi(level,0,2);locked=true;direction="high";selected=Vector2.ZERO
	_hold=-1.;_charged=false;_dodge_left=0.;_cooldown=.6;_guard_time=0.;_turns=0;_finished_delay=0.;_tick_count=0;_feedback_serial=0
	_stats={"player_hits":0,"opponent_hits":0,"player_parries":0,"opponent_parries":0,"blocks":0,"stagger":0,"blocked":0,"samples":0,"tick_us":0,"peak_us":0,"invalid":0}
	_recent_events.clear();_tick_samples.clear();_reaction_ticks={"player":0,"opponent":0};_parry_ticks={"player":0,"opponent":0};_controllers={"player":game.hero_controller,"opponent":opponent}
	_saved_lod=game.hero_controller.get_current_lod()
	_npc_distance_lod=opponent.use_distance_lod
	opponent.use_distance_lod=false
	_players.clear();_swords.clear();_previous.clear();_keys.clear();_phase_cache.clear();_walk_phase=0.;_npc_walk_phase=0.;_npc_moving=false
	_sweeps={"player":Sweep.new(),"opponent":Sweep.new()}
	for side in State.SIDES:
		var c:Node3D=_controllers[side]
		var rig:Skeleton3D=c.get_character_skeleton()
		var p:AnimationPlayer=c.get_animation_player()
		var profile:="hero" if side=="player" else "guard"
		if not is_instance_valid(rig) or not is_instance_valid(p) or not _animation.install(p,rig,profile):
			print("DUEL_ANIMATION_UNAVAILABLE ",side," rig=",is_instance_valid(rig)," player=",is_instance_valid(p))
			_restore_actors();return false
		_players[side]=p
		var tree:AnimationTree=c.get_node("AnimationTree")
		tree.active=false
		c.set_process(false)
		p.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var sword:=Blade.new();game.add_child(sword)
		# Exactly the same transform as the authored visual grip.
		if not sword.setup(rig,_animation.grip_transform(profile)):
			sword.queue_free();_restore_actors();return false
		_swords[side]=sword
		_keys[side]=""
	active=true
	game.hero.velocity=Vector3.ZERO
	game.locomotion.reset(game.hero_model.rotation.y)
	_look(1.)
	_face()
	for side in State.SIDES:
		_pose(side,state.view(side))
		_swords[side].sync(false)
		_previous[side]=_swords[side].points()
	_hud.show_duel(_hud_values())
	_hud.configure({"suppressed":not game.prefs.show_hud})
	game.notices.announce("Учебный поединок","ДИТРИХ")
	return true
func _restore_actors()->void:
	for sword in _swords.values():
		if is_instance_valid(sword):sword.queue_free()
	_swords.clear()
	for side in _controllers:
		var c:Node3D=_controllers[side]
		if not is_instance_valid(c):continue
		var player:AnimationPlayer=c.get_animation_player()
		if is_instance_valid(player):player.stop()
		var tree:AnimationTree=c.get_node_or_null("AnimationTree")
		if is_instance_valid(tree):tree.active=true
		c.set_process(true)
		if side=="player":c.clear_action()
		else:c.play_clip(&"Idle_Breathing",true)
	if is_instance_valid(opponent):opponent.use_distance_lod=_npc_distance_lod
func end(reason:="Тренировка окончена")->void:
	if not active:return
	active=false;_restore_actors();_hud.hide_duel()
	if is_instance_valid(_debug_label):_debug_label.hide()
	_hold=-1.;_dodge_left=0.
	if is_instance_valid(game.hero_controller):game.hero_controller.reset_contacts()
	game.locomotion.reset(game.hero_model.rotation.y)
	game.notices.announce(reason,"УЧЕБНЫЙ ДВОР")
	game.last_prompt=""
func _look(dt:float)->void:
	if not active or not locked:return
	var d:Vector3=actor.global_position-game.hero.global_position
	if Vector2(d.x,d.z).length()>.06:game.yaw=lerp_angle(game.yaw,atan2(-d.x,-d.z),1.-exp(-18.*dt))
	game.pitch=lerpf(game.pitch,-.065,1.-exp(-10.*dt))
func _face()->void:
	var d:Vector3=actor.global_position-game.hero_model.global_position
	if Vector2(d.x,d.z).length()>.06:
		actor.rotation.y=atan2(d.x,d.z)
		if locked:game.hero_model.rotation.y=atan2(-d.x,-d.z)
func handle_input(e:InputEvent)->bool:
	if not active:return false
	if e is InputEventJoypadButton and e.pressed:
		if e.button_index in [JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_RIGHT,JOY_BUTTON_DPAD_UP]:
			direction="left" if e.button_index==JOY_BUTTON_DPAD_LEFT else ("right" if e.button_index==JOY_BUTTON_DPAD_RIGHT else "high");return true
		if e.button_index==JOY_BUTTON_Y:
			game._set_camera_mode(not game.third,true);return true
	if e.is_action_pressed(game.controls.action("pause")):
		end("Вы прекратили тренировку");return true
	if e.is_action_pressed("duel_attack"):
		if _hold<0.:
			_hold=0.;_charged=false
		return true
	if e.is_action_released("duel_attack"):
		if _hold>=0.:
			if _charged:state.release_attack("player")
			else:state.request_attack("player",direction,false)
			_hold=-1.;_charged=false
		return true
	if e.is_action_pressed("duel_guard"):
		state.guard("player",true);return true
	if e.is_action_released("duel_guard"):
		state.guard("player",false);return true
	if e.is_action_pressed("duel_focus"):
		locked=not locked;return true
	if e.is_action_pressed("duel_dodge"):
		if _dodge_left<=0. and state.try_dodge("player"):
			_dodge_vector=Input.get_vector(game.controls.action("move_left"),game.controls.action("move_right"),game.controls.action("move_forward"),game.controls.action("move_backward"),game.controls.deadzone)
			if _dodge_vector.length()<.1:_dodge_vector=Vector2(0,1)
			_dodge_vector=_dodge_vector.normalized();_dodge_left=.23
		return true
	if e is InputEventMouseMotion and Input.is_action_pressed("duel_select"):
		selected=(selected+e.screen_relative).limit_length(90.)
		if selected.length()>24.:
			direction="high" if absf(selected.y)>absf(selected.x) else ("left" if selected.x<0. else "right")
			selected=Vector2.ZERO
		return true
	if e is InputEventMouseMotion and locked:return true
	if e.is_action_pressed(game.controls.action("inventory")) or e.is_action_pressed(game.controls.action("map")) or e.is_action_pressed(game.controls.action("journal")) or e.is_action_pressed(game.controls.action("interact")) or e.is_action_pressed(game.controls.action("inspect")) or e.is_action_pressed(game.controls.action("drop_item")):return true
	return false
func motion_axes(raw:Vector2,dt:float)->Vector2:
	if not active:return raw
	_look(dt)
	if _dodge_left>0.:
		_dodge_left=maxf(0.,_dodge_left-dt)
		return _dodge_vector
	var p:Dictionary=state.view("player")
	return raw if p.state=="idle" else Vector2.ZERO
func walk_speed()->float:return 3.25 if _dodge_left>0. else 1.35
func _clip_for(side:String,v:Dictionary)->String:
	match v.state:
		"windup","active","recovery":return NAMES.get(v.direction,"Attack_A") if _players[side].has_animation("duel/"+str(NAMES.get(v.direction,"Attack_A"))) else "Attack_A"
		"guard":return "Guard"
		"stagger","defeat":return "Stagger" if _players[side].has_animation("duel/Stagger") else "React"
	return "Idle" if _players[side].has_animation("duel/Idle") else "Guard"
func _find_original(p:AnimationPlayer,wanted:String)->String:
	for name in p.get_animation_list():
		if str(name).get_file()==wanted:return str(name)
	return ""
func _pose(side:String,v:Dictionary)->void:
	var clip:="duel/"+_clip_for(side,v)
	if v.state=="guard" and int(_parry_ticks.get(side,0))>0:clip="duel/Parry"
	elif v.state in ["idle","recovery"] and int(_reaction_ticks.get(side,0))>0:clip="duel/React"
	var p:AnimationPlayer=_players[side]
	if side=="player" and v.state=="idle" and game.locomotion.actual_planar_speed>.12:
		var forward:float=game.locomotion.forward_speed;var lateral:float=game.locomotion.strafe_speed
		var wanted:="Walk" if absf(forward)>=absf(lateral) and forward>=0. else ("Walk_Back" if absf(forward)>=absf(lateral) else ("Strafe_Right" if lateral>0. else "Strafe_Left"))
		var existing:=_find_original(p,wanted)
		if not existing.is_empty():clip=existing
	if side=="opponent" and v.state=="idle" and _npc_moving:
		var existing:=_find_original(p,"Walk")
		if not existing.is_empty():clip=existing
	if not p.has_animation(clip):return
	if _keys[side]!=clip:
		p.play(clip,0.0);_keys[side]=clip
	var phase:=0.
	var elapsed:float=maxf(0.,float(_tick_count-int(v.since)))
	var span:float=maxf(1.,float(int(v.until)-int(v.since)))
	var f:=clampf(elapsed/span,0.,1.)
	var attack_start:=.43 if v.direction=="high" else .34
	var attack_end:=.72 if v.direction=="high" else .62
	match v.state:
		"windup":phase=lerpf(0.,attack_start,f)
		"active":phase=lerpf(attack_start,attack_end,f)
		"recovery":phase=lerpf(attack_end,1.,f)
		"guard":phase=.65
		"stagger","defeat":phase=f
		_:phase=fmod(_tick_count/90.,1.) if clip=="duel/Idle" else .15
	# One authoritative fixed-time sample, independent of render FPS.
	if not clip.begins_with("duel/") and side=="player":
		_walk_phase=fmod(_walk_phase+float(game.locomotion.actual_planar_speed)/60./.94,1.)
		phase=_walk_phase
	if not clip.begins_with("duel/") and side=="opponent":
		_npc_walk_phase=fmod(_npc_walk_phase+.85/60./.86,1.)
		phase=_npc_walk_phase
	if clip=="duel/Parry":phase=1.-float(_parry_ticks.get(side,0))/10.
	elif clip=="duel/React":phase=1.-float(_reaction_ticks.get(side,0))/12.
	_phase_cache[side]={"clip":clip,"phase":phase}
	_seek(p,clip,phase)
func _seek(p:AnimationPlayer,clip:String,phase:float)->void:
	p.seek(clampf(phase*p.get_animation(clip).length,0.,maxf(0.,p.get_animation(clip).length-.001)),true)
func _npc_decision(dt:float)->void:
	var o:Dictionary=state.view("opponent")
	_npc_moving=false
	if o.state=="guard":
		_guard_time-=dt
		if _guard_time<=0.:state.guard("opponent",false);_cooldown=.12
		return
	if o.state!="idle":return
	_cooldown-=dt
	var distance:float=actor.global_position.distance_to(game.hero.global_position)
	if distance>1.95 and distance<3.6 and actor.global_position.distance_to(_starting_point)<3.8:
		_npc_moving=_approach(dt)
		return
	if _cooldown>0. or distance>2.25:return
	# The mentor uses its own clock and observed current distance. It never
	# reads the player's queued input, guard press time or attack request.
	_turns+=1
	_cooldown=[.9,.45,.28][difficulty]
	if _turns%4==0 or o.stamina<22:
		state.guard("opponent",true);_guard_time=.65
	else:
		var heavy:bool=_turns%5==0
		if state.request_attack("opponent",DIRS[(_turns-1)%DIRS.size()],heavy) and heavy:state.release_attack("opponent")
func _approach(dt:float)->bool:
	if not is_instance_valid(_npc_shape):return false
	var delta:Vector3=game.hero.global_position-actor.global_position;delta.y=0.
	if delta.length_squared()<.01:return false
	var motion:=delta.normalized()*.85*dt
	var query:=PhysicsShapeQueryParameters3D.new()
	query.shape=_npc_shape.shape;query.transform=_npc_shape.global_transform
	query.motion=motion;query.collision_mask=3;query.exclude=[opponent_body.get_rid()];query.margin=.005
	var space:=actor.get_world_3d().direct_space_state
	var permitted:=space.cast_motion(query)
	if permitted.size()!=2 or permitted[0]<.95:return false
	var next:Vector3=actor.global_position+motion
	next.y=game.city.surface_height(next.x,next.z)+.02
	if absf(next.y-actor.global_position.y)>.07:return false
	actor.global_position=next
	return true

func _contact(side:String,other:String,prev:Array[Vector3],now:Array[Vector3],v:Dictionary,dt:float)->void:
	if v.state!="active":return
	var s=_sweeps[side]
	s.begin_swing(int(v.swing_id))
	if s.resolved():return
	var body:CollisionObject3D=opponent_body if side=="player" else game.hero
	var own:CollisionObject3D=game.hero if side=="player" else opponent_body
	var guards:Array[CollisionObject3D]=[_swords[other].guard_body]
	var exclude:Array[RID]=[own.get_rid(),_swords[side].guard_body.get_rid()]
	var origin:Vector3=(game.hero.global_position if side=="player" else actor.global_position)+Vector3.UP*.95
	var r:Dictionary=s.sweep(game.get_world_3d().direct_space_state,prev[0],prev[1],now[0],now[1],body,guards,exclude,7,dt,.018,origin)
	_stats.samples+=1
	if r.kind=="invalid":_stats.invalid+=1
	if r.kind=="blocked":
		_stats.blocked+=1;_sound.play("wall",r.point if r.point.is_finite() else origin)
	elif r.kind in ["body","guard"]:
		if "--smoke-duel" in OS.get_cmdline_user_args():print("DUEL_CONTACT ",side," ",r.kind," tick=",_tick_count," defender=",state.view(other).state," phase=",_phase_cache[side].phase," gap=",game.hero.global_position.distance_to(actor.global_position))
		var outcome:String=state.contact(side,other,int(v.swing_id),true,r.kind=="guard")
		if outcome!="rejected":
			_sound.play(outcome,r.point if r.point.is_finite() else body.global_position+Vector3.UP)
			if r.kind=="guard" and r.point.is_finite():_sparks(r.point)
func _hud_values()->Dictionary:
	var p:Dictionary=state.view("player");var o:Dictionary=state.view("opponent")
	return {"player_health":p.health/100.,"player_stamina":p.stamina/100.,"player_poise":1.-p.posture/100.,"target_health":o.health/100.,"target_poise":1.-o.posture/100.,"direction":direction}
func _events()->void:
	for event in state.drain_events():
		_recent_events.append(event)
		if _recent_events.size()>120:_recent_events.pop_front()
		if event.type=="contact":
			match event.result:
				"hit":
					_stats[event.attacker+"_hits"]+=1
					_reaction_ticks[event.defender]=12
				"block":_stats.blocks+=1
				"parry":
					_stats[event.defender+"_parries"]+=1
					_parry_ticks[event.defender]=10
					if event.defender=="player":
						_feedback_serial+=1;_hud.update_view({"feedback":"parry","feedback_id":_feedback_serial})
		elif event.type=="state" and event.state=="stagger":
			_stats.stagger+=1
			_feedback_serial+=1
			_hud.update_view({"feedback":"stagger" if event.side=="player" else "target_stagger","feedback_id":_feedback_serial})
func tick(dt:float)->void:
	if not active:return
	if game.opened or game.hero.position.distance_to(_starting_point)>6.:
		end("Тренировка прервана");return
	if not is_instance_valid(game.hero_controller.get_character_skeleton()) or game.hero_controller.get_current_lod()!=_saved_lod:
		end("Тренировка: изменена модель");return
	var started:=Time.get_ticks_usec()
	if _hold>=0.:
		_hold+=dt
		if _hold>=.18 and not _charged:
			_charged=state.request_attack("player",direction,true)
	_npc_decision(dt)
	state.step();_tick_count+=1
	for side in State.SIDES:
		_parry_ticks[side]=maxi(0,int(_parry_ticks[side])-1)
		_reaction_ticks[side]=maxi(0,int(_reaction_ticks[side])-1)
	_face()
	var views:= {"player":state.view("player"),"opponent":state.view("opponent")}
	var last_phases:=_phase_cache.duplicate(true)
	for side in State.SIDES:
		_pose(side,views[side]);_swords[side].sync(views[side].state=="guard")
	for side in State.SIDES:
		var points:Array[Vector3]=_swords[side].points()
		var other:String="opponent" if side=="player" else "player"
		if _previous.has(side):
			var before:Dictionary=last_phases.get(side,{})
			var after:Dictionary=_phase_cache.get(side,{})
			if views[side].state=="active" and not before.is_empty() and before.clip==after.clip:
				# Actual intermediate authored poses, not interpolated hitboxes.
				var p:AnimationPlayer=_players[side]
				var last:Array[Vector3]=_previous[side]
				for j in [1,2]:
					_seek(p,after.clip,lerpf(float(before.phase),float(after.phase),float(j)/2.))
					_swords[side].sync(false)
					var sample:Array[Vector3]=_swords[side].points()
					_contact(side,other,last,sample,views[side],dt*.5)
					last=sample
				points=last
			else:_contact(side,other,_previous[side],points,views[side],dt)
		_previous[side]=points
	_events()
	if _tick_count%3==0:
		_hud.update_view(_hud_values());_hud.configure({"suppressed":not game.prefs.show_hud})
	if _tick_count%10==0 and is_instance_valid(_debug_label):
		var p:Dictionary=state.view("player");var o:Dictionary=state.view("opponent")
		_debug_label.text="DUEL %d · %s %s · %s %s\nSTA %d/%d · POST %d/%d · CCD %d · %d µs"%[_tick_count,p.state,p.direction,o.state,o.direction,p.stamina,o.stamina,p.posture,o.posture,_stats.samples,_last_us]
		_debug_label.show()
	_last_us=Time.get_ticks_usec()-started
	_stats.tick_us+=_last_us;_stats.peak_us=maxi(_stats.peak_us,_last_us)
	if _tick_samples.size()<3600:_tick_samples.append(_last_us)
	if state.view("player").state=="defeat" or state.view("opponent").state=="defeat":
		_finished_delay+=dt
		if _finished_delay>.7:end("Дитрих выиграл поединок" if state.view("player").state=="defeat" else "Вы выиграли учебный поединок")
func snapshot()->Dictionary:
	var measurements:=_stats.duplicate(true)
	if not _tick_samples.is_empty():
		var sorted:=_tick_samples.duplicate();sorted.sort()
		measurements["mean_us"]=float(_stats.tick_us)/maxi(_tick_count,1)
		measurements["p95_us"]=sorted[clampi(ceili(sorted.size()*.95)-1,0,sorted.size()-1)]
	return {"state":state.snapshot(),"stats":measurements,"events":_recent_events.duplicate(true),"active":active}

func _setup_sparks()->void:
	if DisplayServer.get_name()=="headless":return
	_spark=CPUParticles3D.new();_spark.name="DuelContactSparks"
	_spark.emitting=false;_spark.one_shot=true;_spark.amount=3 if particle_quality==1 else 9;_spark.lifetime=.16;_spark.explosiveness=1.
	_spark.direction=Vector3.UP;_spark.spread=78.;_spark.gravity=Vector3(0,-5,0)
	_spark.initial_velocity_min=.6;_spark.initial_velocity_max=1.8
	var mesh:=BoxMesh.new();mesh.size=Vector3(.012,.012,.026)
	var material:=StandardMaterial3D.new();material.albedo_color=Color("#d4ad72");material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material=material;_spark.mesh=mesh
	game.add_child(_spark)
func _sparks(at:Vector3)->void:
	if particle_quality==0 or not is_instance_valid(_spark) or game.prefs.reduced_motion:return
	_spark.global_position=at;_spark.restart();_spark.emitting=true
