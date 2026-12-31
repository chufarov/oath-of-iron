extends SceneTree
const World=preload("res://world.gd")
const Perception=preload("res://npc/perception_memory.gd")
var passed:=0
var failed:=0
func check(ok:bool,label:String)->void:
	if ok:passed+=1;print("NPC_LIFE_PASS ",label)
	else:failed+=1;printerr("NPC_LIFE_FAIL ",label)
func _initialize()->void:call_deferred("run")
func run()->void:
	var world:=World.new()
	root.add_child(world)
	await world.assemble(1,false)
	await physics_frame
	await physics_frame
	var life=world.life
	check(life.ready and life.states.size()==7,"stable seven profiles")
	check(not world.watch.visible,"guard story presence preserved")
	var ids:Array=life.states.keys()
	var starts:Dictionary={}
	for id in ids:starts[id]=(life.actors[id] as Node3D).position
	var player:=Vector3(16.,0.,16.)
	world.light_director.advance_clock=false
	world.light_director.set_time(10.,true)
	world.light_director.set_weather(0.,true)
	var max_step:=0.
	var min_separation:=INF
	var travel_count:=0
	var saw_work:=false
	var samples:Array[float]=[]
	var plans:Dictionary={}
	var previous:Dictionary=starts.duplicate()
	for i in range(600):
		if i==200:world.light_director.set_weather(1.,true)
		if i==400:
			world.light_director.set_weather(.15,true)
			world.light_director.set_time(20.,true)
		var begin:=Time.get_ticks_usec()
		life.tick(.10,player,null,player,0.,RID(),.1)
		samples.append(float(Time.get_ticks_usec()-begin))
		saw_work=saw_work or life.gerd_work.is_visible()
		for id in ids:
			var actor:Node3D=life.actors[id]
			if not actor.visible:continue
			var prev:Vector3=previous[id]
			var step:=Vector2(actor.position.x-prev.x,actor.position.z-prev.z).length()
			max_step=maxf(max_step,step)
			if step>.001:travel_count+=1
			previous[id]=actor.position
			plans[id+":"+str(life.states[id].intent)]=true
		var active:Array=[]
		for id in ids:
			if (life.actors[id] as Node3D).visible:active.append(life.actors[id])
		for a in range(active.size()):
			for b in range(a+1,active.size()):
				var p:Vector3=active[a].global_position
				var q:Vector3=active[b].global_position
				min_separation=minf(min_separation,Vector2(p.x-q.x,p.z-q.z).length())
		if i%30==0:await physics_frame
	check(travel_count>100 and life.visit_events>5,"independent physically moving city")
	check(max_step<.12,"no teleport or oversized motion")
	check(min_separation>.47,"actor separation preserved")
	check(plans.size()>8,"distinct time and weather intents")
	check(plans.has("vendor:shelter") and (plans.has("cooper:shelter") or plans.has("baker:shelter")),"weather causes independent shelter intentions")
	check(saw_work,"actual scheduled Gerd working with real mug")
	check((life.actors.porter as Node3D).position.distance_to(starts.porter)>.2,"off-camera porter continued")
	check(life.decision_samples<600*7,"decision scheduling not every physics tick")
	var ger:Node3D=life.actors.ger
	var original_rotation:=ger.rotation.y
	var target:=Vector3(2.75,.07,1.9)
	var delta:=target-ger.global_position
	ger.rotation.y=atan2(-delta.x,-delta.z)
	var perception:=Perception.sample(world,ger,target,4.0,1.0,0.0,.4,life.states.ger,RID(),life.minute)
	ger.rotation.y=original_rotation
	check(not bool(perception.visible),"actual tavern wall blocks sight")
	life.committed(ger,"ПУСТОЙ СТОЛ","Найду книгу",.3)
	check(life.knows_player("ger") and not life.knows_player("baker"),"firsthand committed encounter only")
	var relation:=Perception.relationship(life.states.ger,"player")
	check(relation>.0,"explicit choice changed trust")
	var save:Dictionary=life.snapshot()
	var old_hunger:float=life.states.ger.needs.hunger
	life.states.ger.needs.hunger=99.
	life.states.ger.memory=[]
	life.restore(save,player)
	check(is_equal_approx(float(life.states.ger.needs.hunger),old_hunger) and life.knows_player("ger"),"state and memories restored")
	check(is_equal_approx(Perception.relationship(life.states.ger,"player"),relation),"trust restored")
	check(not world.watch.visible,"save does not reveal hidden plot actor")
	var own_timer:float=life.minute
	var focus_position:=ger.global_position
	for i in range(40):life.tick(.05,player,ger,player,0.,RID(),.05)
	check(ger.global_position.distance_to(focus_position)<.001 and life.minute>own_timer and not life.gerd_work.is_visible(),"conversation protects focused actor and hides mug while city progresses")
	samples.sort()
	var sum:=0.
	for value in samples:sum+=value
	print("NPC_LIFE_PROFILE ticks=",samples.size()," mean_usec=",sum/samples.size()," p95_usec=",samples[int(samples.size()*.95)]," max_usec=",samples[-1]," decisions=",life.decision_samples," visits=",life.visit_events," min_distance=",min_separation," max_step=",max_step," intents=",plans.keys())
	# Real 60Hz timestep profile, CPU only, not a graphics FPS result.
	var realtime:Array[float]=[]
	for i in range(600):
		var begin:=Time.get_ticks_usec()
		life.tick(1./60.,player,null,player,0.,RID(),.011111)
		realtime.append(float(Time.get_ticks_usec()-begin))
		if i%30==0:await physics_frame
	realtime.sort()
	var total:=0.
	for value in realtime:total+=value
	print("NPC_60HZ_PROFILE frames=",realtime.size()," mean_usec=",total/realtime.size()," p95_usec=",realtime[int(realtime.size()*.95)]," max_usec=",realtime[-1])
	print("NPC_LIFE_RESULT ",passed,"/",passed+failed)
	world.queue_free()
	await process_frame
	quit(0 if failed==0 else 1)
