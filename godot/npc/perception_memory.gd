extends RefCounted
## Bounded civilian awareness, social memory and witnessed/communicated events.
## Presentation/brain evidence only: no movement, hostile action, omniscience or
## fabricated crime. All state values are JSON-compatible. The game calls
## commit_conversation only after an actual dialogue choice is committed.
const MEMORY_LIMIT := 12
const RELATION_LIMIT := 12
const SOCIAL_DISTANCE := 2.5
const RUMOR_COOLDOWN := 15.0 # world minutes, not physics seconds
const RUMOR_MAX_AGE := 120.0
const SIGHT_MASK := 1
const VISUAL_FOV_COS := 0.3420201433 # 70 degrees on each side
const SOCIAL_FOV_COS := 0.1736481777 # 80 degrees on each side

static func _finite(value:Variant, fallback:float=0.0)->float:
	if value is int or value is float:
		var result:=float(value)
		if is_finite(result):return result
	return fallback

static func _unit(value:Variant, fallback:float=0.0)->float:
	return clampf(_finite(value,fallback),0.0,1.0)

static func _id(state:Dictionary)->String:
	return str(state.get("id","")).strip_edges().left(64)

static func _age(now:float,before:float)->float:
	# Absolute simulation minutes are preferred. Support a day-clock wrap too.
	if now<before and now>=0.0 and now<1440.0 and before>=0.0 and before<1440.0:
		return now+1440.0-before
	return maxf(0.0,now-before)

static func _memory(state:Dictionary)->Array:
	var saved=state.get("memory",[])
	if not saved is Array:saved=[]
	var rows:Array=[]
	for item in saved:
		if item is Dictionary and item.has("kind") and item.has("source") and item.has("detail"):
			rows.append(item)
	state["memory"]=rows
	return rows

static func _relations(state:Dictionary)->Dictionary:
	var saved=state.get("relationships",null)
	if not saved is Dictionary:
		saved={}
		# Brain profiles already define actual initial relationships. Preserve
		# those values instead of resetting every citizen to neutral.
		var initial=state.get("relations",{})
		if initial is Dictionary:
			for id in initial:
				if saved.size()>=RELATION_LIMIT:break
				saved[str(id)]={"trust":clampf(_finite(initial[id]),-1.0,1.0),"minute":0.0}
	state["relationships"]=saved
	return saved

static func _write_memory(state:Dictionary,entry:Dictionary,now:float)->bool:
	var rows:=_memory(state)
	for i in range(rows.size()):
		var old:Dictionary=rows[i]
		if old.get("kind")==entry.kind and old.get("source")==entry.source and old.get("detail")==entry.detail and old.get("origin")==entry.origin and old.get("event_kind",old.get("kind"))==entry.get("event_kind",entry.kind):
			# Deduplicate without replacing firsthand information by gossip.
			old["confidence"]=maxf(_unit(old.get("confidence")),_unit(entry.confidence))
			old["importance"]=maxf(_unit(old.get("importance")),_unit(entry.importance))
			old["heard_minute"]=now
			if entry.kind!="rumor":old["minute"]=entry.minute
			return false
	rows.append(entry)
	# Evict lowest confidence/importance/recency, preserving recent important
	# firsthand events over stale low-confidence gossip.
	while rows.size()>MEMORY_LIMIT:
		var worst:=0
		var score:=INF
		for i in range(rows.size()):
			var r:Dictionary=rows[i]
			var utility:float=_unit(r.get("importance"))*.5+_unit(r.get("confidence"))*.25
			utility+=.25*exp(-_age(now,_finite(r.get("minute"),now))/90.0)
			if utility<score:
				score=utility
				worst=i
		rows.remove_at(worst)
	return entry in rows

