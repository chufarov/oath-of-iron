extends RefCounted
## Logic owns time, intent and actual movement. The existing rig scheduler
## owns presentation only. All persistent state is plain values, not Nodes.
const Brain=preload("res://npc/life_brain.gd")
const Perception=preload("res://npc/perception_memory.gd")
const Navigation=preload("res://npc/navigation.gd")
const GerdWork=preload("res://npc/gerd_work.gd")
var gerd_work:=GerdWork.new()
const IDS=["ger","vendor","watch","rup","porter","cooper","baker"]
var brain:=Brain.new()
var nav:=Navigation.new()
var world:Node3D
var actors:Dictionary={}
var states:Dictionary={}
var runtime:Dictionary={}
var minute:=0.0
var ready:=false
var ticks:=0
var decision_samples:=0
var decision_usec:=0
var max_tick_usec:=0
var social_clock:=0.0
var visit_events:=0
var physical_seconds:=0.0
var _social_pair_cooldown:Dictionary={}
var _wet_weather:=false
var _spots_by_id:Dictionary={}
var _spot_data:Dictionary={}

func setup(host:Node3D)->void:
	world=host
	actors={"ger":host.ger,"vendor":host.vendor,"watch":host.watch,"rup":host.rup}
	for row in host.locals:actors[str(row.key)]=row.actor
	nav.setup(host)
	gerd_work.configure(host.ger)
	for id in IDS:
		_spots_by_id[id]=nav.spots_for(id)
		for k in _spots_by_id[id]:
			if not _spot_data.has(k):_spot_data[k]=nav.get_spot(k)
	minute=host.light_director.get_time()*60.
	var num:=0
	for key in IDS:
		if not actors.has(key):continue
		var actor:Node3D=actors[key]
		var state:=brain.new_state(key)
		var traits:Dictionary=Brain.profile(key).traits
		state["traits"]=traits
		state["relationships"]={}
		for other in state.relations:state.relationships[other]={"trust":float(state.relations[other]),"minute":minute}
		states[key]=state
		runtime[key]={"target":"","decision_cd":.025*num,"decision_elapsed":0.0,"actual":"idle","blocked":0.0,"inactive":false,"arrivals":0,"movement":0.0,"perception":{},"talk":0.0,"partner":"","ban":{},"last_plan":""}
		actor.set_meta("npc_id",key)
		num+=1
	ready=true

func _active(id:String)->bool:
	return actors.has(id) and is_instance_valid(actors[id]) and (actors[id] as Node3D).visible

func suspend_work(actor:Node3D)->void:
	if actor==actors.get("ger"):
		gerd_work.set_active(false)
		actor.set_meta("npc_work_clip","")

func id_for(actor:Node3D)->String:
	return str(actor.get_meta("npc_id","")) if is_instance_valid(actor) else ""

func _interval(distance:float,critical:bool)->float:
	var frequency:=.10 if distance<=15. else (.20 if distance<=40. else (.50 if distance<=100. else 2.0))
	return minf(frequency,.50) if critical else frequency

func _release(actor:Node3D,r:Dictionary)->void:
	nav.release(actor)
	nav.cancel(actor)
	r.target=""
	r.blocked=0.0
	r.actual="idle"

func _pick_target(id:String,actor:Node3D,state:Dictionary,r:Dictionary,hour:float,weather:float)->void:
	var choices:Dictionary={}
	var distances:Dictionary={}
	for k in _spots_by_id.get(id,[]):
		var spot:Dictionary=_spot_data.get(k,{})
		if spot.is_empty() or float(r.ban.get(k,-1.0))>physical_seconds:continue
		if not nav.available(actor,k):continue
		var action:=str(spot.action)
		var dist:=actor.global_position.distance_to(spot.position)
		if not choices.has(action) or dist<float(distances[action]):
			choices[action]=k
			distances[action]=dist
	var previous:=str(r.target)
	var selected:=brain.intent(state,hour,weather,choices.keys(),distances)
	if selected.is_empty():
		_release(actor,r)
		return
	var candidate:=str(choices[selected])
	var rotate_slot:=str(r.actual)==selected and selected in ["work","patrol","supplies"] and float(state.get("action_minutes",0.0))>=float(Brain.DWELL.get(selected,8.0))
	if rotate_slot:
		var alternate:=""
		var best_distance:=INF
		for k in _spots_by_id.get(id,[]):
			if k==previous or not nav.available(actor,k) or float(r.ban.get(k,-1.0))>physical_seconds:continue
			var spot:Dictionary=_spot_data.get(k,{})
			if str(spot.action)!=selected:continue
			var d:=actor.global_position.distance_to(spot.position)
			if d>.45 and d<best_distance:
				best_distance=d
				alternate=k
		if not alternate.is_empty():candidate=alternate
		else:rotate_slot=false
	# Retain valid slot through dwell, including while approaching.
	if not rotate_slot and not previous.is_empty() and not _spot_data.get(previous,{}).is_empty() and str(_spot_data[previous].action)==selected and nav.available(actor,previous) and float(r.ban.get(previous,-1.0))<=physical_seconds:
		candidate=previous
	if candidate!=previous:
		if nav.reserve(actor,candidate):
			nav.cancel(actor)
			r.target=candidate
			r.blocked=0.0
			r.actual="travel"
			r.last_plan=selected
		elif previous.is_empty():r.actual="idle"

