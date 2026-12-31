extends SceneTree
const BladeContact=preload("res://combat/blade_contact.gd")
const Weapon=preload("res://combat/duel_weapon.gd")
const DuelAnimations=preload("res://combat/duel_animation.gd")
var world:Node3D
var hero:Node3D
var guard:Node3D
var hbody:CharacterBody3D
var gbody:StaticBody3D
var hw:Node3D
var gw:Node3D
var checks:=0
var failures:=0
var times:Array[float]=[]
var sample_substeps:=26
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
	checks+=1
	if ok:print("PASS ",label)
	else:failures+=1;push_error(label)
func capsule(body:PhysicsBody3D,radius:float):
	var c:=CollisionShape3D.new();var sh:=CapsuleShape3D.new();sh.radius=radius;sh.height=1.70;c.shape=sh;c.position.y=.86;body.add_child(c)
func setup(lod_h:int,lod_g:int)->bool:
	world=Node3D.new();root.add_child(world)
	hbody=CharacterBody3D.new();world.add_child(hbody);hbody.collision_layer=1;hbody.collision_mask=0;capsule(hbody,.32)
	gbody=StaticBody3D.new();world.add_child(gbody);gbody.collision_layer=2;gbody.collision_mask=0;capsule(gbody,.24)
	hero=(load("res://assets/characters/hero/Hero.tscn") as PackedScene).instantiate()
	hero.initial_lod=lod_h;world.add_child(hero)
	hero.set_first_person(lod_h%2==1)
	guard=(load("res://assets/characters/citizens/Guard.tscn") as PackedScene).instantiate()
	guard.initial_lod=lod_g;world.add_child(guard)
	for row in [[hero,"hero"],[guard,"guard"]]:
		var c:Node3D=row[0]
		var rig:Skeleton3D=c.get_character_skeleton()
		var p:AnimationPlayer=c.get_animation_player()
		if not DuelAnimations.install(p,rig,row[1]):
			var raw:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://combat/duel_animations.json"))
			for name_ in raw.bones:
				if rig.find_bone(name_)<0:print("ACTUAL_MISSING ",name_," alias=",rig.find_bone(StringName(name_+"_2")))
			print("INSTALL_FAIL ",row[1]," lod ",c.get_current_lod()," trackroot=",p.root_node," valid=",is_instance_valid(p.get_node_or_null(p.root_node)))
			return false
		c.get_node("AnimationTree").active=false;c.set_process(false)
		p.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var blade:=Weapon.new();world.add_child(blade)
		if not blade.setup(rig,DuelAnimations.grip_transform(row[1])):return false
		if row[1]=="hero":hw=blade
		else:gw=blade
	return true
func pose(c:Node3D,name_:String,phase:float):
	var p:AnimationPlayer=c.get_animation_player()
	var clip:="duel/"+name_
	if p.current_animation!=clip:p.play(clip,0.0)
	p.seek(clampf(phase*p.get_animation(clip).length,0.,p.get_animation(clip).length-.001),true)
func trial(side:String,clip:String,distance:float,defending:bool)->Dictionary:
	hero.global_position=Vector3.ZERO;hbody.global_position=Vector3.ZERO;hero.rotation.y=0.
	guard.global_position=Vector3(0,0,-distance);gbody.global_position=guard.global_position;guard.rotation.y=PI
	var ac:Node3D=hero if side=="hero" else guard
	var dc:Node3D=guard if side=="hero" else hero
	var aw:Node3D=hw if side=="hero" else gw
	var dw:Node3D=gw if side=="hero" else hw
	var target:CollisionObject3D=gbody if side=="hero" else hbody
	var own:CollisionObject3D=hbody if side=="hero" else gbody
	pose(dc,"Guard",.65 if defending else .15)
	dw.sync(defending)
	aw.sync(false)
	await physics_frame
	await physics_frame
	if defending and distance==1.10:print("GUARD_MARKERS ",side," ",dw.points()," layer=",dw.guard_body.collision_layer," guard_transform=",dw.guard_body.global_transform)
	var prev:Array[Vector3]=[]
	var blade:=BladeContact.new();blade.begin_swing(1)
	var result:Dictionary={"kind":"none"}
	var max_delta:=0.
	var max_toward:=0.
	var min_y:=INF;var max_y:=-INF
	# Match controller's phase mapping: 13 windup ticks, 5 active ticks.
	# First active sample sees the prior windup sample at phase 12/13*0.34.
	for i in range(sample_substeps+1):
		var phase:=lerpf(.43 if clip=="Attack_High" else .34,.72 if clip=="Attack_High" else .62,float(i)/float(sample_substeps))
		pose(ac,clip,phase)
		aw.sync(false)
		var points:Array[Vector3]=aw.points()
		for point in points:
			min_y=minf(min_y,point.y);max_y=maxf(max_y,point.y)
			max_toward=maxf(max_toward,-point.z if side=="hero" else point.z+distance)
		if i>0:
			max_delta=maxf(max_delta,maxf(prev[0].distance_to(points[0]),prev[1].distance_to(points[1])))
			var begin:=Time.get_ticks_usec()
			var guards:Array[CollisionObject3D]=[dw.guard_body]
			var exclude:Array[RID]=[own.get_rid(),aw.guard_body.get_rid()]
			result=blade.sweep(world.get_world_3d().direct_space_state,prev[0],prev[1],points[0],points[1],target,guards,exclude,7,1./120.,.018,ac.global_position+Vector3.UP*.95)
			times.append(float(Time.get_ticks_usec()-begin))
			if result.kind!="none":result["phase"]=phase;break
		prev=points
		if i%2==0:await physics_frame
	return {"kind":result.kind,"phase":result.get("phase",-1.),"max_delta":max_delta,"max_toward":max_toward,"min_y":min_y,"max_y":max_y,"rid":result.get("rid",RID())}
func run():
	var prepared:bool=await setup(0,0)
	check(prepared,"actual Hero/Guard rigs, installed baked clips and root visual weapons")
	if not prepared:quit(1);return
	for side in ["hero","guard"]:
		for clip in ["Attack_A","Attack_B","Attack_High"]:
			var body_count:=0;var guard_count:=0;var invalid_count:=0
			for d in [.70,.90,1.10,1.30,1.50,1.70,2.10]:
				var open:=await trial(side,clip,d,false)
				var blocked:=await trial(side,clip,d,true)
				if open.kind=="body":body_count+=1
				if blocked.kind=="guard":guard_count+=1
				if open.kind=="invalid" or blocked.kind=="invalid":invalid_count+=1
				print("VISUAL ",side," ",clip," d=",d," open=",open.kind," guarded=",blocked.kind," phase=",open.phase," delta=",open.max_delta," toward=",open.max_toward," y=",open.min_y,"..",open.max_y)
				if d>=2.1:check(open.kind=="none","actual visual distance miss "+side+" "+clip)
			check(body_count>0,"actual body contact in at least one tested game spacing "+side+" "+clip)
			check(invalid_count==0,"actual pose deltas remain within validated sweep envelope "+side+" "+clip)
			check(guard_count>0,"actual visual guard contact in at least one tested game spacing "+side+" "+clip)
			print("VISUAL_SUMMARY ",side," ",clip," body=",body_count," guard=",guard_count)
	world.queue_free();await process_frame
	if not times.is_empty():
		times.sort();var sum:=0.
		for u in times:sum+=u
		print("VISUAL_QUERY_BENCH count=",times.size()," mean_usec=",sum/times.size()," p95_usec=",times[int(times.size()*.95)]," max_usec=",times.back())
	print("VISUAL_BLADE_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