static func record(state:Dictionary,kind:String,source:String,detail:String,minute:float,confidence:float=1.0,importance:float=.5,origin:String="")->bool:
	var clean_kind:=kind.strip_edges().left(48)
	var clean_source:=source.strip_edges().left(64)
	var clean_detail:=detail.strip_edges().left(220)
	if clean_kind.is_empty() or clean_source.is_empty() or clean_detail.is_empty():return false
	var now:=_finite(minute)
	var own:=_id(state)
	var original:=origin.strip_edges().left(64) if not origin.is_empty() else own
	if original.is_empty():original="self"
	return _write_memory(state,{"kind":clean_kind,"event_kind":clean_kind,"source":clean_source,"detail":clean_detail,"minute":now,"heard_minute":now,"confidence":_unit(confidence),"importance":_unit(importance),"origin":original,"via":original},now)

static func relationship(state:Dictionary,other_id:String,delta:float=0.0,minute:float=0.0)->float:
	var key:=other_id.strip_edges().left(64)
	if key.is_empty() or key==_id(state):return 0.0
	var relations:=_relations(state)
	var old=relations.get(key,{"trust":0.0,"minute":_finite(minute)})
	if not old is Dictionary:old={"trust":0.0,"minute":_finite(minute)}
	var value:=clampf(_finite(old.get("trust"))+clampf(_finite(delta),-.25,.25),-1.0,1.0)
	if is_zero_approx(delta) and not relations.has(key):return value # no dense matrix
	relations[key]={"trust":value,"minute":_finite(minute)}
	var numeric=state.get("relations",{})
	if not numeric is Dictionary:numeric={}
	numeric[key]=value
	state["relations"]=numeric
	while relations.size()>RELATION_LIMIT:
		var oldest:String=""
		var age:float=-1.0
		for other in relations:
			if other==key:continue
			var row=relations[other]
			var candidate:=_age(minute,_finite(row.get("minute"),minute)) if row is Dictionary else INF
			if candidate>age:oldest=other;age=candidate
		if oldest.is_empty():break
		relations.erase(oldest)
		numeric.erase(oldest)
	return value

static func commit_conversation(state:Dictionary,other_id:String,detail:String,minute:float,tone:float=0.0)->bool:
	# tone is a deliberate game-authored conversation outcome [-1,+1],
	# not an inferred moral judgment or crime report.
	if detail.strip_edges().is_empty():return false
	var written:=record(state,"conversation",other_id,detail,minute,1.0,.62)
	if written:relationship(state,other_id,clampf(tone,-1.0,1.0)*.12,minute)
	return written

static func _eye(actor:Node3D)->Vector3:
	if actor.has_meta("head"):
		var marker:=actor.get_meta("head") as Node3D
		if is_instance_valid(marker):return marker.global_position
	return actor.global_position+Vector3.UP*1.6

static func _facing(actor:Node3D,target:Vector3,threshold:float)->bool:
	var forward:Vector3=-actor.global_transform.basis.z
	if actor.has_meta("head"):
		var marker:=actor.get_meta("head") as Node3D
		if is_instance_valid(marker):forward=-marker.global_transform.basis.z
	forward.y=0.0
	var direction:=target-actor.global_position
	direction.y=0.0
	if direction.length_squared()<.04:return true
	if forward.length_squared()<.001:return false
	return forward.normalized().dot(direction.normalized())>=threshold

static func _self_rids(actor:Node3D)->Array[RID]:
	# Physical actor colliders are stable across visual-only model LOD swaps.
	# Keep RID cache on the node only; never in the saved brain dictionary.
	if actor.has_meta("_perception_self_rids"):
		var saved:Array[RID]=actor.get_meta("_perception_self_rids")
		return saved
	var result:Array[RID]=[]
	if actor is CollisionObject3D:result.append((actor as CollisionObject3D).get_rid())
	for child in actor.find_children("*","CollisionObject3D",true,false):
		result.append((child as CollisionObject3D).get_rid())
	actor.set_meta("_perception_self_rids",result)
	return result

static func line_of_sight(world:Node3D,from_pos:Vector3,to_pos:Vector3,excluded:Array[RID]=[])->bool:
	if not is_instance_valid(world) or not world.is_inside_tree() or not from_pos.is_finite() or not to_pos.is_finite():return false
	if from_pos.distance_squared_to(to_pos)<.00001:return true
	var query:=PhysicsRayQueryParameters3D.create(from_pos,to_pos,SIGHT_MASK,excluded)
	query.collide_with_areas=false
	return world.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