func tick(dt:float,player:Vector3,focus:Node3D,camera:Vector3,player_speed:=0.0,player_rid:=RID(),override_minutes:=-1.0)->void:
	if not ready or dt<=0.:return
	var started:=Time.get_ticks_usec()
	ticks+=1
	physical_seconds+=dt
	nav.begin_tick(1600)
	var hour:float=world.light_director.get_time()
	var weather:float=world.light_director.get_weather()
	var sunlight:float=clampf(float(world.lighting.light_energy)/1.2,.12,1.)
	var weather_changed:=(_wet_weather and weather<.45) or (not _wet_weather and weather>.76)
	if weather_changed:_wet_weather=weather>.76
	var factor:float=1440./maxf(60.,float(world.light_director.day_length_minutes)*60.) if world.light_director.advance_clock else 0.0
	var elapsed:float=maxf(0.,override_minutes) if override_minutes>=0.0 else dt*factor
	minute+=elapsed
	var all:Array=[]
	for id in IDS:
		if _active(id):all.append(actors[id])
	for id in IDS:
		if not states.has(id):continue
		var state:Dictionary=states[id]
		var r:Dictionary=runtime[id]
		var actor:Node3D=actors[id]
		if not _active(id):
			if not r.inactive:_release(actor,r)
			r.inactive=true
			continue
		if weather_changed and str(world.lighting_zone_at(actor.global_position+Vector3.UP))=="exterior":
			Perception.record(state,"weather","environment","Началась непогода." if _wet_weather else "Непогода отступила.",minute,.95,.15)
		if r.inactive:
			r.inactive=false
			r.decision_cd=0.0
		# Needs advance only during actual travel/activity, not hoped-for tasks.
		var current_action:=str(r.actual)
		if current_action=="social":current_action="idle"
		if actor==focus or float(r.talk)>0.:current_action="conversation"
		brain.advance(state,elapsed,current_action)
		if actor==focus:
			suspend_work(actor)
			if not str(r.target).is_empty():_release(actor,r)
			r.decision_cd=0.0
			r.movement=0.0
			continue
		r.decision_elapsed=float(r.decision_elapsed)+dt
		r.decision_cd=float(r.decision_cd)-dt
		var critical:bool=Brain.PEOPLE[id].critical
		var distance:=actor.global_position.distance_to(player)
		if float(r.decision_cd)<=0.0:
			var begin:=Time.get_ticks_usec()
			r.decision_cd=maxf(.001,float(r.decision_cd)+_interval(distance,critical))
			var perception_dt:float=r.decision_elapsed
			r.decision_elapsed=0.0
			r.perception=Perception.sample(world,actor,player,player_speed,sunlight,weather,perception_dt,state,player_rid,minute)
			_pick_target(id,actor,state,r,hour,weather)
			decision_samples+=1
			decision_usec+=Time.get_ticks_usec()-begin
		var movement:=0.0
		if not str(r.target).is_empty():
			var spot:Dictionary=_spot_data.get(str(r.target),{})
			if not spot.is_empty():
				var speed:=.93 if id=="porter" else (1.03 if id in ["cooper","baker"] else .90)
				if float(state.needs.fatigue)>65.:speed*=.85
				actor.set_meta("npc_walk_speed",speed)
				var result:Dictionary=nav.advance(actor,spot.position,speed,dt,player,all)
				var status:=str(result.get("status","blocked"))
				movement=clampf(float(result.get("speed",0.0))/maxf(speed,.01),0.,1.)

				if status=="arrived":
					var action:=str(spot.action)
					if r.actual!=action:
						r.arrivals=int(r.arrivals)+1
						visit_events+=1
					r.actual=action
					r.blocked=0.0
					if spot.get("facing") is float or spot.get("facing") is int:
						actor.rotation.y=lerp_angle(actor.rotation.y,float(spot.facing),1.-exp(-5.*dt))
				elif status=="blocked":
					if str(result.get("reason",""))=="planning":
						r.actual="travel"
					else:
						r.actual="idle"
						r.blocked=float(r.blocked)+dt
					if float(r.blocked)>2.0:
						r.ban[str(r.target)]=physical_seconds+5.
						_release(actor,r)
						r.decision_cd=0.0
				else:
					r.actual="travel"
					r.blocked=0.0
		r.movement=movement
		r.talk=maxf(0.,float(r.talk)-dt)
		if movement>.1:r.talk=0.0
		var head:Node3D=actor.get_meta("head")
		var looking:bool=bool(r.perception.get("attention",false))
		var desired_head:=0.0
		# Curiosity only after verified sight, no turn through walls.
		if looking and movement<.10:
			var offset:=player-actor.global_position
			desired_head=clampf(angle_difference(actor.rotation.y,atan2(-offset.x,-offset.z)),-.6,.6)
		if float(r.talk)>0.0 and _active(str(r.partner)) and movement<.1:
			var partner:Node3D=actors[str(r.partner)]
			var offset:=partner.global_position-actor.global_position
			if offset.length_squared()>.1:
				actor.rotation.y=lerp_angle(actor.rotation.y,atan2(-offset.x,-offset.z),1.-exp(-4.*dt))
				desired_head=0.0
		head.rotation.y=lerp_angle(head.rotation.y,desired_head,1.-exp(-8.*dt))
		actor.set_meta("rest",actor.rotation.y)
		if id=="ger":
			var working:bool=str(r.actual)=="work" and movement<.03 and float(r.talk)<=0.
			gerd_work.set_active(working)
			actor.set_meta("npc_work_clip","Clean_Mug" if working else "")
		world.animate_npc_pose(actor,movement,float(r.talk)>0.0,dt,camera,looking)
		if id=="ger":gerd_work.update()
	social_clock+=dt
	if social_clock>=.65:
		social_clock=0.
		_social(focus)
	max_tick_usec=maxi(max_tick_usec,Time.get_ticks_usec()-started)

