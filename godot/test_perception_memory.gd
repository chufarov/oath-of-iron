extends SceneTree
const P=preload("res://npc/perception_memory.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	else:print("PASS ",label)
func _initialize():
	call_deferred("run")
func body(world:Node3D,where:Vector3,size:Vector3)->StaticBody3D:
	var b:=StaticBody3D.new()
	world.add_child(b)
	b.position=where
	var c:=CollisionShape3D.new()
	var shape:=BoxShape3D.new()
	shape.size=size
	c.shape=shape
	b.add_child(c)
	return b
func run():
	var world:=Node3D.new()
	root.add_child(world)
	var actor:=Node3D.new()
	world.add_child(actor)
	var own:=body(actor,Vector3(0,1.0,0),Vector3(.4,2.0,.4))
	var head:=Node3D.new()
	actor.add_child(head)
	head.position.y=1.6
	actor.set_meta("head",head)
	var target:=body(world,Vector3(0,.9,-2.0),Vector3(.5,1.8,.5))
	var feet:=Vector3(0,0,-2.0)
	var wall:=body(world,Vector3(0,1,-1.0),Vector3(3.0,2.2,.15))
	await physics_frame
	await physics_frame
	var state:Dictionary={"id":"gerd","mood":"calm"}
	var result:=P.sample(world,actor,feet,4.65,1.0,0.0,.25,state,target.get_rid(),90.0)
	check(not result.visible and not result.attention,"real mask1 wall blocks visual knowledge and exact attention")
	check(result.heard and result.noise>0.0 and result.noise<.18,"near loud footsteps attenuated through wall")
	for i in range(20):result=P.sample(world,actor,feet,4.65,1.0,0.0,.25,state,target.get_rid(),90.0)
	check(result.suspicion<.30,"uncertain occluded acoustic evidence capped")
	var trace:=false
	for row in state.get("memory",[]):
		trace=trace or row.source=="player"
	check(not trace,"no player identity/memory through wall")
	wall.position.x=8.0
	await physics_frame
	await physics_frame
	state.suspicion=0.0
	result=P.sample(world,actor,feet,4.65,1.0,0.0,.25,state,target.get_rid(),100.0)
	check(result.visible and result.heard and not result.attention,"open LOS excludes own/target collider, evidence not instantaneous")
	var open_noise:float=result.noise
	check(open_noise>.50,"open-space sound stronger")
	for i in range(12):result=P.sample(world,actor,feet,4.65,1.0,0.0,.25,state,target.get_rid(),100.0)
	check(result.visible and result.attention and result.suspicion>.60 and result.suspicion<=.82,"suspicion/attention grow from sustained observed movement")
	var observed:=false
	for event in state.memory:
		if event.kind=="observed_sprint" and event.source=="player" and event.origin=="gerd":observed=true
	check(observed,"actual firsthand sprint memory with provenance")
	actor.rotation.y=PI
	await physics_frame
	result=P.sample(world,actor,feet,0.0,1.0,0.0,.25,state,target.get_rid(),100.0)
	check(not result.visible and not result.heard and not result.attention,"rear FOV excludes quiet target")
	for i in range(32):result=P.sample(world,actor,feet,0.0,1.0,0.0,.25,state,target.get_rid(),100.0)
	check(result.suspicion<.001 and state.mood=="calm","gradual decay to calm")
	actor.rotation.y=0.0
	var far:=Vector3(0,0,-8)
	result=P.sample(world,actor,far,0.0,1.0,0.0,.25,state,RID(),105.0)
	# Temporarily relocate target collider: don't let the target's old shape
	# occlude the independent far-point comparison.
	target.position.z=-8.0
	await physics_frame
	result=P.sample(world,actor,far,0.0,1.0,0.0,.25,state,target.get_rid(),105.0)
	check(result.visible,"daylight extends real vision range")
	result=P.sample(world,actor,far,0.0,0.0,1.0,.25,state,target.get_rid(),105.0)
	check(not result.visible,"darkness/rain reduce vision range")
	var old_profile:Dictionary={"id":"ger","relations":{"vendor":.34,"rup":-.55}}
	check(absf(P.relationship(old_profile,"vendor")-.34)<.001 and absf(P.relationship(old_profile,"rup")+.55)<.001,"brain initial ties preserved")
	P.relationship(old_profile,"vendor",.025,110.0)
	check(absf(old_profile.relations.vendor-.365)<.001 and absf(old_profile.relationships.vendor.trust-.365)<.001,"brain and social relationship representations synchronized")
	var mem:Dictionary={"id":"luca"}
	check(P.commit_conversation(mem,"player","Согласились принести письмо.",10.0,.8),"actual commit records conversation")
	check(not P.commit_conversation(mem,"player","Согласились принести письмо.",10.0,.8),"same committed event deduplicated")
	check(absf(P.relationship(mem,"player")-.096)<.001,"trust updated once, confidence separate")
	for i in range(25):P.record(mem,"routine","self","Событие "+str(i),11.0+float(i),.3,.1)
	check(mem.memory.size()==P.MEMORY_LIMIT,"bounded memory under 25 events")
	var retained:=false
	for event in mem.memory:retained=retained or event.kind=="conversation"
	check(retained,"important conversation retained against trivial events")
	for i in range(25):P.relationship(mem,"person"+str(i),.05,60.0+i)
	check(mem.relationships.size()==P.RELATION_LIMIT,"sparse relationship cap")
	var a:Dictionary={"id":"a"}
	var b:Dictionary={"id":"b"}
	P.record(a,"conversation","player","Герой подтвердил договорённость.",101.0,1.0,.8)
	var actor_b:=Node3D.new()
	world.add_child(actor_b)
	actor_b.position=Vector3(0,0,-2.0)
	actor_b.rotation.y=PI
	# Test perception colliders of both actual participants excluded, not walls.
	body(actor_b,Vector3(0,.9,0),Vector3(.4,1.8,.4))
	wall.position.x=0.0
	await physics_frame
	await physics_frame
	check(not P.exchange(world,actor,a,actor_b,b,102.0) and b.get("memory",[]).is_empty(),"real wall prevents gossip")
	wall.position.x=8.0
	await physics_frame
	await physics_frame
	check(P.exchange(world,actor,a,actor_b,b,102.0),"mutual nearby visible NPC exchange")
	check(b.memory.size()==1 and b.memory[0].kind=="rumor" and b.memory[0].origin=="a" and b.memory[0].via=="a" and b.memory[0].source=="player" and b.memory[0].event_kind=="conversation","rumor preserves origin source via event kind")
	check(absf(b.memory[0].confidence-.65)<.001 and a.memory[0].confidence==1.0,"rumor confidence attenuates without changing witness")
	P.record(a,"conversation","player","Вторая настоящая договорённость.",103.0,1.0,.8)
	check(not P.exchange(world,actor,a,actor_b,b,103.0),"social cooldown prevents spam")
	actor_b.rotation.y=0.0
	await physics_frame
	check(not P.exchange(world,actor,a,actor_b,b,118.0),"mutual FOV required for exchange")
	actor_b.rotation.y=PI
	await physics_frame
	var serialized:=JSON.stringify({"npc":state,"a":a,"b":b,"mem":mem})
	var restored=JSON.parse_string(serialized)
	check(restored is Dictionary and restored.a.memory[0].origin=="a" and restored.b.memory[0].via=="a","state is JSON serializable round-trip")
	check(P.exchange(world,actor,a,actor_b,b,118.0),"new truthful event after cooldown")
	check(b.memory.size()==2,"no duplicate rumor")
	world.queue_free()
	await process_frame
	print("PERCEPTION_MEMORY_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