static func _actor_los(world:Node3D,a:Node3D,b:Node3D)->bool:
	var excluded:Array[RID]=_self_rids(a).duplicate()
	excluded.append_array(_self_rids(b))
	return line_of_sight(world,_eye(a),_eye(b),excluded)

static func sample(world:Node3D,actor:Node3D,target_pos:Vector3,speed:float,light:float,weather:float,dt:float,state:Dictionary,target_rid:RID=RID(),minute:float=0.0)->Dictionary:
	# Target position is the hero's feet, not a head or camera position.
	# Speed is collision-authoritative planar movement in m/s.
	var suspicion:=_unit(state.get("suspicion"))
	if not is_instance_valid(world) or not is_instance_valid(actor) or not actor.is_inside_tree() or not target_pos.is_finite():
		return {"visible":false,"heard":false,"noise":0.0,"distance":-1.0,"suspicion":suspicion,"mood":str(state.get("mood","calm")),"attention":false}
	var eye:=_eye(actor)
	var chest:=target_pos+Vector3.UP*1.25
	var distance:=eye.distance_to(chest)
	var illumination:=_unit(light,.75)
	var rain:=_unit(weather)
	var maximum_view:=lerpf(4.0,12.0,illumination)*lerpf(1.0,.65,rain)
	var sight_possible:=distance<=maximum_view and absf(eye.y-chest.y)<maxf(2.0,distance*.7) and _facing(actor,chest,VISUAL_FOV_COS)
	var pace:=maxf(0.0,_finite(speed))
	var noise_level:=clampf((pace-.16)/4.49,0.0,1.0)
	var hearing_range:=lerpf(1.4,7.0,noise_level)*(1.0-.4*rain)
	var hearing_possible:=noise_level>.03 and distance<=hearing_range
	var clear:=false
	if sight_possible or hearing_possible:
		var excluded:Array[RID]=_self_rids(actor).duplicate()
		if target_rid.is_valid():excluded.append(target_rid)
		clear=line_of_sight(world,eye,chest,excluded)
	var visible:=sight_possible and clear
	# Sound is a non-identifying attenuated cue through obstructions. Never
	# supply a target heading or source identity when sight is not verified.
	var noise:=noise_level*maxf(0.0,1.0-distance/maxf(hearing_range,.1))*(1.0 if clear else .18)
	var heard:=hearing_possible and noise>.035
	var elapsed:=clampf(_finite(dt),0.0,1.0)
	var evidence:=0.0
	if visible:
		evidence=.05
		if pace>3.5:evidence=.26+.10*noise
	elif heard:
		evidence=.035+.09*noise if clear else .025+.04*noise
	# Being near / walking is not criminal; suspicion is an uncertain
	# curiosity signal, not a crime or automatic hostility.
	var traits:Dictionary=state.get("traits",{})
	evidence*=lerpf(.82,1.18,_unit(traits.get("caution"),.5))
	if evidence>0.0:
		var cap:=.82 if visible and pace>3.5 else (.28 if heard else .18)
		if suspicion<cap:suspicion=minf(cap,suspicion+elapsed*evidence)
		else:suspicion=maxf(cap,suspicion-elapsed*.11)
	else:
		suspicion=maxf(0.0,suspicion-elapsed*.12)
	state["suspicion"]=suspicion
	var perception_mood:="wary" if suspicion>=.62 else ("curious" if suspicion>=.23 else "calm")
	state["awareness"]="seen" if visible else ("heard" if heard else "unaware")
	state["perception_mood"]=perception_mood
	var existing_mood:=str(state.get("mood","calm"))
	if existing_mood in ["","calm","curious","wary"]:
		state["mood"]=perception_mood
	var now:=_finite(minute)
	# Only actual, confirmed visible running produces a witnessed player event.
	# An occluded noise can be remembered only as unidentified, low confidence.
	if visible and pace>3.5 and suspicion>=.30:
		if not state.has("last_observed_sprint") or _age(now,_finite(state.get("last_observed_sprint"),now))>=5.0:
			record(state,"observed_sprint","player","Видел быстро пробегающего прохожего.",now,.95,.32)
			state["last_observed_sprint"]=now
	elif heard and not visible and noise>.08:
		if not state.has("last_unknown_noise") or _age(now,_finite(state.get("last_unknown_noise"),now))>=5.0:
			record(state,"heard_noise","unknown","Слышал быстрые шаги, не видел источник.",now,.38,.16)
			state["last_unknown_noise"]=now
	return {"visible":visible,"heard":heard,"noise":noise if heard else 0.0,"distance":distance,"suspicion":suspicion,"mood":perception_mood,"attention":visible and suspicion>=.22}