func _social(focus:Node3D)->void:
	for i in range(IDS.size()):
		var a_id:String=IDS[i]
		if not _active(a_id):continue
		var a:Node3D=actors[a_id]
		var ar:Dictionary=runtime[a_id]
		if a==focus or float(ar.movement)>.1:continue
		for j in range(i+1,IDS.size()):
			var b_id:String=IDS[j]
			if not _active(b_id):continue
			var b:Node3D=actors[b_id]
			var br:Dictionary=runtime[b_id]
			if b==focus or float(br.movement)>.1 or a.global_position.distance_to(b.global_position)>2.5:continue
			if ar.actual!="social" and br.actual!="social":continue
			if Perception.relationship(states[a_id],b_id)<-.35 or Perception.relationship(states[b_id],a_id)<-.35:continue
			var pair:=a_id+":"+b_id
			if float(_social_pair_cooldown.get(pair,-1.))>minute:continue
			# Wait for mutual sight before information actually transfers.
			if not Perception.line_of_sight(world,(a.get_meta("head") as Node3D).global_position,(b.get_meta("head") as Node3D).global_position):continue
			if float(ar.talk)<=0. and float(br.talk)<=0.:
				ar.partner=b_id;br.partner=a_id
				ar.talk=3.0;br.talk=3.0
				# Reserve the pair during turn, rumor transfer next checks.
			if Perception.exchange(world,a,states[a_id],b,states[b_id],minute):
				_social_pair_cooldown[pair]=minute+15.
			elif float(ar.talk)<1.9 and float(ar.talk)>0.0:
				_social_pair_cooldown[pair]=minute+8.

func committed(actor:Node3D,heading:String,label:String,tone:=0.0)->void:
	var id:=id_for(actor)
	if states.has(id):
		Perception.commit_conversation(states[id],"player",heading+": "+label,minute,tone)

func knows_player(id:String)->bool:
	if not states.has(id):return false
	for row in states[id].get("memory",[]):
		if row is Dictionary and row.get("kind")=="conversation" and row.get("source")=="player":return true
	return false

func settled_contract(result:String)->void:
	# Scripted outcome, only actual participants know firsthand. Other
	# residents hear it by direct conversation or the existing quest branch.
	if states.has("ger"):
		Perception.record(states.ger,"contract_resolved","player","Договор с Рупрехтом улажен." if result=="deal" else "Долговая книга передана Герду.",minute,1.,.9)
		Perception.relationship(states.ger,"player",.2,minute)
	if result=="proof" and states.has("watch"):
		Perception.record(states.watch,"guard_record","ger","Герд передал доказательство караулу.",minute,1.,.9)

