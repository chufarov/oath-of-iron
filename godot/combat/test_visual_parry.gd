extends SceneTree
const BladeContact=preload("res://combat/blade_contact.gd")
const Weapon=preload("res://combat/duel_weapon.gd")
const DuelAnimations=preload("res://combat/duel_animation.gd")
const State=preload("res://combat/duel_state.gd")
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
func state_trial(side:String,mode:String)->Dictionary:
	hero.global_position=Vector3.ZERO;hbody.global_position=Vector3.ZERO;hero.rotation.y=0.
	guard.global_position=Vector3(0,0,-1.30);gbody.global_position=guard.global_position;guard.rotation.y=PI
	var ac:Node3D=hero if side=="player" else guard
	var dc:Node3D=guard if side=="player" else hero
	var aw:Node3D=hw if side=="player" else gw
	var dw:Node3D=gw if side=="player" else hw
	var target:CollisionObject3D=gbody if side=="player" else hbody
	var own:CollisionObject3D=hbody if side=="player" else gbody
	var other:="opponent" if side=="player" else "player"
	var state:=State.new()
	var detector:=BladeContact.new()
	if mode=="block":state.guard(other,true)
	state.request_attack(side,"left",false)
	pose(ac,"Attack_A",0.0);aw.sync(false)
	pose(dc,"Guard" if mode=="block" else "Idle",.65)
	dw.sync(mode=="block")
	await physics_frame;await physics_frame
	var prev:Array[Vector3]=aw.points()
	var last_phase:=0.
	var outcome:="none"
	var actual_contact:="none"
	for frame in range(1,80):
		await physics_frame
		state.step()
		var v:Dictionary=state.view(side)
		if mode=="parry" and v.state=="active" and state.view(other).state!="guard":
			state.guard(other,true)
		var dv:Dictionary=state.view(other)
		pose(dc,"Guard" if dv.state=="guard" else "Idle",.65);dw.sync(dv.state=="guard")
		var f:=clampf(float(frame-int(v.since))/maxf(1.,float(int(v.until)-int(v.since))),0.,1.)
		var ph:=lerpf(0.,.34,f) if v.state=="windup" else (lerpf(.34,.62,f) if v.state=="active" else .62)
		if v.state=="active":
			detector.begin_swing(int(v.swing_id))
			for j in [1,2]:
				pose(ac,"Attack_A",lerpf(last_phase,ph,float(j)/2.));aw.sync(false)
				var points:Array[Vector3]=aw.points()
				var guards:Array[CollisionObject3D]=[dw.guard_body]
				var exclude:Array[RID]=[own.get_rid(),aw.guard_body.get_rid()]
				var result:=detector.sweep(world.get_world_3d().direct_space_state,prev[0],prev[1],points[0],points[1],target,guards,exclude,7,1./120.,.018,ac.global_position+Vector3.UP*.95)
				prev=points
				if result.kind in ["body","guard"]:
					actual_contact=result.kind
					outcome=state.contact(side,other,int(v.swing_id),true,result.kind=="guard")
					print("ACTUAL_STATE_CONTACT ",side," ",mode," frame=",frame," phase=",ph," kind=",actual_contact," outcome=",outcome)
					break
				elif result.kind=="invalid":actual_contact="invalid";break
		else:
			pose(ac,"Attack_A",ph);aw.sync(false);prev=aw.points()
		last_phase=ph
		if outcome!="none" or actual_contact=="invalid":break
	return {"contact":actual_contact,"outcome":outcome,"health":state.view(other).health,"stamina":state.view(other).stamina}
func run():
	var good:bool=await setup(0,0)
	check(good,"actual root prop and imported rigs")
	if not good:quit(1);return
	for side in ["player","opponent"]:
		for mode in ["parry","block","body"]:
			var r:=await state_trial(side,mode)
			var expected:String="hit" if mode=="body" else mode
			print("STATE_TRIAL ",side," ",mode," ",r)
			check(r.outcome==expected and r.contact==("body" if mode=="body" else "guard"),"actual physical "+side+" "+mode+" state outcome")
			check((r.health<100) if mode=="body" else (r.health==100),"actual game health consequences "+side+" "+mode)
	world.queue_free();await process_frame
	print("VISUAL_PARRY_RESULT ",checks-failures,"/",checks)
	quit(0 if failures==0 else 1)