static func _known(destination:Dictionary,event:Dictionary)->bool:
	for item in _memory(destination):
		if item.get("origin")==event.get("origin") and item.get("source")==event.get("source") and item.get("detail")==event.get("detail") and item.get("event_kind",item.get("kind"))==event.get("event_kind",event.get("kind")):
			return true
	return false

static func _share_one(speaker:Dictionary,listener:Dictionary,minute:float)->bool:
	var candidate:Dictionary={}
	var rating:float=-1.0
	for event in _memory(speaker):
		var age:=_age(minute,_finite(event.get("minute"),minute))
		var confidence:=_unit(event.get("confidence"))
		var importance:=_unit(event.get("importance"))
		# Private trivial noises and uncertain events do not circulate.
		if age>RUMOR_MAX_AGE or confidence<.45 or importance<.30 or event.get("kind")=="heard_noise" or event.get("origin")==_id(listener) or _known(listener,event):continue
		var score:=importance*confidence*exp(-age/90.0)
		if score>rating:
			candidate=event
			rating=score
	if candidate.is_empty():return false
	var origin:=str(candidate.get("origin",_id(speaker)))
	var via:=_id(speaker)
	var confidence:=_unit(candidate.get("confidence"))*.65
	var importance:=_unit(candidate.get("importance"))*.85
	var row:Dictionary={"kind":"rumor","event_kind":str(candidate.get("event_kind",candidate.kind)),"source":str(candidate.source),"detail":str(candidate.detail),"minute":_finite(candidate.get("minute"),minute),"heard_minute":minute,"confidence":confidence,"importance":importance,"origin":origin,"via":via}
	return _write_memory(listener,row,minute)

static func exchange(world:Node3D,actor_a:Node3D,state_a:Dictionary,actor_b:Node3D,state_b:Dictionary,minute:float)->bool:
	if not is_instance_valid(actor_a) or not is_instance_valid(actor_b) or actor_a==actor_b or not actor_a.is_inside_tree() or not actor_b.is_inside_tree():return false
	var a:=_id(state_a)
	var b:=_id(state_b)
	if a.is_empty() or b.is_empty() or a==b:return false
	var now:=_finite(minute)
	if actor_a.global_position.distance_squared_to(actor_b.global_position)>SOCIAL_DISTANCE*SOCIAL_DISTANCE:return false
	if not _facing(actor_a,actor_b.global_position,SOCIAL_FOV_COS) or not _facing(actor_b,actor_a.global_position,SOCIAL_FOV_COS):return false
	if state_a.has("last_social_exchange") and _age(now,_finite(state_a.get("last_social_exchange"),now))<RUMOR_COOLDOWN:return false
	if state_b.has("last_social_exchange") and _age(now,_finite(state_b.get("last_social_exchange"),now))<RUMOR_COOLDOWN:return false
	if not _actor_los(world,actor_a,actor_b):return false
	# At most one new item per direction during a real close encounter.
	# Provenance and uncertainty survive; neither side becomes a witness.
	var changed_a:=_share_one(state_b,state_a,now)
	var changed_b:=_share_one(state_a,state_b,now)
	state_a["last_social_exchange"]=now
	state_b["last_social_exchange"]=now
	# A brief actual meeting can warm relationships slightly, independent
	# of whether there was anything new to relay.
	relationship(state_a,b,.025,now)
	relationship(state_b,a,.025,now)
	return changed_a or changed_b