func snapshot()->Dictionary:
	var copy:Dictionary={}
	for id in states:
		var actor:Node3D=actors[id]
		copy[id]={"state":states[id].duplicate(true),"position":actor.global_position,"yaw":actor.rotation.y,"spot":str(runtime[id].target)}
	return {"version":1,"minute":minute,"people":copy}

func restore(saved:Dictionary,player:=Vector3.INF)->void:
	if int(saved.get("version",0))!=1 or not saved.get("people",{}) is Dictionary:return
	var time_value:float=float(saved.get("minute",minute))
	if is_finite(time_value):minute=clampf(time_value,0.,1.0e8)
	var people:Dictionary=saved.people
	for id in people:
		if not states.has(id) or not people[id] is Dictionary:continue
		var v:Dictionary=people[id]
		var actor:Node3D=actors[id]
		var row:Dictionary=states[id]
		if v.get("state") is Dictionary:
			var persisted:Dictionary=v.state
			if persisted.get("id","")==id and persisted.get("needs") is Dictionary:
				for key in row.needs:
					var num:float=float(persisted.needs.get(key,row.needs[key]))
					if is_finite(num):row.needs[key]=clampf(num,0.,100.)
				for key in ["intent","action","emotion","reason","mood","awareness"]:
					if persisted.get(key) is String:row[key]=str(persisted[key]).left(64)
				for key in ["hold_minutes","elapsed_minutes","action_minutes","alarm","suspicion","last_observed_sprint","last_unknown_noise"]:
					if persisted.get(key) is float or persisted.get(key) is int:
						var n:float=float(persisted[key])
						if is_finite(n):row[key]=clampf(n,0.,1.0e8)
				if persisted.get("memory") is Array:
					row.memory=persisted.memory.slice(0,12).duplicate(true)
				if persisted.get("relationships") is Dictionary:
					row.relationships={}
					for other in persisted.relationships.keys().slice(0,12):
						if persisted.relationships[other] is Dictionary:row.relationships[str(other).left(64)]=persisted.relationships[other].duplicate(true)
		# Never restore removed story actors. Only known safe positions.
		if _active(id) and v.get("position") is Vector3:
			var p:Vector3=v.position
			if p.is_finite() and absf(p.x)<12. and p.z>-23. and p.z<15. and p.y>=-.2 and p.y<1. and nav.can_stand(actor,p) and (player==Vector3.INF or Vector2(player.x-p.x,player.z-p.z).length()>.65):
				actor.global_position=p
				var yaw:float=float(v.get("yaw",actor.rotation.y))
				if is_finite(yaw):actor.rotation.y=wrapf(yaw,-PI,PI)
		_release(actor,runtime[id])
		runtime[id].decision_cd=0.0
		var spot:=str(v.get("spot",""))
		if _active(id) and spot in nav.spots_for(id) and nav.reserve(actor,spot):runtime[id].target=spot

func debug_nearest(player:Vector3)->String:
	var nearest:=""
	var distance:=INF
	for id in IDS:
		if not _active(id):continue
		var actor:Node3D=actors[id]
		var d:=actor.global_position.distance_to(player)
		if d<distance:nearest=id;distance=d
	if nearest.is_empty():return "Нет активных NPC"
	var s:Dictionary=states[nearest]
	var r:Dictionary=runtime[nearest]
	var profile:=Brain.profile(nearest)
	var route:PackedVector3Array=nav.debug_route(actors[nearest])
	var frequency:=1./_interval(distance,bool(profile.critical))
	var last_memory:=""
	var mem:Array=s.get("memory",[])
	if not mem.is_empty():last_memory=str(mem[-1].get("detail","")).left(95)
	var need:Dictionary=s.needs
	return "%s · %s | %.1f м\nЗадача: %s → %s (%s)\nГолод %.0f · жажда %.0f · усталость %.0f · общение %.0f · стресс %.0f\nНастроение %s · внимание %.2f · видимость %s · память %d\nИгрок: отношение %.2f | Последнее: %s\nРабочая смена %.1f–%.1f, обед %.1f | ИИ %.1f Гц | маршрут %d точек\n%.0f мкс/решение; максимум кадра %d мкс; цель %s" % [profile.name,profile.job,distance,r.actual,s.intent,s.reason,float(need.hunger),float(need.thirst),float(need.fatigue),float(need.social),float(need.stress),str(s.get("mood",s.emotion)),float(s.get("suspicion",0.)),str(r.perception.get("visible",false)),mem.size(),Perception.relationship(s,"player"),last_memory,float(profile.start),float(profile.end),float(profile.lunch),frequency,route.size(),float(decision_usec)/maxi(decision_samples,1),max_tick_usec,r.target]
